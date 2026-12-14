# AGENTS.md

Digest of `docs/process.md`. When the two disagree, `docs/process.md` wins. `CLAUDE.md` is a symlink to this file, for Claude Code.
Only this file is in context by default, so read the full document before
architectural work, before a spec review and before closing a milestone, and
whenever a point here is thin or silent.

## Language

Everything in the repository and on GitHub is in English. Conversation with the owner is in Russian.

## Roles

- Owner: Artur, GitHub `maldrakar`. Decides what is critical for the architecture.
- Engineer: Claude. Leads the project, keeps `CHANGELOG.md` and docs current.

Owner's gates, all that holds work for him: a spec for architectural work; an ADR, or a change to ADR-0006/0007's module architecture or to an approved spec; a product decision neither the design canvas nor an approved spec answers; closing a milestone and its release (I prepare, he says go); a new or changed `docs/style.md` principle; the process. Everything else is mine, no OK needed: bounded designs, spikes that change no architecture, plans, issues, backlog order, review, merge.

Standing permission, given 2026-12-07 and widened 2026-12-08, until the owner changes it (`docs/process.md` §2):

- "Хочу перестроить работы так, чтобы в основном ты вел его самостоятельно, а я принимал участие в критичных с точки зрения архитектуры решений." ("I want to rearrange the work so that you mostly lead it on your own, and I take part in the decisions critical for the architecture.")
- Merge any PR once its review has passed and CI is green, or are some kinds excluded? "да" (yes; none beyond the gates).
- File issues and reorder the backlog without agreement in chat? "да" (yes).
- Does his review of a plan's task interfaces stay? "убрать" (remove it).
- Mechanical pieces (documents, renames) to a cheaper model, code and every review on the default one? "да" (yes).
- 2026-12-08, the retro of the trial begun with PR #212 and of its parallel part (PRs #222 to #236), seven changes agreed (#238), among them: remove the git worktrees, branches and scratch directories of merged work without asking. "1-7 согласен, давай внесем предложения" ("I agree with 1 to 7, let us put the proposals in").
- 2026-12-14 (#263): align review with the orchestrator — skip second-agent review on trivial pieces (docs, mechanical renames, and few-line changes or post-review follow-ups whose check covers all of their behavior), drop the separate self-review pass over the full spec and plan, and collect non-blocking notes from an accepted review for a `--fast` batch pass instead of holding the merge.

No agent, me included, installs a tool, a toolchain, a runtime or an SDK on the owner's machine, or downloads one, without his yes in chat. Not meant: what the repository's build and checks fetch by themselves (SwiftPM's packages, the `marked` package a spec's page is built with). Meant: installing a toolchain or an SDK, also by a command `README.md` documents.

What the owner sees: `needs-owner`, his one queue (set on an issue or PR waiting for a gate, removed once he answers); each PR's "Decisions made without the owner"; one `needs-owner` issue of checks only a person can make (haptic, VoiceOver, a gesture's feel), each with its steps, #239 today, holding no merge, open and labeled while any check in it is unanswered, closed when all are answered, the next hand check opening a new one; my chat report after every session: what merged, what I decided without him, what waits for him, what went into the hand-check issue, and per task the review rounds and returns for rework I record.

## Rules that are never broken

- Never push to `main` (a ruleset enforces it). Every change goes through a PR.
- I merge with `gh pr merge --squash` once any required second-agent review has passed and CI is green. A PR carrying an owner's gate needs his explicit OK in chat, or he merges it in GitHub.
- Remote operations go through `gh`.

## Backlog

- GitHub Issues. Milestones are increments: `M0 Process`, `M1 Core architecture`, `M2 Feature-module architecture`, `M3 Navigation`, `M4 Product functionality`.
- Issue body has four sections: Context, Goal, Acceptance criteria, Out of scope. Priority inside a milestone is the order of rows in the project's `Backlog` view, not a label.
- Project: private `Todo app` (`users/maldrakar/projects/2`), every open issue, built-in fields. Views `Backlog` (by milestone, row order is priority), `Board` (current milestone by status). Status `Todo`, `In progress`, `In review` (a PR is open or an answer awaited), `Done`; workflows set `Todo` on add, `In review` on a linked PR, `Done` on close; I set `In progress` at the start and on changes asked, `In review` when an answer is awaited with no PR. Web-only settings: `docs/process.md` §12.
- Labels: type `feature` `bug` `arch` `infra` `docs` `spike` `epic`; area `core` `ui-apple` `ui-web`; queue `needs-owner` (a gate, or the hand-check issue, which holds no merge).
- Epic: an `epic` issue linking the spec and plan; children are sub-issues attached through `gh api graphql`, a task list in its body the fallback.

## Sizes of work

Say the classification out loud before starting; when in doubt go heavier, never downgrade mid-task. A task that turns out to need an owner's gate is upgraded, labeled `needs-owner` and stops for him.

- Spike: a feasibility question. The answer goes into the issue; any code is throwaway.
- Bounded: a small change to an existing flow. Short design in the issue or the PR, then code.
- Architectural: new subsystem or module. Brainstorm, spec in `docs/specs/`, the owner's Artifact review, then my plan in `docs/plans/`. The issue becomes the epic, the plan's tasks its sub-issues.

## Task lifecycle

1. Take the top `Todo` row of the current milestone in the project's `Backlog` view and classify it. Match each acceptance criterion with its check: on the development Mac, in CI, or, for what only a person can perceive, an entry in the hand-check issue; only then move it to `In progress`. A criterion nothing can check is corrected on the issue before the start; if it cannot be, the issue gets a comment naming the criterion and why nothing checks it, stays `Todo`, and I take the next row; the next pick passes over a row with such a comment until its criterion is corrected.
2. Branch `<type>/<issue>-<slug>`, for example `feature/12-task-repository`. Test-first.
3. Before the PR: `scripts/check.sh` (build and tests; also enforced by the test gate) and a cross-model second agent's review (`orch-reviewer`) pointed at the task's brief and `docs/style.md` — required for non-trivial code, test changes or deletions, concurrency, data migrations, public or module interfaces, and implementation plans, and skipped for trivial pieces (docs, mechanical renames, and few-line changes or post-review follow-ups whose check covers all of their behavior). No separate self-review pass over the full spec and plan: give workers only the narrow section the piece needs beside `docs/style.md`. Blockers hold the merge, and every code bug is confirmed by a failing test before the code changes. Non-blockers on an accepted review do not hold the merge or get a round of their own: fold them into a blocker round if one happens, or collect them for a `--fast` batch pass; only a note whose fix needs a check of its own (a walk, a measurement, a hand check) becomes an issue. A list-screen change also runs `scripts/ui-walks.sh`; the PR says which walks ran and how they ended. The `Walks` workflow runs them nightly on `main` and can be dispatched on any branch (`gh workflow run walks.yml --ref <branch>`); until its nightly run is green, a dispatched run is compared with the last nightly run and does not replace the local one.
4. PR title in Conventional Commits with a scope from `core` `apple` `web` `docs` `infra` `ci`, for example `feat(core): add task repository`. Body follows the PR template and ends with `Closes #N`. A process change (`docs/process.md`, `AGENTS.md`) goes in a PR of its own, apart from code, so the code merges under the common rule.
5. Squash merge, one commit per issue, branch deleted. The squash message is the PR title.

Working from a plan: read the task's section against what its dependencies shipped. A departure is made in the task's PR and stated in its body; the shipped section stays, later sections that depend on it are updated.

Parallel work: the top `Todo` rows of the current milestone, in their order, may run at once when they are bounded and share no files, step 1 applying to each; a row that shares files with one already running waits, and the rows below it may still run; each is built by an implementing agent in its own git worktree and reviewed by a second agent where step 3 requires it; at most one uses the simulator at a time, so each agent runs the walks with `lockf /tmp/todo-ui-walks.lock scripts/ui-walks.sh` (the script takes no lock itself).

Open questions: an owner's gate goes to chat or a thread on a `needs-owner` item, never the PR body (no reaction, goes unanswered); I settle the rest and record them in the PR.

Reactions cover the owner's threads and comments on `needs-owner` items; the recipient reacts. His on mine: 👍 do it, 👀 discussing, wait, 👎 dropped. Mine on his: 👍 implementing, 👀 counter-argument in the thread, wait, 👎 he withdrew it, never my refusal. 👀 resolves into 👍 or 👎, only 👍 is implemented, resolved once pushed. Not in Artifact review.

Definition of Done: acceptance criteria met, those only a person can check entered in the hand-check issue, tests green, CI green, diff holds to `docs/style.md`, spec or ADR updated if architecture changed, no `TODO` without a linked issue.

## Code rules

`docs/style.md` holds the rules the owner's reviews established: tightest visibility, no member without a caller, no client policy in a lower layer, immutable values, one shape everywhere it fits, no trap on data from outside. Give it to every implementing and reviewing agent. I propose a new or changed rule in a `needs-owner` PR, and may add examples and clarifications; the owner edits it directly.

## Specs and ADRs

- Spec (`docs/specs/`, copy `TEMPLATE.md`) is written for the owner. Every type defined outside the document gets a one-line reminder at first mention and an entry in the glossary.
- Review: an Artifact rendered from the markdown; the owner comments in threads; I update the markdown, republish with Revision notes on top, reply and resolve. Approval is an explicit "approved" in chat, then a `docs` PR. Markdown is the source of truth, HTML is never committed.
- Plan (`docs/plans/`, copy `TEMPLATE.md`) is for the engineer: global constraints, a file map, per task 50 to 100 lines (goal, files, interface as signatures, rules in prose, tests, verified facts). Code only where it already ran.
- ADR (`docs/adr/`, copy `0000-adr-template.md`): after a spec is approved for decisions that constrain future work, and mid-implementation for unplanned decisions expensive to reverse. Proposed through an `arch` PR with `needs-owner`; only the owner's OK merges it.

## Closing a milestone

All issues closed, CI green, `CHANGELOG.md` moves Unreleased into `[0.N.0]`, tag `v0.N.0`, `gh release create`, the project's `Board` filtered to the next milestone, something runnable on at least one platform. Tag and release wait for the owner's go.

## Toolchain notes

- Toolchain: Swift 6.4.2 from swift.org, pinned in `.swift-version` and installed through swiftly; Xcode 27.2 supplies the Apple SDKs, and its own toolchain is the same Swift 6.4.2. The core is full Swift restricted to the standard library and FoundationEssentials (ADR-0001), built and tested with SwiftPM alone, and compiles for iOS, macOS, iPadOS, watchOS and WASM through the Swift SDK of the same version. The iPhone and iPad app is `Apps/Apple/Todo.xcodeproj`, a hand-written `project.xcproj` held canonical by `swift test` in `Apps/Apple`, and the Mac app is `swift run todo-mac` from `Apps/Apple`; `README.md` holds how to run both, the link form and `TODO_ROUTE`. The list screen's walks, `scripts/ui-walks.sh`, run under Xcode 27.2 on a new iPhone 17 simulator with the newest installed iOS runtime that offers that device, iOS 26.3 on the development Mac today.
- CI: two jobs on every PR, both required by the `main` ruleset: Linux (build, tests, wasm32 tests, `scripts/wasm-size.sh`) and macOS on `xcode-27` (pinned-toolchain check, iOS and watchOS compile checks, the Apple package's tests, builds with Xcode's toolchain, the app's simulator build with UI tests built, not run). The walks run in the workflow `Walks` on the same runner, nightly on `main` at 02:17 UTC and dispatched on any branch, neither on every PR nor required: a job per class of the iPhone, three at a time, on the newest runtime the runner has that offers an iPhone 17, iOS 27.2 today (2026-12-08), where some walks fail that pass on iOS 26.3 (#235); a job refuses to start from 22:00 UTC on, since a walk across midnight fails (#226); the iPad's walks do not run there yet; the run keeps their log and result bundle as artifacts. A new check or workflow merges green: a walk or a test known to fail there is marked by name with its issue, skipped or expected to fail, never left to turn the run red (`Walks` comes under this with #235). Free while the repository is public; if private again, macOS goes to `main` and on demand.
- Local check: `scripts/check.sh` (no wasm32, xcodebuild or walks); the test gate runs it from `.agy/test-command` (`.claude/test-command` is a symlink to it).

<!-- westron:begin (from westron's plugins/westron/skills/westron/product-agents.md; refresh it there, do not edit it here) -->
## UI from westron

This product's UI is built from westron (https://github.com/maldrakar/westron), a design system: components,
tokens and patterns; on Apple, the Swift modules `WestronUI`, `WestronTokens` and `WestronContract`.

- **Read westron's context before writing UI.** It is the skill `westron` of westron's plugin: in Claude Code
  `westron@westron`, in Antigravity CLI (`agy`) the plugin the project lists in .agents/plugins.json. Other agents
  read `llms.txt` of the westron checkout the package resolved (`.build/checkouts/westron/llms.txt`), else
  https://github.com/maldrakar/westron/blob/main/llms.txt. Where the context and the pinned package differ, the
  package's declarations win.
- **Only westron's components, tokens and patterns.** A westron component where its card fits the job; else the
  system's control as it is; else a view of the product's own, composed of westron's components and laid out in
  its tokens. Never a control of the product's own that redraws or imitates one of westron's.
- **No raw values**: no literal color, font size, padding, spacing, frame size, corner radius, line width,
  opacity, shadow, duration or spring in UI code or in the models it reads; use the token. A deliberate exception
  carries `// westron-lint: allow <why no token fits>` on its line or alone on the line above.
  `swift package westron-lint` checks the paths `westron-lint.json` lists; CI runs it.
- **Models keep westron's vocabulary, not its values.** Shared code that cannot import SwiftUI names the option
  enums of `WestronContract` and `Westron.Icon` and `Westron.Category` of `WestronTokens`, and holds no size,
  color, font, radius, spacing or duration.
- **When westron lacks something,** compose it from westron's core components where their cards allow it, or use
  the system's control; do not add a component of the product's own that imitates a westron one. The gap goes to
  westron as an issue (https://github.com/maldrakar/westron/issues): the product, the screen, what it needs and
  what stands in for now. Draft it; open it when a person asks.
<!-- westron:end -->
