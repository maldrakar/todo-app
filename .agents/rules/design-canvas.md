---
trigger: model_decision
description: Read when designing M4 product screens, checking UI behavior against the approved design canvas, or identifying unconfirmed product decisions for the owner.
---

# Design Canvas Summary & Unconfirmed Product Calls

- **Canvas URL:** `https://claude.ai/artifact/WWLXn8c4CcV8VKHXwpMqtU` (pages: `main` "Foundations · Lists · Search", `list` "List screen", `task` "Task screen").
- **Approved product epics already shipped from the canvas:**
  - Lists screen (`docs/specs/lists-screen.md`, `docs/plans/lists-screen.md`, epic #138)
  - List screen (`docs/specs/list-screen.md`, `docs/plans/list-screen.md`, epic #166)
- **Six approved directions ("Paper and ink"):**
  1. Warm paper ground, graphite ink, single accent (Ink `#3653C9` default; Pine, Persimmon, Plum candidates), graphite dark theme.
  2. Per-list colour and icon tile (`TaskView.color` and `TaskView.icon` in core, #143).
  3. Horizontally scrolling tag filter bar under a list's title (other rule settings live in list settings, not yet built).
  4. Completing a task fills the round check on a spring, strikes through, and moves into "Done today · N" strip.
  5. Inline task creation ("+" at bottom-right adds to top block; "+ Add task" at end of each group/column) and inline card expansion in place.
  6. Full-screen task screen (drawn on canvas `task` page as a modal/panel grown from the card — note: differs from M3's pushed stack route, requiring an owner spec/ADR gate when taken).
- **Rule (`AGENTS.md` / `docs/process.md` §2):** Any product behavior neither the approved canvas boards nor an approved spec settles is an **owner's gate** — ask the owner rather than guessing.
