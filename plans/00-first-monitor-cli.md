# Build the First Monitor CLI

This ExecPlan is a living document. The sections `Progress`, `Surprises & Discoveries`, `Decision Log`, and `Outcomes & Retrospective` must be kept up to date as work proceeds.

This file is maintained according to `PLANS.md` in the repository root. It is saved at `plans/00-first-monitor-cli.md` because there were no existing ordered plans when Monitor was bootstrapped.

## Purpose / Big Picture

After this work, a Windows 11 WSL user can run a foreground CLI that periodically captures the full Windows desktop, asks Codex CLI to summarize each screenshot in detail, asks Codex CLI to maintain a detailed run-level current summary, and stores a plain-text activity record under `.monitor/runs/`. The first useful proof is `bash src/monitor.sh --once`: it should create one screenshot, one per-shot summary, `current-summary.md`, an aggregate `activity-summary.md`, an `index.tsv`, and a terminal dashboard showing progress and where everything was saved.

This plan intentionally avoids the OpenAI Platform API. ChatGPT subscription billing and OpenAI Platform API billing are separate, and Monitor v1 should not require `OPENAI_API_KEY`. Instead, it invokes the already installed Codex CLI with image input. Codex usage is still subject to the user's Codex or ChatGPT plan limits and credits.

## Progress

- [x] (2026-05-03 21:40Z) Bootstrap customized the repository for Monitor and created this first implementation plan.
- [x] (2026-05-03 21:52Z) Created `src/monitor.sh` with argument parsing, configuration loading, command validation, capture loop, Codex analyzer invocation, file writes, and terminal status.
- [x] (2026-05-03 21:52Z) Created `tests/monitor_cli_test.sh` with fake capture and fake analyzer commands.
- [x] (2026-05-03 21:52Z) Ran syntax checks and the fake-command test script successfully.
- [x] (2026-05-03 21:53Z) Ran one live Windows 11 WSL smoke test with `bash src/monitor.sh --once`; the first attempt exposed a Codex CLI argument mismatch, and the second attempt succeeded after the fix.
- [x] (2026-05-03 21:52Z) Updated `PRODUCT.md`, `README.md`, and `ARCHITECTURE.md` with current behavior after the CLI and fake tests passed.
- [x] (2026-05-03 22:10Z) Added the live terminal dashboard with progress, countdowns, bounded and unbounded completion display, latest-analysis excerpts, and current-summary excerpts.
- [x] (2026-05-03 22:10Z) Added the per-screenshot Codex current-summary update pass and fake-command tests for success, failure, bounded progress, and unbounded progress.
- [x] (2026-05-03 22:14Z) Fixed current-summary success/failure counters after live smoke exposed command-substitution state loss, then reran fake-command tests and a successful live `--once` smoke.
- [x] (2026-05-03 22:16Z) Changed run directory, screenshot, and summary names to human-readable datetime filenames such as `2026-05-03_18-13-54-0001.png`, then reran syntax, fake-command, and whitespace checks.
- [x] (2026-05-03 22:35Z) Expanded screenshot and current-summary prompts for much more detailed output, piped Codex prompts over stdin, recorded capture failures as recoverable cycle failures, and added fake-command tests for prompt detail, stdin prompting, fuller rollup detail, and capture-failure continuation.
- [x] (2026-05-03 22:39Z) Ran a fresh live `bash src/monitor.sh --once` smoke after the detailed-prompt revision; it captured the host desktop, wrote detailed per-shot and current summaries, and completed with one successful analysis and one successful current-summary update.
- [x] (2026-05-03 23:09Z) Added final terminal printing of the complete detailed `current-summary.md` after bounded invocations finish, and extended fake-command coverage for that terminal output.

## Surprises & Discoveries

- Observation: The repository already includes `scripts/win-screenshot`, which captures the full Windows desktop from WSL by invoking PowerShell and Win32 APIs.
  Evidence: The helper exists at `scripts/win-screenshot` and prints the output path on success.
- Observation: The local environment has Codex CLI installed and its help output supports `codex exec --image <FILE>`.
  Evidence: `codex exec --help` lists `-i, --image <FILE>... Optional image(s) to attach to the initial prompt`.
- Observation: Bash's `printf` builtin treats a format string beginning with `-` as an option unless a safe format such as `printf '%s\n' ...` is used.
  Evidence: The first fake-command test run failed at `printf '- Run started: %s\n'`; changing bullet output to `printf '%s\n' "- Run started: ..."` fixed the test.
- Observation: Codex CLI 0.128.0 does not accept `--ask-for-approval` on the `codex exec` subcommand.
  Evidence: The first live smoke attempt captured a valid PNG but wrote an analyzer log with `error: unexpected argument '--ask-for-approval' found`; using `codex exec -c 'approval_policy="never"' ...` matches the installed help output.
- Observation: Maintaining a model-written current summary after every screenshot doubles successful-cycle Codex calls.
  Evidence: The CLI now runs one image-input `codex exec` for the screenshot and one text-only `codex exec` for `current-summary.md`; the live smoke command should be treated as two Codex calls per successful screenshot.
- Observation: Dashboard output needs different behavior for terminals and redirected test output.
  Evidence: `render_dashboard` uses ANSI screen refresh only for interactive color-capable terminals, while fake-command tests assert readable plain text when stdout is redirected.
- Observation: Bash command substitution runs the called function in a subshell, so counter mutations inside that function are lost.
  Evidence: The first dashboard/current-summary live smoke wrote `summary_updated` but still displayed `Current summary: 0 updates, 0 failures`; changing `update_current_summary` to set global state directly fixed the counters and tests now assert the counts.
- Observation: The first implementation used compact datetime names that were easy to confuse with machine timestamps.
  Evidence: Run directories and per-shot files previously looked like `20260503-181354`; the CLI now uses `YYYY-MM-DD_HH-MM-SS` with a per-shot sequence suffix.
- Observation: The fake-command harness passed even though the real prompt path was too terse for the user's intended output.
  Evidence: `tests/monitor_cli_test.sh` passed before this revision while `src/monitor.sh` still told Codex to "Use concise Markdown"; the revised tests now assert detailed prompt language.
- Observation: Passing the entire prompt as a command-line argument is fragile once `current-summary.md` becomes detailed and grows over time.
  Evidence: Codex CLI 0.128.0 supports `codex exec ... -` to read the prompt from stdin, so the CLI now pipes both image-analysis and current-summary prompts through stdin.
- Observation: Host desktop capture itself works in the current WSL environment.
  Evidence: `scripts/win-screenshot .monitor/smoke/host-desktop-smoke.png` succeeded and wrote a PNG under the gitignored `.monitor/` directory.
- Observation: Capture failures were not covered by the original fake-command tests.
  Evidence: Before this revision, `capture_screenshot` ran under `set -e` outside an error-handling branch; the new `test_capture_failure_records_and_continues` fake command exits nonzero and the run records `capture_failed` rows.
- Observation: The detailed-prompt path works with real Codex CLI stdin prompting.
  Evidence: The live run under `.monitor/runs/2026-05-03_18-37-39/` completed with `analysis_succeeded`, `summary_updated`, a 1,159-word per-screenshot summary, a 1,213-word `current-summary.md`, and a 2,315-word `activity-summary.md`.
- Observation: The live dashboard should remain excerpted while running, but the completed command needs a full narrative in scrollback.
  Evidence: The final-output test now asserts that redirected terminal output contains `Final Detailed Summary` and a lower paragraph from the fake `current-summary.md` that is not part of the normal dashboard excerpt.

## Decision Log

- Decision: Use Codex CLI as the default and only v1 analyzer.
  Rationale: This avoids OpenAI Platform API keys and separate API billing while still providing useful vision-capable analysis through the user's Codex session.
  Date/Author: 2026-05-03 / Codex
- Decision: Run as a foreground loop by default, with `--once` and `--count` for bounded runs.
  Rationale: Foreground execution is transparent, easy to stop with Ctrl-C, and avoids daemon state during the prototype phase.
  Date/Author: 2026-05-03 / Codex
- Decision: Keep screenshots and summaries under `.monitor/runs/` by default.
  Rationale: Screenshots are sensitive. A hidden, gitignored repo-local directory is easy to inspect deliberately while reducing accidental commits.
  Date/Author: 2026-05-03 / Codex
- Decision: Analyzer failures should be recorded and the loop should continue.
  Rationale: A transient Codex failure should not destroy the rest of a monitoring session; the user can still see which timestamp failed and inspect the saved screenshot.
  Date/Author: 2026-05-03 / Codex
- Decision: Add `MONITOR_ENV_FILE` as a test hook.
  Rationale: Tests need to verify `.env` loading and precedence without touching any real user `.env` in the repository root.
  Date/Author: 2026-05-03 / Codex
- Decision: Render a live dashboard instead of printing one full status block per cycle in interactive terminals.
  Rationale: The user needs visible progress immediately after invoking the CLI, including countdowns and a concise view of the latest analysis and current summary.
  Date/Author: 2026-05-03 / Codex
- Decision: Refresh `current-summary.md` with Codex after every successful screenshot analysis.
  Rationale: The user specifically wanted the current summary to track activity across time periods, and selected the every-screenshot summary depth when asked.
  Date/Author: 2026-05-03 / Codex
- Decision: Add `MONITOR_TEST_STOP_AFTER_ITERATIONS` as a test-only loop stop hook.
  Rationale: Tests need to verify unbounded progress output without starting a truly infinite run.
  Date/Author: 2026-05-03 / Codex
- Decision: Ask Codex for detailed, evidence-dense Markdown rather than concise summaries.
  Rationale: The user needs enough visible detail to reconstruct activity later without reopening every sensitive screenshot.
  Date/Author: 2026-05-03 / Codex
- Decision: Pipe Codex prompts over stdin with `codex exec ... -`.
  Rationale: Detailed prompts include the growing previous `current-summary.md`; stdin avoids command-line length limits and keeps the Codex command contract stable as summaries grow.
  Date/Author: 2026-05-03 / Codex
- Decision: Treat capture failures as recorded cycle failures instead of immediate script aborts.
  Rationale: A transient screenshot failure should be visible in the run record and should not stop a bounded or unbounded monitoring session before later cycles can succeed.
  Date/Author: 2026-05-03 / Codex
- Decision: Print the full final `current-summary.md` after bounded invocations complete.
  Rationale: The user wants the completed tool invocation to leave the complete detailed summary in terminal output, while the live dashboard should stay compact during capture and analysis.
  Date/Author: 2026-05-03 / Codex

## Outcomes & Retrospective

Implemented `src/monitor.sh` and `tests/monitor_cli_test.sh`. The CLI supports the planned foreground loop, `.env` loading, `--once`, `--count`, fake-command test hooks, Codex CLI screenshot analysis, Codex CLI current-summary updates, detailed per-shot summaries, detailed current summaries, deterministic aggregate summaries, `current-summary.md`, `index.tsv`, capture failure continuation, analyzer failure continuation, current-summary failure continuation, stdin-fed Codex prompts, final terminal printing of the complete detailed `current-summary.md`, and human-readable datetime artifact names. Fake-command validation passes without capturing the real desktop or consuming Codex usage. A live Windows 11 WSL smoke test passed after the dashboard/current-summary revision and before the filename readability change; the successful run wrote one PNG, one per-shot Markdown summary, `current-summary.md`, `activity-summary.md`, `index.tsv`, and analyzer logs under `.monitor/runs/20260503-181354/`. A host-capture-only smoke wrote `.monitor/smoke/host-desktop-smoke.png`. A fresh live Codex smoke after the detailed-prompt revision completed under `.monitor/runs/2026-05-03_18-37-39/` with one PNG, one detailed per-shot Markdown summary, `current-summary.md`, `activity-summary.md`, `index.tsv`, and analyzer logs.

## Context and Orientation

Monitor is a Bash-first prototype for Ubuntu running inside Windows 11 WSL. It should capture the Windows host desktop and produce a local text timeline of visible activity. The current repository contains project control documents, `.env.example`, `.gitignore`, package metadata for contributor tooling, and `scripts/win-screenshot`.

`scripts/win-screenshot` is the existing capture helper. It accepts an optional output PNG path, creates parent directories, captures the full Windows virtual desktop through PowerShell, saves a PNG, and prints the saved path. The first CLI must call this helper instead of copying its PowerShell or Win32 logic.

Codex CLI is the analyzer. In this plan, "analyzer" means the command that turns one screenshot into one text summary. For v1, the analyzer command is `codex exec` with an attached image. A future local OCR or local vision model can replace this boundary later, but not in this plan.

The important root documents are:

- `PRODUCT.md`: Monitor has a runnable foreground CLI for screenshot capture, Codex CLI summaries, current-summary updates, and live dashboard output.
- `ROADMAP.md`: The current priority is a simple foreground CLI, not a background daemon, web UI, or direct API integration.
- `ARCHITECTURE.md`: The capture helper owns Windows desktop capture; the analyzer boundary should stay command-based; `.monitor/` is sensitive and gitignored.
- `CODESTYLE.md`: Bash scripts should use strict mode, validate commands, quote expansions, and include useful function comments.
- `DESIGN.md`: The user experience is terminal output and text files. It should be transparent about screenshot capture, save paths, analyzer status, and errors.
- `AGENTS.md`: Do not add direct OpenAI Platform API calls in v1.

Official references for the billing and Codex CLI assumptions:

- Billing settings in ChatGPT vs Platform: `https://help.openai.com/en/articles/9039756`
- ChatGPT Plus and API usage distinction: `https://help.openai.com/en/articles/6950777-what-is-chatgpt-plus%23.otf`
- Codex in ChatGPT: `https://help.openai.com/en/articles/11369540-codex-in-chatgpt`
- Codex rate card: `https://help.openai.com/en/articles/20001106-codex-rate-card`
- Codex CLI docs: `https://developers.openai.com/codex/cli`

## Plan of Work

Create `src/monitor.sh` as the only runtime script for this milestone. It should parse flags, load local configuration, validate required commands, create a run directory, run the capture/analyze/write loop, update the current summary, render terminal status, and exit cleanly.

Create `tests/monitor_cli_test.sh` as a self-contained Bash test harness. It should create a temporary workspace, run `src/monitor.sh` with fake capture and analyzer commands, and assert the expected files and output. The test must not call real Codex or capture the real desktop.

Update root control documents only after the CLI behavior is real. `PRODUCT.md` should move the CLI from planned to current capability. `README.md` should replace future-tense validation with actual commands. `ARCHITECTURE.md` should name the implemented script and tests as current code, not planned code.

## Concrete Steps

From `/home/caleb/monitor`, create the source and test directories:

    mkdir -p src tests

Create `src/monitor.sh` with:

- a file header comment
- `set -euo pipefail`
- usage text for `--help`
- default constants for analyzer, interval, output directory, and optional Codex model
- `.env` loading that only fills unset variables
- argument parsing for `--interval`, `--count`, `--output-dir`, `--analyzer`, `--codex-model`, `--once`, and `--help`
- validation for positive integer intervals and counts
- command validation for `date`, `mkdir`, `mktemp`, `sleep`, `powershell.exe`, `wslpath`, `codex`, and `scripts/win-screenshot`
- optional test hooks through environment variables:
  - `MONITOR_CAPTURE_COMMAND` may override `scripts/win-screenshot`
  - `MONITOR_CODEX_COMMAND` may override `codex`
  - `MONITOR_SLEEP_COMMAND` may override `sleep`
  - `MONITOR_TEST_STOP_AFTER_ITERATIONS` may stop an otherwise unbounded run during tests
- run directory creation under `<output-dir>/<YYYY-MM-DD_HH-MM-SS>`
- per-run subdirectories `screenshots/` and `summaries/`
- files `current-summary.md`, `activity-summary.md`, and `index.tsv`

The `.env` loading must preserve environment precedence. Implement it as a small function that reads `.env` only if it exists, ignores blank lines and comments, accepts simple `KEY=VALUE` lines, and exports a key only when that key is not already set. Do not print loaded values. If parsing quoted values becomes complex, keep `.env.example` unquoted and document that v1 expects simple values.

The capture loop should:

1. build an ISO-like screenshot ID safe for Windows-visible filenames, such as `2026-05-03_17-42-00-0001`
2. call the capture command with `screenshots/<shot-id>.png`
3. call the analyzer for that screenshot
4. write `summaries/<shot-id>.md`
5. update `activity-summary.md`
6. append one row to `index.tsv`
7. print terminal status
8. stop if `--once` was used or if `--count` has been reached
9. otherwise sleep for the configured interval

The Codex analyzer function should pipe its prompt over stdin and call:

    codex exec -c 'approval_policy="never"' --image "$screenshot_path" --sandbox read-only --ephemeral --cd "$REPO_ROOT" --output-last-message "$summary_path" -

If `--codex-model` or `MONITOR_CODEX_MODEL` is set, include `--model "$model"` before the prompt. If `MONITOR_CODEX_COMMAND` is set for tests, use that command path in place of `codex` but keep the same output contract when possible.

The prompt should ask Codex to produce detailed, evidence-dense Markdown with these headings:

    # Screenshot Summary
    # Visible Activity
    # Notable Changes
    # Uncertainty

It should instruct Codex to summarize only visible desktop evidence, avoid inventing private intent, avoid reproducing visible secret-like values, preserve concrete application, file, command, dialog, browser, notification, and error details, and mention uncertainty when the screenshot is ambiguous.

A later revision added a model-written run summary after every successful screenshot. After image analysis succeeds, call Codex CLI again with the previous `current-summary.md` and latest screenshot summary, then replace `current-summary.md` if the command succeeds. If the current-summary update fails, keep the previous `current-summary.md`, record the failure, and continue the monitoring loop.

The deterministic aggregate summary should remain simple but include enough detail to be useful after the prompts become longer. After each screenshot attempt, rewrite `activity-summary.md` with:

- run start timestamp
- analyzer name
- total screenshots attempted
- total successful summaries
- total failed summaries
- latest summary detail
- current summary detail
- a chronological list of per-screenshot summary links

The aggregate file is still a deterministic text rollup maintained by Bash. The model-written run narrative belongs in `current-summary.md`.

On analyzer failure, write a summary file with a clear failure heading, append an `analysis_failed` row to `index.tsv`, update `activity-summary.md`, print the error status, and continue unless the run was `--once` or the count has been reached.

On capture failure, write a summary file explaining that no usable screenshot was produced, append a `capture_failed` row to `index.tsv`, update `activity-summary.md`, print the error status, and continue unless the run was `--once` or the count has been reached.

Create `tests/monitor_cli_test.sh` with:

- a file header comment
- strict mode
- a temporary test directory cleaned up on exit
- fake capture command that writes a small placeholder PNG-like file or text file at the requested output path and prints the path
- fake analyzer command that writes a known Markdown summary to the path passed after `--output-last-message`, consumes stdin prompts when `-` is used, and can record prompt text for assertions
- fake analyzer failure command that exits nonzero
- fake capture failure command that exits nonzero
- fake sleep command that records sleep requests without delaying tests
- assertions for `--once`, `.env` loading, environment precedence over `.env`, file layout, `index.tsv`, aggregate summary detail, detailed prompt text, stdin prompt delivery, bounded progress, unbounded progress, analyzer failure continuation with `--count 2`, capture failure continuation with `--count 2`, and current-summary failure continuation

After implementation, run:

    bash -n scripts/win-screenshot src/monitor.sh tests/monitor_cli_test.sh
    tests/monitor_cli_test.sh

Then run a live smoke test on Windows 11 WSL after `codex login`:

    bash src/monitor.sh --once

The expected result is terminal dashboard output showing progress `1/1`, interval `60s`, analyzer `codex`, output directory `.monitor/runs/...`, a latest screenshot path, latest analysis path, latest analysis excerpt, and current summary excerpt. After the final dashboard, the terminal should print `Final Detailed Summary` followed by the complete contents of `current-summary.md`. The run directory should contain one PNG, one Markdown per-shot summary, `current-summary.md`, `activity-summary.md`, and `index.tsv`.

## Validation and Acceptance

Acceptance for the implemented CLI:

- `bash src/monitor.sh --help` prints usage and exits successfully.
- `bash src/monitor.sh --once` creates one screenshot and one summary when run in a real Windows 11 WSL environment with Codex CLI logged in.
- `bash src/monitor.sh --interval 1 --count 2` attempts two screenshots and exits after the second attempt.
- Bounded runs show `x/y`, percentage complete, next-screenshot countdown, and estimated time to completion.
- Bounded runs print the complete final detailed `current-summary.md` to terminal output after the run finishes.
- Unbounded runs show `x/∞`, `∞%`, and `∞` time to completion.
- Successful screenshot analysis refreshes `current-summary.md`; current-summary failures are recorded without stopping the loop.
- Codex prompts are sent over stdin and request detailed evidence-dense summaries.
- Missing required commands produce a clear error before a run starts.
- Invalid interval and count values produce a clear error.
- `.env` settings are loaded when shell variables are absent.
- Shell environment variables override `.env`.
- Analyzer failure records an error summary and does not prevent the next iteration in a multi-count run.
- Capture failure records a `capture_failed` summary and does not prevent the next iteration in a multi-count run.
- `.monitor/` remains ignored by git.

Acceptance for documentation:

- `README.md` documents the actual CLI commands once implemented.
- `PRODUCT.md` accurately distinguishes current behavior from future direction.
- `ARCHITECTURE.md` names `src/monitor.sh` and `tests/monitor_cli_test.sh` as implemented surfaces.

## Visual Evidence

Browser or Electron visual evidence is not applicable. Monitor v1 is a terminal CLI and text-file workflow. The screenshot files produced by Monitor are product inputs, not UI review artifacts.

Validation replaces visual review with terminal transcripts, generated file checks, and a live `--once` smoke test on Windows 11 WSL.

## Idempotence and Recovery

Repeated runs should create new timestamped directories under `.monitor/runs/` and should not overwrite previous runs.

Tests should create temporary directories and clean them up automatically.

If a live smoke test fails because Codex is not logged in, run `codex login` and retry. If desktop capture fails, run `scripts/win-screenshot /tmp/monitor-smoke.png` directly to isolate WSL-to-Windows capture issues.

If the analyzer prompt produces poor summaries, adjust only the prompt text and rerun the fake tests plus one live smoke test.

## Artifacts and Notes

Expected run layout:

    .monitor/runs/2026-05-03_17-42-00/
      screenshots/
        2026-05-03_17-42-00-0001.png
        2026-05-03_17-42-00-0001.capture.log
      summaries/
        2026-05-03_17-42-00-0001.md
        2026-05-03_17-42-00-0001.analyzer.log
      current-summary.analyzer.log
      current-summary.md
      activity-summary.md
      index.tsv

Expected `index.tsv` columns:

    timestamp	status	screenshot_path	summary_path	message

Expected dashboard output shape:

    Monitor
    Phase: cycle complete
    Progress: 1/1 (100%) [########################]
    Interval: 60s
    Next screenshot: complete
    Time to completion: complete
    Analyzer: codex
    Run directory: .monitor/runs/2026-05-03_17-42-00
    Screenshots: 1 attempted, 1 analyzed, 0 failed
    Current summary: 1 updates, 0 failures
    Latest screenshot: .monitor/runs/2026-05-03_17-42-00/screenshots/2026-05-03_17-42-00-0001.png
    Latest analysis: .monitor/runs/2026-05-03_17-42-00/summaries/2026-05-03_17-42-00-0001.md

## Interfaces and Dependencies

`src/monitor.sh` should expose a CLI interface only. No library API is required.

Supported flags:

- `--interval SECONDS`
- `--count N`
- `--output-dir DIR`
- `--analyzer codex`
- `--codex-model MODEL`
- `--once`
- `--help`

Supported environment variables:

- `MONITOR_ANALYZER`
- `MONITOR_INTERVAL_SECONDS`
- `MONITOR_OUTPUT_DIR`
- `MONITOR_CODEX_MODEL`
- `MONITOR_ENV_FILE` for tests
- `MONITOR_CAPTURE_COMMAND` for tests
- `MONITOR_CODEX_COMMAND` for tests
- `MONITOR_SLEEP_COMMAND` for tests
- `MONITOR_TEST_STOP_AFTER_ITERATIONS` for tests

Required external commands for real runs:

- `bash`
- `date`
- `mkdir`
- `mktemp`
- `mv`
- `cat`
- `sleep`
- `powershell.exe`
- `wslpath`
- `codex`
- `scripts/win-screenshot`

The image analyzer command contract is: given one screenshot path, one output summary path, and a prompt on stdin, write a Markdown summary to the output path and exit zero on success. The current-summary command contract is: given the previous current summary and latest screenshot summary in the stdin prompt plus one output path, write a Markdown run summary to that output path and exit zero on success. On nonzero exit, the caller records the failure and continues according to the loop rules.

## Revision Notes

- 2026-05-03: Initial ExecPlan created during project bootstrap. It records the Codex CLI analyzer decision and avoids direct OpenAI Platform API usage.
- 2026-05-03: Implemented the first CLI and fake-command tests. Added `MONITOR_ENV_FILE` as a test hook, recorded the Bash `printf` discovery from the first test run, corrected the Codex CLI approval argument after the first live smoke attempt, and recorded the successful live smoke run.
- 2026-05-03: Revised the plan and implementation for live dashboard output, bounded and unbounded progress display, per-screenshot current-summary updates, and new fake-command coverage for the polished terminal workflow.
- 2026-05-03: Changed generated run, screenshot, summary, and analyzer-log artifact names to human-readable datetime names.
- 2026-05-03: Expanded summary depth, changed Codex prompts to stdin, kept fuller latest/current detail in `activity-summary.md`, and added fake-command coverage for detailed prompts and capture-failure continuation.
