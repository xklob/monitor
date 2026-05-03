#!/usr/bin/env bash
# Monitor is the foreground CLI for the WSL desktop activity summarizer. It
# loads local settings, captures Windows desktop screenshots through the
# repository helper, asks Codex CLI to summarize each image, and writes sensitive
# run artifacts under a gitignored output directory.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)

DEFAULT_ANALYZER="codex"
DEFAULT_INTERVAL_SECONDS="60"
DEFAULT_OUTPUT_DIR=".monitor/runs"
DEFAULT_CAPTURE_COMMAND="$REPO_ROOT/scripts/win-screenshot"
DEFAULT_CODEX_COMMAND="codex"
DEFAULT_SLEEP_COMMAND="sleep"

usage() {
  cat <<'USAGE'
Usage: bash src/monitor.sh [options]

Capture Windows desktop screenshots from WSL, summarize them with Codex CLI,
and write local text activity summaries.

Options:
  --interval SECONDS    Seconds between screenshots. Default: 60.
  --count N             Stop after N screenshots. Default: unlimited.
  --output-dir DIR      Directory that receives timestamped run folders.
                        Default: .monitor/runs.
  --analyzer NAME       Analyzer backend. Only "codex" is supported in v1.
  --codex-model MODEL   Optional Codex model override.
  --once                Capture and analyze one screenshot.
  -h, --help            Show this help.

Environment:
  MONITOR_ANALYZER
  MONITOR_INTERVAL_SECONDS
  MONITOR_OUTPUT_DIR
  MONITOR_CODEX_MODEL

Test hooks:
  MONITOR_ENV_FILE
  MONITOR_CAPTURE_COMMAND
  MONITOR_CODEX_COMMAND
  MONITOR_SLEEP_COMMAND
USAGE
}

die() {
  printf 'monitor: %s\n' "$*" >&2
  exit 1
}

is_positive_integer() {
  [[ "${1:-}" =~ ^[1-9][0-9]*$ ]]
}

command_available() {
  local command_name=$1

  if [[ "$command_name" == */* ]]; then
    [[ -x "$command_name" ]]
  else
    command -v "$command_name" >/dev/null 2>&1
  fi
}

require_command() {
  local command_name=$1
  local description=$2

  if ! command_available "$command_name"; then
    die "$description is required but was not found: $command_name"
  fi
}

resolve_path() {
  local path_value=$1

  case "$path_value" in
    /*) printf '%s\n' "$path_value" ;;
    *) printf '%s\n' "$REPO_ROOT/$path_value" ;;
  esac
}

trim_cr() {
  local value=$1
  printf '%s\n' "${value%$'\r'}"
}

load_env_file() {
  local env_file=$1
  local line key value

  [[ -f "$env_file" ]] || return 0

  while IFS= read -r line || [[ -n "$line" ]]; do
    line=$(trim_cr "$line")

    case "$line" in
      ''|'#'*) continue ;;
    esac

    if [[ "$line" != *=* ]]; then
      die "invalid .env line without KEY=VALUE syntax in $env_file: $line"
    fi

    key=${line%%=*}
    value=${line#*=}

    if [[ ! "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      die "invalid .env variable name in $env_file: $key"
    fi

    if [[ -z ${!key+x} ]]; then
      printf -v "$key" '%s' "$value"
      export "$key"
    fi
  done < "$env_file"
}

parse_args() {
  analyzer=${MONITOR_ANALYZER:-$DEFAULT_ANALYZER}
  interval_seconds=${MONITOR_INTERVAL_SECONDS:-$DEFAULT_INTERVAL_SECONDS}
  output_dir=${MONITOR_OUTPUT_DIR:-$DEFAULT_OUTPUT_DIR}
  codex_model=${MONITOR_CODEX_MODEL:-}
  count_limit=""
  once="false"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --interval)
        [[ $# -ge 2 ]] || die "--interval requires SECONDS"
        interval_seconds=$2
        shift 2
        ;;
      --count)
        [[ $# -ge 2 ]] || die "--count requires N"
        count_limit=$2
        shift 2
        ;;
      --output-dir)
        [[ $# -ge 2 ]] || die "--output-dir requires DIR"
        output_dir=$2
        shift 2
        ;;
      --analyzer)
        [[ $# -ge 2 ]] || die "--analyzer requires NAME"
        analyzer=$2
        shift 2
        ;;
      --codex-model)
        [[ $# -ge 2 ]] || die "--codex-model requires MODEL"
        codex_model=$2
        shift 2
        ;;
      --once)
        once="true"
        count_limit="1"
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "unknown argument: $1"
        ;;
    esac
  done
}

validate_config() {
  if [[ "$analyzer" != "codex" ]]; then
    die "unsupported analyzer '$analyzer'; v1 only supports 'codex'"
  fi

  is_positive_integer "$interval_seconds" || die "--interval must be a positive integer"

  if [[ -n "$count_limit" ]]; then
    is_positive_integer "$count_limit" || die "--count must be a positive integer"
  fi
}

validate_commands() {
  capture_command=${MONITOR_CAPTURE_COMMAND:-$DEFAULT_CAPTURE_COMMAND}
  codex_command=${MONITOR_CODEX_COMMAND:-$DEFAULT_CODEX_COMMAND}
  sleep_command=${MONITOR_SLEEP_COMMAND:-$DEFAULT_SLEEP_COMMAND}

  require_command "date" "date"
  require_command "mkdir" "mkdir"
  require_command "mktemp" "mktemp"
  require_command "$sleep_command" "sleep command"
  require_command "$capture_command" "capture command"
  require_command "$codex_command" "Codex analyzer command"

  if [[ -z ${MONITOR_CAPTURE_COMMAND+x} ]]; then
    require_command "powershell.exe" "powershell.exe for Windows desktop capture"
    require_command "wslpath" "wslpath for Windows desktop capture"
  fi
}

create_run_dir() {
  local output_root=$1
  local stamp base candidate suffix

  stamp=$(date +%Y%m%d-%H%M%S)
  base="$output_root/$stamp"
  candidate=$base
  suffix=2

  while [[ -e "$candidate" ]]; do
    candidate="$base-$suffix"
    suffix=$((suffix + 1))
  done

  mkdir -p "$candidate/screenshots" "$candidate/summaries"
  printf '%s\n' "$candidate"
}

summary_excerpt() {
  local summary_file=$1
  local max_lines=${2:-8}
  local line line_count

  line_count=0
  while IFS= read -r line && [[ $line_count -lt $max_lines ]]; do
    printf '%s\n' "$line"
    line_count=$((line_count + 1))
  done < "$summary_file"
}

first_log_line() {
  local log_file=$1
  local line

  if [[ -s "$log_file" ]]; then
    IFS= read -r line < "$log_file" || line="analysis command failed"
    printf '%s\n' "${line//$'\t'/ }"
  else
    printf '%s\n' "analysis command failed"
  fi
}

append_index_row() {
  local timestamp=$1
  local status=$2
  local screenshot_path=$3
  local summary_path=$4
  local message=$5

  message=${message//$'\t'/ }
  message=${message//$'\n'/ }
  printf '%s\t%s\t%s\t%s\t%s\n' "$timestamp" "$status" "$screenshot_path" "$summary_path" "$message" >> "$index_file"
}

write_failure_summary() {
  local summary_path=$1
  local screenshot_path=$2
  local message=$3

  cat > "$summary_path" <<FAILURE
# Screenshot Summary

Analysis failed for this screenshot.

# Visible Activity

No activity summary is available because the analyzer command failed.

# Notable Changes

No changes were inferred.

# Uncertainty

The screenshot was saved at \`$screenshot_path\`, but Codex CLI did not produce a successful summary.

Failure: $message
FAILURE
}

write_activity_summary() {
  local latest_summary_path=$1
  local latest_status=$2
  local line timestamp status screenshot_path summary_path message

  {
    printf '# Monitor Activity Summary\n\n'
    printf '%s\n' "- Run started: $run_started_at"
    printf '%s\n' "- Analyzer: $analyzer"
    printf '%s\n' "- Interval: ${interval_seconds}s"
    printf '%s\n' "- Screenshots attempted: $screenshots_attempted"
    printf '%s\n' "- Successful summaries: $successful_summaries"
    printf '%s\n' "- Failed summaries: $failed_summaries"
    printf '%s\n\n' "- Latest status: $latest_status"

    printf '## Latest Summary Excerpt\n\n'
    if [[ -f "$latest_summary_path" ]]; then
      summary_excerpt "$latest_summary_path" 8
    else
      printf 'No summary file exists yet.\n'
    fi

    printf '\n## Timeline\n\n'
    if [[ -f "$index_file" ]]; then
      while IFS=$'\t' read -r timestamp status screenshot_path summary_path message; do
        [[ "$timestamp" == "timestamp" ]] && continue
        printf '%s\n' "- $timestamp [$status] $summary_path"
        if [[ -n "${message:-}" ]]; then
          printf '  %s\n' "$message"
        fi
      done < "$index_file"
    fi
  } > "$activity_summary_file"
}

print_status() {
  local latest_screenshot_path=$1
  local latest_summary_path=$2
  local latest_status=$3

  cat <<STATUS
Monitor run: $run_dir
Analyzer: $analyzer
Interval: ${interval_seconds}s
Screenshots attempted: $screenshots_attempted
Successful summaries: $successful_summaries
Failed summaries: $failed_summaries
Latest status: $latest_status
Latest screenshot: $latest_screenshot_path
Latest summary: $latest_summary_path
Activity summary: $activity_summary_file
STATUS

  if [[ -f "$latest_summary_path" ]]; then
    printf 'Current activity summary:\n'
    summary_excerpt "$latest_summary_path" 6
  fi
}

codex_prompt() {
  cat <<'PROMPT'
Summarize this desktop screenshot for a private local activity journal.

Use concise Markdown with exactly these headings:
# Screenshot Summary
# Visible Activity
# Notable Changes
# Uncertainty

Only describe visible evidence in the screenshot. Do not infer private intent,
identity, credentials, or facts that are not visible. If the image is ambiguous,
say what is uncertain.
PROMPT
}

run_codex_analyzer() {
  local screenshot_path=$1
  local summary_path=$2
  local prompt
  local command_args

  prompt=$(codex_prompt)
  command_args=("$codex_command" exec -c 'approval_policy="never"' --image "$screenshot_path" --sandbox read-only --ephemeral --output-last-message "$summary_path")

  if [[ -n "$codex_model" ]]; then
    command_args+=(--model "$codex_model")
  fi

  command_args+=("$prompt")
  "${command_args[@]}"
}

capture_screenshot() {
  local screenshot_path=$1
  "$capture_command" "$screenshot_path" >/dev/null
}

run_iteration() {
  local shot_id screenshot_path summary_path analyzer_log_path latest_status failure_message

  screenshots_attempted=$((screenshots_attempted + 1))
  shot_id="$(date +%Y%m%d-%H%M%S)-$(printf '%04d' "$screenshots_attempted")"
  screenshot_path="$run_dir/screenshots/$shot_id.png"
  summary_path="$run_dir/summaries/$shot_id.md"
  analyzer_log_path="$run_dir/summaries/$shot_id.analyzer.log"

  capture_screenshot "$screenshot_path"

  if run_codex_analyzer "$screenshot_path" "$summary_path" > "$analyzer_log_path" 2>&1 && [[ -s "$summary_path" ]]; then
    successful_summaries=$((successful_summaries + 1))
    latest_status="analysis_succeeded"
    append_index_row "$shot_id" "$latest_status" "$screenshot_path" "$summary_path" "summary written"
  else
    failed_summaries=$((failed_summaries + 1))
    latest_status="analysis_failed"
    failure_message=$(first_log_line "$analyzer_log_path")
    write_failure_summary "$summary_path" "$screenshot_path" "$failure_message"
    append_index_row "$shot_id" "$latest_status" "$screenshot_path" "$summary_path" "$failure_message"
  fi

  write_activity_summary "$summary_path" "$latest_status"
  print_status "$screenshot_path" "$summary_path" "$latest_status"
}

main() {
  local env_file output_root

  env_file=${MONITOR_ENV_FILE:-$REPO_ROOT/.env}
  load_env_file "$env_file"
  parse_args "$@"
  validate_config
  validate_commands

  output_root=$(resolve_path "$output_dir")
  mkdir -p "$output_root"
  run_dir=$(create_run_dir "$output_root")
  run_started_at=$(date +%Y-%m-%dT%H:%M:%S%z)
  index_file="$run_dir/index.tsv"
  activity_summary_file="$run_dir/activity-summary.md"
  screenshots_attempted=0
  successful_summaries=0
  failed_summaries=0

  printf 'timestamp\tstatus\tscreenshot_path\tsummary_path\tmessage\n' > "$index_file"

  while :; do
    run_iteration

    if [[ -n "$count_limit" && "$screenshots_attempted" -ge "$count_limit" ]]; then
      break
    fi

    "$sleep_command" "$interval_seconds"
  done
}

main "$@"
