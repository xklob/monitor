# Design System: Monitor

Monitor currently has no browser or graphical interface. Its user experience is a terminal command that prints status while it records screenshots and summaries. This document defines that terminal UX now and the standards for any future rendered interface.

## 1. Visual Theme & Atmosphere

Monitor should feel quiet, utilitarian, and transparent. The user should immediately understand whether monitoring is running, how often screenshots are being captured, where artifacts are being saved, and what the current summary says.

The interface should never feel stealthy, decorative, or ambiguous about sensitive screenshot capture. If a future UI is added, it should be work-focused and dense enough for reviewing timelines without becoming visually noisy.

## 2. Terminal Output Rules

The CLI should print concise plain text after each screenshot cycle. The status output should include:

- screenshot count
- capture interval
- analyzer name, initially `codex`
- output directory
- latest screenshot path
- latest summary path
- current aggregate activity summary
- any analyzer or capture error for the latest cycle

Terminal output should avoid animations, spinners, and progress bars in v1. Long-running status should remain readable in scrollback.

## 3. Text File Output Rules

Run artifacts should be easy to inspect with ordinary terminal tools.

Per-screenshot summaries should be timestamped and concise. The aggregate `activity-summary.md` should read like a brief timeline, not a raw log dump.

`index.tsv` should be machine-readable enough for later scripts while still understandable in a text editor.

## 4. Interaction Principles

The default run is foreground and can be stopped with Ctrl-C.

The first test command should be safe and bounded: `bash src/monitor.sh --once`.

The CLI should make sensitive output paths obvious. It should not hide where screenshots are stored.

Error states should be explicit. If Codex analysis fails, the terminal should say that the screenshot was saved and an error summary was recorded.

## 5. Future UI Guidance

If Monitor later adds a browser or Electron UI, prefer a restrained dashboard-like interface:

- neutral page background
- high-contrast readable text
- clear timestamp hierarchy
- compact timeline rows
- visible controls for retention, deletion, and analyzer choice
- no ornamental gradients, bokeh, or marketing-style hero sections

Cards should be used only for repeated run or timeline items, not as nested page sections. Responsive layouts must keep timestamps, summaries, and controls readable on desktop and mobile.

## 6. Professional UI/UX Review Pass

Any future ExecPlan that creates, changes, or can indirectly affect a browser UI, Electron UI, rendered documentation surface, empty/loading/error state, layout, copy, navigation, or frontend data presentation must include a final UI/UX review pass before the work is called complete.

The review must inspect screenshots or recordings captured after implementation and compare them to before evidence when an existing surface changed. Cover desktop and mobile viewports, plus tablet or narrow-desktop widths when layout behavior changes at intermediate sizes.

Look for unclear primary actions, cramped spacing, text overflow, clipped controls, inaccessible contrast, missing focus states, undersized touch targets, confusing empty/loading/error states, inconsistent styling, layout breakage, and unnecessary workflow friction. Make in-scope corrections immediately or document deferred issues in the ExecPlan.

For Monitor's current CLI-only bootstrap, browser visual evidence is not applicable. Validation is structural and terminal-focused.

## 7. Prompting Notes

Useful phrases for future UI work:

- "quiet local activity timeline"
- "plain, privacy-aware monitoring controls"
- "dense but readable terminal-derived run summaries"

Avoid:

- stealth-monitoring language
- decorative dashboard visuals that distract from sensitive data review
- implying screenshots are redacted or private from OpenAI services unless a real redaction or local-only analyzer exists
