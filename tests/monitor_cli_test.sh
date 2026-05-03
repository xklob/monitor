#!/usr/bin/env bash
# Behavioral tests for the Monitor CLI. The tests use fake capture and analyzer
# commands so they do not capture the real desktop, call Codex, or consume Codex
# plan usage while verifying file layout, configuration, and failure handling.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)
WORK_DIR=$(mktemp -d)

# Remove the temporary fake-command workspace after every test run.
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# Print a consistent failure message and stop the test script.
fail() {
  printf 'test failed: %s\n' "$*" >&2
  exit 1
}

# Assert that a generated artifact exists as a regular file.
assert_file_exists() {
  [[ -f "$1" ]] || fail "expected file to exist: $1"
}

# Assert that a generated artifact exists as a directory.
assert_dir_exists() {
  [[ -d "$1" ]] || fail "expected directory to exist: $1"
}

# Assert that a file contains a literal expected string.
assert_contains() {
  local file=$1
  local expected=$2

  grep -F -- "$expected" "$file" >/dev/null || fail "expected '$expected' in $file"
}

# Assert that a value matches an extended regular expression.
assert_matches() {
  local value=$1
  local expected_pattern=$2
  local label=$3

  printf '%s\n' "$value" | grep -E -- "$expected_pattern" >/dev/null || fail "$label: expected '$value' to match '$expected_pattern'"
}

# Assert exact equality for small scalar values.
assert_equals() {
  local expected=$1
  local actual=$2
  local label=$3

  [[ "$expected" == "$actual" ]] || fail "$label: expected '$expected', got '$actual'"
}

# Return the newest run directory created under a test output root.
latest_run_dir() {
  local runs_root=$1
  find "$runs_root" -mindepth 1 -maxdepth 1 -type d | sort | tail -n 1
}

# Count generated files matching a pattern under a path.
count_files() {
  local path=$1
  local pattern=$2

  find "$path" -type f -name "$pattern" | wc -l | tr -d ' '
}

# Create fake capture, analyzer, analyzer-failure, and sleep commands for tests.
create_fake_commands() {
  fake_capture="$WORK_DIR/fake-capture"
  fake_capture_fail="$WORK_DIR/fake-capture-fail"
  fake_codex="$WORK_DIR/fake-codex"
  fake_codex_fail="$WORK_DIR/fake-codex-fail"
  fake_sleep="$WORK_DIR/fake-sleep"

  cat > "$fake_capture" <<'FAKE_CAPTURE'
#!/usr/bin/env bash
set -euo pipefail
output_path=$1
mkdir -p "$(dirname "$output_path")"
printf 'fake png bytes\n' > "$output_path"
printf '%s\n' "$output_path"
FAKE_CAPTURE

  cat > "$fake_capture_fail" <<'FAKE_CAPTURE_FAIL'
#!/usr/bin/env bash
set -euo pipefail
printf 'fake capture failure\n' >&2
exit 41
FAKE_CAPTURE_FAIL

  cat > "$fake_codex" <<'FAKE_CODEX'
#!/usr/bin/env bash
set -euo pipefail
summary_path=""
read_prompt_stdin="false"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-last-message)
      summary_path=$2
      shift 2
      ;;
    -)
      read_prompt_stdin="true"
      shift
      ;;
    *)
      shift
      ;;
  esac
done
[[ -n "$summary_path" ]] || exit 2
prompt_input=""
if [[ "$read_prompt_stdin" == "true" ]]; then
  prompt_input=$(cat)
elif [[ "${MONITOR_FAKE_REQUIRE_STDIN_PROMPT:-}" == "1" ]]; then
  printf 'expected prompt on stdin with "-" argument\n' >&2
  exit 44
fi
if [[ -n "${MONITOR_FAKE_CODEX_PROMPT_LOG:-}" ]]; then
  {
    printf '%s\n' "--- $(basename "$summary_path") ---"
    printf '%s\n' "$prompt_input"
  } >> "$MONITOR_FAKE_CODEX_PROMPT_LOG"
fi
mkdir -p "$(dirname "$summary_path")"
case "$(basename "$summary_path")" in
  *current-summary*)
    if [[ "${MONITOR_FAKE_CURRENT_SUMMARY_FAIL:-}" == "1" ]]; then
      printf 'fake current summary failure\n' >&2
      exit 43
    fi
    cat > "$summary_path" <<'SUMMARY'
# Current Summary

The run summary says Monitor is watching a fake test session.

# Recent Activity

One or more screenshots have been analyzed successfully.

# Trend

The user appears to be validating terminal output.

The detailed fake current summary keeps a lower paragraph that should still be
included in the deterministic activity-summary detail section.

# Uncertainty

This is synthetic test output.
SUMMARY
    ;;
  *)
    cat > "$summary_path" <<'SUMMARY'
# Screenshot Summary

The desktop shows a fake test session.

# Visible Activity

A terminal-oriented Monitor test is running.

# Notable Changes

The fake analyzer produced deterministic output.

This lower fake screenshot detail should be preserved in activity-summary.md
when Monitor keeps more than the first few lines of a detailed analysis.

# Uncertainty

This is synthetic test output.
SUMMARY
    ;;
esac
FAKE_CODEX

  cat > "$fake_codex_fail" <<'FAKE_CODEX_FAIL'
#!/usr/bin/env bash
set -euo pipefail
printf 'fake analyzer failure\n' >&2
exit 42
FAKE_CODEX_FAIL

  cat > "$fake_sleep" <<'FAKE_SLEEP'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$1" >> "${MONITOR_TEST_SLEEP_LOG:?}"
FAKE_SLEEP

  chmod +x "$fake_capture" "$fake_capture_fail" "$fake_codex" "$fake_codex_fail" "$fake_sleep"
}

# Run the Monitor CLI with fake commands and redirected terminal output.
run_monitor() {
  local output_file=$1
  shift

  MONITOR_CAPTURE_COMMAND="$fake_capture" \
  MONITOR_CODEX_COMMAND="$fake_codex" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_ENV_FILE="$WORK_DIR/missing.env" \
  MONITOR_TEST_STOP_AFTER_ITERATIONS="${MONITOR_TEST_STOP_AFTER_ITERATIONS:-}" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  MONITOR_FAKE_CODEX_PROMPT_LOG="${MONITOR_FAKE_CODEX_PROMPT_LOG:-}" \
  MONITOR_FAKE_REQUIRE_STDIN_PROMPT="${MONITOR_FAKE_REQUIRE_STDIN_PROMPT:-}" \
  MONITOR_FAKE_CURRENT_SUMMARY_FAIL="${MONITOR_FAKE_CURRENT_SUMMARY_FAIL:-}" \
  bash "$REPO_ROOT/src/monitor.sh" "$@" > "$output_file"
}

# Verify a one-shot run creates the expected artifacts and dashboard text.
test_once_creates_expected_files() {
  local output_file runs_root run_dir screenshot_path summary_path

  output_file="$WORK_DIR/once.out"
  runs_root="$WORK_DIR/once-runs"
  run_monitor "$output_file" --once --output-dir "$runs_root"
  run_dir=$(latest_run_dir "$runs_root")
  screenshot_path=$(find "$run_dir/screenshots" -type f -name '*.png' | sort | head -n 1)
  summary_path=$(find "$run_dir/summaries" -type f -name '*.md' | sort | head -n 1)

  assert_dir_exists "$run_dir/screenshots"
  assert_dir_exists "$run_dir/summaries"
  assert_file_exists "$run_dir/activity-summary.md"
  assert_file_exists "$run_dir/current-summary.md"
  assert_file_exists "$run_dir/index.tsv"
  assert_equals "1" "$(count_files "$run_dir/screenshots" '*.png')" "screenshot count"
  assert_equals "1" "$(count_files "$run_dir/summaries" '*.md')" "summary count"
  assert_matches "${run_dir##*/}" '^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}$' "run directory datetime"
  assert_matches "${screenshot_path##*/}" '^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}-0001\.png$' "screenshot filename datetime"
  assert_matches "${summary_path##*/}" '^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}-0001\.md$' "summary filename datetime"
  assert_contains "$output_file" "Progress: 1/1 (100%)"
  assert_contains "$output_file" "Next screenshot: complete"
  assert_contains "$output_file" "Screenshots: 1 attempted, 1 analyzed, 0 failed"
  assert_contains "$output_file" "Current summary: 1 updates, 0 failures (summary_updated)"
  assert_contains "$output_file" "Analyzer: codex"
  assert_contains "$output_file" "Latest Analysis"
  assert_contains "$output_file" "Current Summary"
  assert_contains "$output_file" "Final Detailed Summary"
  assert_contains "$output_file" "The detailed fake current summary keeps a lower paragraph"
  assert_contains "$run_dir/activity-summary.md" "The desktop shows a fake test session."
  assert_contains "$run_dir/activity-summary.md" "This lower fake screenshot detail should be preserved"
  assert_contains "$run_dir/activity-summary.md" "The detailed fake current summary keeps a lower paragraph"
  assert_contains "$run_dir/activity-summary.md" "- Current summary updates: 1"
  assert_contains "$run_dir/current-summary.md" "Monitor is watching a fake test session"
  assert_contains "$run_dir/index.tsv" "analysis_succeeded"
}

# Verify Codex prompts are detailed and are sent over stdin instead of argv.
test_prompts_request_detailed_output_and_use_stdin() {
  local output_file runs_root prompt_log

  output_file="$WORK_DIR/prompt.out"
  runs_root="$WORK_DIR/prompt-runs"
  prompt_log="$WORK_DIR/prompts.log"
  MONITOR_FAKE_CODEX_PROMPT_LOG="$prompt_log" \
  MONITOR_FAKE_REQUIRE_STDIN_PROMPT=1 \
  run_monitor "$output_file" --once --output-dir "$runs_root"

  assert_contains "$prompt_log" "Write a detailed, evidence-dense Markdown record"
  assert_contains "$prompt_log" "aim for roughly 600 to 1000 words"
  assert_contains "$prompt_log" "Write a detailed running narrative"
  assert_contains "$prompt_log" "aim for roughly 700 to 1200 words"
  assert_contains "$prompt_log" "Previous current summary:"
  assert_contains "$prompt_log" "Latest screenshot analysis:"
}

# Verify bounded progress, countdown display, and sleep behavior.
test_bounded_progress_and_countdown() {
  local output_file runs_root run_dir

  output_file="$WORK_DIR/bounded.out"
  runs_root="$WORK_DIR/bounded-runs"
  run_monitor "$output_file" --count 2 --interval 1 --output-dir "$runs_root"
  run_dir=$(latest_run_dir "$runs_root")

  assert_equals "2" "$(count_files "$run_dir/screenshots" '*.png')" "bounded screenshot count"
  assert_contains "$output_file" "Progress: 1/2 (50%)"
  assert_contains "$output_file" "Progress: 2/2 (100%)"
  assert_contains "$output_file" "Next screenshot: 1s"
  assert_contains "$output_file" "Time to completion: 1s"
  assert_contains "$WORK_DIR/sleep.log" "1"
}

# Verify unbounded runs display infinity while using a test-only stop hook.
test_unbounded_progress_uses_infinity() {
  local output_file runs_root

  output_file="$WORK_DIR/unbounded.out"
  runs_root="$WORK_DIR/unbounded-runs"
  MONITOR_TEST_STOP_AFTER_ITERATIONS=1 run_monitor "$output_file" --output-dir "$runs_root"

  assert_contains "$output_file" "Progress: 1/∞ (∞%)"
  assert_contains "$output_file" "Time to completion: ∞"
}

# Verify .env values load when no shell override is present.
test_env_file_loading() {
  local output_file runs_root env_file run_dir

  output_file="$WORK_DIR/env.out"
  runs_root="$WORK_DIR/env-runs"
  env_file="$WORK_DIR/monitor.env"
  cat > "$env_file" <<ENV
MONITOR_INTERVAL_SECONDS=7
MONITOR_OUTPUT_DIR=$runs_root
MONITOR_ANALYZER=codex
ENV

  MONITOR_ENV_FILE="$env_file" \
  MONITOR_CAPTURE_COMMAND="$fake_capture" \
  MONITOR_CODEX_COMMAND="$fake_codex" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  bash "$REPO_ROOT/src/monitor.sh" --once > "$output_file"

  run_dir=$(latest_run_dir "$runs_root")
  assert_dir_exists "$run_dir"
  assert_contains "$output_file" "Interval: 7s"
}

# Verify shell environment values take precedence over .env values.
test_environment_overrides_env_file() {
  local output_file runs_root env_file

  output_file="$WORK_DIR/env-precedence.out"
  runs_root="$WORK_DIR/env-precedence-runs"
  env_file="$WORK_DIR/monitor-precedence.env"
  cat > "$env_file" <<ENV
MONITOR_INTERVAL_SECONDS=7
MONITOR_OUTPUT_DIR=$runs_root
ENV

  MONITOR_ENV_FILE="$env_file" \
  MONITOR_INTERVAL_SECONDS=9 \
  MONITOR_CAPTURE_COMMAND="$fake_capture" \
  MONITOR_CODEX_COMMAND="$fake_codex" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  bash "$REPO_ROOT/src/monitor.sh" --once > "$output_file"

  assert_contains "$output_file" "Interval: 9s"
}

# Verify analyzer failures produce summaries and do not stop count-based runs.
test_failure_records_and_continues() {
  local output_file runs_root run_dir failed_count

  output_file="$WORK_DIR/failure.out"
  runs_root="$WORK_DIR/failure-runs"
  MONITOR_CAPTURE_COMMAND="$fake_capture" \
  MONITOR_CODEX_COMMAND="$fake_codex_fail" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_ENV_FILE="$WORK_DIR/missing.env" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  bash "$REPO_ROOT/src/monitor.sh" --count 2 --interval 1 --output-dir "$runs_root" > "$output_file"

  run_dir=$(latest_run_dir "$runs_root")
  assert_equals "2" "$(count_files "$run_dir/screenshots" '*.png')" "failure screenshot count"
  assert_equals "2" "$(count_files "$run_dir/summaries" '*.md')" "failure summary count"
  failed_count=$(grep -c 'analysis_failed' "$run_dir/index.tsv")
  assert_equals "2" "$failed_count" "failed index rows"
  assert_contains "$output_file" "Screenshots: 2 attempted, 0 analyzed, 2 failed"
  assert_contains "$run_dir/activity-summary.md" "Analysis failed for this screenshot."
}

# Verify capture failures are recorded and do not abort count-based runs.
test_capture_failure_records_and_continues() {
  local output_file runs_root run_dir failed_count

  output_file="$WORK_DIR/capture-failure.out"
  runs_root="$WORK_DIR/capture-failure-runs"
  MONITOR_CAPTURE_COMMAND="$fake_capture_fail" \
  MONITOR_CODEX_COMMAND="$fake_codex" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_ENV_FILE="$WORK_DIR/missing.env" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  bash "$REPO_ROOT/src/monitor.sh" --count 2 --interval 1 --output-dir "$runs_root" > "$output_file"

  run_dir=$(latest_run_dir "$runs_root")
  assert_equals "0" "$(count_files "$run_dir/screenshots" '*.png')" "capture failure screenshot count"
  assert_equals "2" "$(count_files "$run_dir/summaries" '*.md')" "capture failure summary count"
  failed_count=$(grep -c 'capture_failed' "$run_dir/index.tsv")
  assert_equals "2" "$failed_count" "capture failed index rows"
  assert_contains "$output_file" "Screenshots: 2 attempted, 0 analyzed, 2 failed"
  assert_contains "$run_dir/activity-summary.md" "Screenshot capture failed before analysis"
  assert_contains "$run_dir/index.tsv" "fake capture failure"
}

# Verify current-summary failures are recorded without stopping the run.
test_current_summary_failure_preserves_loop() {
  local output_file runs_root run_dir

  output_file="$WORK_DIR/current-summary-failure.out"
  runs_root="$WORK_DIR/current-summary-failure-runs"
  MONITOR_FAKE_CURRENT_SUMMARY_FAIL=1 \
  MONITOR_CAPTURE_COMMAND="$fake_capture" \
  MONITOR_CODEX_COMMAND="$fake_codex" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_ENV_FILE="$WORK_DIR/missing.env" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  bash "$REPO_ROOT/src/monitor.sh" --once --output-dir "$runs_root" > "$output_file"

  run_dir=$(latest_run_dir "$runs_root")
  assert_file_exists "$run_dir/current-summary.md"
  assert_contains "$run_dir/current-summary.md" "No screenshots have been analyzed yet."
  assert_contains "$output_file" "summary_failed"
  assert_contains "$output_file" "Current summary: 0 updates, 1 failures"
  assert_contains "$run_dir/activity-summary.md" "- Current summary failures: 1"
  assert_contains "$run_dir/index.tsv" "current summary summary_failed"
}

# Verify --help prints usage without requiring external runtime commands.
test_help_prints_usage() {
  local output_file

  output_file="$WORK_DIR/help.out"
  bash "$REPO_ROOT/src/monitor.sh" --help > "$output_file"
  assert_contains "$output_file" "Usage: bash src/monitor.sh"
}

# Run every fake-command behavior test in a deterministic order.
main() {
  create_fake_commands
  test_help_prints_usage
  test_once_creates_expected_files
  test_prompts_request_detailed_output_and_use_stdin
  test_bounded_progress_and_countdown
  test_unbounded_progress_uses_infinity
  test_env_file_loading
  test_environment_overrides_env_file
  test_failure_records_and_continues
  test_capture_failure_records_and_continues
  test_current_summary_failure_preserves_loop
  printf 'monitor_cli_test: all tests passed\n'
}

main "$@"
