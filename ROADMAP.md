# Product Roadmap: Monitor

This file describes where Monitor is intended to go. Keep it focused on durable product direction rather than day-to-day implementation status.

## 1. Product Vision

Monitor is intended to become a lightweight personal activity-reconstruction tool for a developer working inside Windows 11 and WSL. In its mature prototype form, it should answer "what was I doing during this period?" by combining periodic desktop screenshots, per-screenshot summaries, and an aggregate timeline.

The product should stay local-first in its storage and small in its operating model. The first version uses Codex CLI for image analysis to avoid direct OpenAI Platform API setup. Later versions may add local analysis backends, richer review tools, or a browser UI if the text-file workflow proves useful.

## 2. Intended Users and End State

The primary intended user is a single technical user who wants an automatic work journal without manually writing one. Success means they can run Monitor for a session, stop it, and inspect a plain-text timeline that accurately summarizes their visible desktop activity.

Future contributors should be able to extend capture, analysis, and reporting without breaking privacy assumptions or mixing sensitive artifacts into version control.

## 3. Strategic Principles

Prefer a simple foreground CLI before background automation.

Prefer plain text files and predictable folders before databases.

Prefer explicit local artifact storage under `.monitor/` and keep those artifacts out of git.

Avoid direct OpenAI API billing in the first version. Use Codex CLI as the default analyzer while documenting that Codex still consumes plan usage or credits.

Treat screenshots as sensitive data. Do not add sync, sharing, or remote storage without an explicit product decision.

## 4. Current Phase

Monitor is in first prototype validation. The repository has a runnable foreground CLI and fake-command tests. The next phase is proving live Codex analysis during real work sessions and deciding whether privacy, cost, or usage limits require a local analyzer.

## 5. Near-Term Priorities

The first priority is hardening the bounded CLI that captures screenshots, runs Codex CLI analysis, writes per-shot summaries, updates an aggregate activity summary, and prints useful terminal status.

The second priority is improving local validation and live smoke evidence. The implementation already uses fake screenshot and fake analyzer commands in tests so most behavior can be verified without a live desktop capture or Codex session.

The third priority is safe artifact handling. `.monitor/` must remain ignored by git, and the CLI should make output paths obvious so users know where sensitive screenshots and summaries are stored.

## 6. Later Opportunities

Add a fully local analyzer option using OCR or a local vision model.

Add retention modes such as text-only, delete-after-analysis, or explicit run cleanup.

Add a simple terminal report command for summarizing a completed run.

Add a browser or Electron UI only after the CLI data model and workflow are useful.

Add scheduling, pause/resume, and background process management after the foreground loop is reliable.

## 7. Explicit Non-Priorities

No direct OpenAI Platform API integration in the first implementation.

No web frontend, Electron app, or hosted service in the first implementation.

No multi-user, team monitoring, remote sync, or cloud storage.

No stealth capture or hidden background monitoring.

No packaging or release process until the prototype workflow is proven locally.

## 8. Relationship To Other Control Documents

`PRODUCT.md` describes what Monitor currently does. This roadmap can describe planned behavior that does not exist yet.

`ARCHITECTURE.md` explains the intended code layout and boundaries for the first implementation.

`DESIGN.md` defines the terminal UX expectations now and future UI expectations if a rendered interface is added.

`plans/00-first-monitor-cli.md` contains the executable implementation plan for the first runnable slice.

## 9. Open Questions

- Which local analyzer should be evaluated first if Codex usage limits or privacy concerns make Codex CLI unsuitable?
- Should future summaries include time-bucket labels such as "coding", "research", "communication", and "idle"?
- Should Monitor expose an explicit consent banner or warning before every run because screenshots can capture private data?
