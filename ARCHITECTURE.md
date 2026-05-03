# Architecture: Monitor

This document explains where Monitor's responsibilities live and which boundaries should stay intact as the prototype grows.

## System Overview

Monitor is a WSL-first CLI utility for capturing the Windows desktop and summarizing visible activity over time. The current implementation is organized around a small Bash entrypoint that coordinates screenshot capture, Codex CLI image analysis, Codex CLI run-summary updates, local text-file storage, and terminal dashboard output.

The codebase keeps capture, analysis, storage, and reporting as separate functions even though they currently live in one Bash script. That separation matters because future versions may swap Codex CLI analysis for a local OCR or local vision backend.

## Codemap

- `scripts/win-screenshot` - Existing Windows/WSL capture helper. It shells out to PowerShell and Win32 APIs to save a full desktop PNG.
- `src/monitor.sh` - CLI entrypoint. It parses flags, loads `.env`, runs the foreground loop, calls capture and analyzer commands, updates summary files, and renders the terminal dashboard.
- `tests/monitor_cli_test.sh` - Bash test script. It exercises CLI behavior with fake capture and fake analyzer commands.
- `.monitor/runs/` - Default local artifact root for sensitive run output. This path is ignored by git.
- `.env.example` - Documents local Monitor settings. It must not contain secrets.
- `plans/` - Stores ordered ExecPlans. The first implementation plan is `plans/00-first-monitor-cli.md`.
- `.codex/config.toml` - Project-scoped Codex defaults for contributors. It is not Monitor runtime configuration.
- `.agents/skills/` - Repo-local agent workflows for bootstrap, clarification, and browser automation.

## Main Flows

The monitoring flow starts when a user runs `bash src/monitor.sh`. The script loads `.env` if present, applies shell environment values and CLI flags, creates a human-readable timestamped run directory, and enters a foreground loop. Each iteration calls `scripts/win-screenshot`, sends the resulting PNG to `codex exec --image`, writes a detailed per-screenshot summary using the same human-readable datetime base name as the screenshot, runs a second text-only `codex exec` call to refresh `current-summary.md` after successful image analysis, updates the aggregate `activity-summary.md`, appends an `index.tsv` row, renders the dashboard, and sleeps until the next interval. Both Codex prompts are piped over stdin with `-` instead of passed as long command-line arguments. When a bounded invocation finishes, the script renders the final complete dashboard and then prints the full `current-summary.md` once for terminal scrollback.

The test flow avoids real desktop capture and real Codex usage. Tests provide fake commands that write known outputs, then verify that the CLI creates the expected files, sends detailed prompts over stdin, and continues after capture and analyzer failures.

## Architectural Invariants

Screenshot and summary artifacts must stay under `.monitor/` by default and must remain ignored by git.

Monitor runtime configuration belongs in environment variables, `.env`, and CLI flags. `.codex/config.toml` is only for Codex contributor defaults.

The capture helper owns Windows desktop capture. The CLI calls `scripts/win-screenshot` rather than copying its Win32 or PowerShell logic.

The analyzer boundary must be command-based. The CLI can default to Codex CLI, but it should be possible to add another analyzer command later without rewriting the capture loop.

The first implementation should not require an OpenAI Platform API key.

## Boundaries & External Dependencies

The WSL-to-Windows boundary is owned by `scripts/win-screenshot`. It depends on `powershell.exe` and `wslpath`.

The model-analysis boundary is owned by the analyzer command. For v1, that command is Codex CLI. Screenshots cross this boundary during image analysis and per-screenshot summaries cross it again during current-summary updates, so both steps may use the user's Codex session.

The filesystem boundary is local and sensitive. Run artifacts are written under `.monitor/runs/<YYYY-MM-DD_HH-MM-SS>/`; contributors should not add generated run artifacts to git. Each run currently contains `screenshots/`, `summaries/`, `current-summary.md`, `activity-summary.md`, and `index.tsv`.

## Cross-Cutting Concerns

### Privacy

Screenshots can contain passwords, messages, documents, and personal information. Keep storage local, obvious, and ignored by git. Do not add remote sync, sharing, or cloud storage without updating `PRODUCT.md`, `ROADMAP.md`, and this file.

### Error Handling

The first CLI should fail fast for missing required commands or invalid configuration. During a run, capture failures, analyzer failures, and current-summary failures should be recorded and the loop should continue for count-based or unbounded runs, because one failed cycle should not destroy the rest of the session record.

### Configuration

The precedence is CLI flags first, existing shell environment second, `.env` third, then built-in defaults. `.env` is for Monitor settings only and should not include OpenAI API keys in v1. `MONITOR_ENV_FILE` is available as a test hook for loading a temporary env file.

## How To Extend The System Safely

To understand or revise the first CLI, start with `src/monitor.sh`, then check `tests/monitor_cli_test.sh` and `plans/00-first-monitor-cli.md`.

To add a new analyzer, preserve the command boundary and add tests that run without external services.

To add a UI, update `DESIGN.md`, add visual validation requirements to the relevant ExecPlan, and keep the CLI text-file workflow intact unless the product direction changes.

To change artifact storage or retention, update `PRODUCT.md`, `ROADMAP.md`, `ARCHITECTURE.md`, `README.md`, and `.gitignore` in the same change.

## Open Questions

- Should the analyzer prompt produce strict JSON, Markdown, or both?
- Should a later local analyzer use OCR only, a local multimodal model, or a hybrid pipeline?
