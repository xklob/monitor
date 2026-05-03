#!/usr/bin/env bash
# Behavioral tests for the Monitor CLI. The tests use fake capture and analyzer
# commands so they do not capture the real desktop, call Codex, or consume Codex
# plan usage while verifying file layout, configuration, and failure handling.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)
WORK_DIR=$(mktemp -d)

cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

fail() {
  printf 'test failed: %s\n' "$*" >&2
  exit 1
}

assert_file_exists() {
  [[ -f "$1" ]] || fail "expected file to exist: $1"
}

assert_dir_exists() {
  [[ -d "$1" ]] || fail "expected directory to exist: $1"
}

assert_contains() {
  local file=$1
  local expected=$2

  grep -F "$expected" "$file" >/dev/null || fail "expected '$expected' in $file"
}

assert_equals() {
  local expected=$1
  local actual=$2
  local label=$3

  [[ "$expected" == "$actual" ]] || fail "$label: expected '$expected', got '$actual'"
}

latest_run_dir() {
  local runs_root=$1
  find "$runs_root" -mindepth 1 -maxdepth 1 -type d | sort | tail -n 1
}

count_files() {
  local path=$1
  local pattern=$2

  find "$path" -type f -name "$pattern" | wc -l | tr -d ' '
}

create_fake_commands() {
  fake_capture="$WORK_DIR/fake-capture"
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

  cat > "$fake_codex" <<'FAKE_CODEX'
#!/usr/bin/env bash
set -euo pipefail
summary_path=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-last-message)
      summary_path=$2
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done
[[ -n "$summary_path" ]] || exit 2
mkdir -p "$(dirname "$summary_path")"
cat > "$summary_path" <<'SUMMARY'
# Screenshot Summary

The desktop shows a fake test session.

# Visible Activity

A terminal-oriented Monitor test is running.

# Notable Changes

The fake analyzer produced deterministic output.

# Uncertainty

This is synthetic test output.
SUMMARY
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

  chmod +x "$fake_capture" "$fake_codex" "$fake_codex_fail" "$fake_sleep"
}

run_monitor() {
  local output_file=$1
  shift

  MONITOR_CAPTURE_COMMAND="$fake_capture" \
  MONITOR_CODEX_COMMAND="$fake_codex" \
  MONITOR_SLEEP_COMMAND="$fake_sleep" \
  MONITOR_ENV_FILE="$WORK_DIR/missing.env" \
  MONITOR_TEST_SLEEP_LOG="$WORK_DIR/sleep.log" \
  bash "$REPO_ROOT/src/monitor.sh" "$@" > "$output_file"
}

test_once_creates_expected_files() {
  local output_file runs_root run_dir

  output_file="$WORK_DIR/once.out"
  runs_root="$WORK_DIR/once-runs"
  run_monitor "$output_file" --once --output-dir "$runs_root"
  run_dir=$(latest_run_dir "$runs_root")

  assert_dir_exists "$run_dir/screenshots"
  assert_dir_exists "$run_dir/summaries"
  assert_file_exists "$run_dir/activity-summary.md"
  assert_file_exists "$run_dir/index.tsv"
  assert_equals "1" "$(count_files "$run_dir/screenshots" '*.png')" "screenshot count"
  assert_equals "1" "$(count_files "$run_dir/summaries" '*.md')" "summary count"
  assert_contains "$output_file" "Screenshots attempted: 1"
  assert_contains "$output_file" "Successful summaries: 1"
  assert_contains "$output_file" "Analyzer: codex"
  assert_contains "$run_dir/activity-summary.md" "The desktop shows a fake test session."
  assert_contains "$run_dir/index.tsv" "analysis_succeeded"
}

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
  assert_contains "$output_file" "Failed summaries: 2"
  assert_contains "$run_dir/activity-summary.md" "Analysis failed for this screenshot."
}

test_help_prints_usage() {
  local output_file

  output_file="$WORK_DIR/help.out"
  bash "$REPO_ROOT/src/monitor.sh" --help > "$output_file"
  assert_contains "$output_file" "Usage: bash src/monitor.sh"
}

main() {
  create_fake_commands
  test_help_prints_usage
  test_once_creates_expected_files
  test_env_file_loading
  test_environment_overrides_env_file
  test_failure_records_and_continues
  printf 'monitor_cli_test: all tests passed\n'
}

main "$@"
