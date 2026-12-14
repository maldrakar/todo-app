# Project Process

Status: v2, 2026-12-07, revised 2026-12-08, 2026-12-10 and 2026-12-14 (v1 approved 2026-09-07). Owner: Artur. Author: Claude.
This document is the living description of how the project is run. It is
the deliverable of milestone `M0 Process` and is revised whenever the
process changes.

## 1. Purpose and scope

This document answers three questions: how work is tracked, how a task
travels from an idea to `main`, and what closes an increment of the
product. Product and architecture decisions are out of scope here; they
live in specs and ADRs (see sections 7 and 8).

## 2. Roles

- **Owner (Artur):** sets product direction and takes the decisions
  that are critical for the architecture: the owner's gates below.
- **Engineer (Claude):** leads the project: designs, plans, files and
  orders the backlog, implements, has non-trivial diffs reviewed by a second
  agent, merges, and keeps the changelog and documentation current.

**The owner's gates.** These hold work until the owner answers, and
nothing else does:

- A spec for architectural work: its review in an Artifact and the
  explicit "approved" in chat (section 7).
- An ADR: only the owner's OK merges an `arch` pull request, which moves
  the ADR to Accepted (section 8). The same holds for any change to the
  module architecture of ADR-0006 and ADR-0007 or to an approved spec.
- A product decision that neither the design canvas nor an approved
  spec answers.
- Closing a milestone and its release: the engineer prepares everything,
  and the owner says go (section 9).
- The principles of `docs/style.md`: a new rule or a changed one. An
  example or a clarification under an existing rule is the engineer's
  (section 6).
- The process itself: this document and the process digest in
  `AGENTS.md`.

**Everything else is the engineer's,** with no OK needed: the design of
a bounded task, written into the issue or the pull request; a spike
whose answer changes no architecture; implementation plans; filing
issues and ordering the backlog; review, by a second agent where section 6
requires it; and the merge, once any required review has passed and CI is
green (section 6). A pull request that carries an owner's gate is never
merged without the owner's explicit OK in chat, unless the owner merges
it in GitHub. A bug discovered mid-task is filed at once with the `bug`
label.

**Standing permission.** On 2026-12-07 the owner asked that the
engineer mostly lead the project on its own and that he take part in
the decisions critical for the architecture. In the same conversation
he allowed the engineer to merge any pull request whose review has
passed and whose CI is green, no kind excluded beyond the gates above;
to file issues and reorder the backlog without agreement in chat; and
to delegate mechanical pieces, such as documents and renames, to a
cheaper model, while code and every review stay on the default one. He
removed his review of a plan's task table and interfaces. The trial of
this way of working began with PR #212, merged on 2026-12-07, and its
parallel part was twelve bounded issues, PRs #222 to #236, on
2026-12-07 and 2026-12-08 (section 6). The retro held with the owner
on 2026-12-08 brought the changes now in sections 2, 6 and 10 (#238).
On that day the owner also allowed the engineer to remove the git
worktrees, the branches and the scratch directories of merged work
without asking. On 2026-12-14, after moving to the orchestrator (#252), the owner aligned code review with the orchestrator's rules (#263): skip the second agent's review on trivial pieces and small post-review follow-ups whose check covers all of their behavior, drop the separate formal self-review pass over the full spec and plan, and let non-blocking notes on an accepted review batch into a fast follow-up pass on the cheaper model instead of holding the merge. `AGENTS.md` quotes his words. The permission holds
until the owner changes it.

**The owner's machine.** No agent, the engineer included, installs a
tool, a toolchain, a runtime or an SDK on the owner's machine, or
downloads one, without his yes in chat. What the repository's build
and checks fetch by themselves is not meant, such as SwiftPM's packages
or the `marked` package a spec's page is built with; installing a
toolchain or an SDK is meant, also by a command `README.md` documents.

**What the owner sees.** Four things show the owner what was decided
without him and what waits for him:

- The `needs-owner` label is the owner's one queue. The engineer sets it
  on an issue or a pull request that waits for an owner's gate and
  removes it when the owner has answered. The issue of hand checks below
  carries it too: that issue stays open and labeled while any check in
  it is unanswered, closes when all are answered, and the next hand
  check opens a new one.
- Every pull request has a section "Decisions made without the owner":
  each judgment call with its reason and the alternative, or "None".
- Checks only a person can make, such as a haptic, VoiceOver or the feel
  of a gesture, are collected in one issue labeled `needs-owner`, #239
  today, each with the steps that make it. That issue waits for the
  owner but is no gate: it holds no merge.
- After every working session the engineer reports in chat what merged,
  what was decided without the owner, what waits for him, and what was
  added to the issue of hand checks. The engineer records for each task
  the number of review rounds and of returns for rework, and the report
  gives them.

`AGENTS.md` is a digest of this document (`CLAUDE.md` is a symlink to it,
for Claude Code), and it is the only one of the two that the engineer has
in context by default. The digest therefore carries the rules that apply constantly, and this document is opened
deliberately: before architectural work (section 5), before a spec
review (section 7), before closing an increment (section 9), and
whenever the digest is silent or ambiguous on the point at hand. A rule
never lives in the digest alone; it is written here first and summarized
there.

## 3. Repository

- Public repository `maldrakar/todo-app` since 2026-10-24, default
  branch `main`.
- `main` is never pushed to directly; the bootstrap commit that created
  the initial structure was the only exception. Since 2026-12-07 a
  repository ruleset named `main` enforces it: changes reach `main` only
  through a pull request, both CI jobs ("Build, test, wasm32 and the
  size budget" and "iOS and watchOS, the app and Xcode's toolchain") are
  required, and force pushes and deletion are blocked.
- All artifacts in the repository and on GitHub (code, comments, commits,
  issues, docs) are written in English. Conversation happens in Russian.
- Remote operations go through the GitHub CLI (`gh`).

Layout at bootstrap:

```
README.md                 what the project is and how to build it
CHANGELOG.md              Keep a Changelog format, with an Unreleased section
CLAUDE.md                 short digest of this process for the engineer
docs/brief.md             the original project brief
docs/process.md           this document
docs/style.md             the code rules the owner's reviews established
docs/adr/NNNN-title.md    architecture decision records
docs/specs/<topic>.md     design specs, one per architectural piece of work
docs/plans/<topic>.md     implementation plans derived from approved specs
.github/ISSUE_TEMPLATE/   issue templates
.github/PULL_REQUEST_TEMPLATE.md
.github/workflows/        CI, added together with the first core package
```

## 4. Backlog

The backlog lives in GitHub Issues. Milestones represent product
increments. A GitHub Project holds the backlog's order and each issue's
status. Specs and ADRs live in the repository.

**Issues.** One task is one issue. The issue template has four fields:
Context, Goal, Acceptance criteria, Out of scope. Priority inside a
milestone is expressed by order, not by a label: the order of the rows
in the project's `Backlog` view.

**Labels.** Deliberately minimal; new ones are added when a real need
appears.

| Kind | Labels |
| ---- | ------ |
| Type | `feature`, `bug`, `arch`, `infra`, `docs`, `spike`, `epic` |
| Area | `core`, `ui-apple`, `ui-web` |
| Queue | `needs-owner`: the item waits for the owner, for an owner's gate or for the checks only a person can make, which hold no merge (section 2) |

**Epics.** A large theme is an issue labeled `epic`. It links to the
spec and the plan, and its child tasks are attached as GitHub sub-issues,
so GitHub shows progress on the parent. `gh` has no flag for sub-issues,
so the link is made through `gh api graphql`; a task list in the epic
body is the fallback if that fails. The epic closes when all children
are closed.

**Milestone versus epic.** They are two different axes. A milestone is a
built-in GitHub entity and answers "in which increment": an issue has at
most one, it carries a progress counter and filters, but no body, no
nesting and no spec. An epic is an ordinary issue and answers "about
what": it groups tasks by theme and holds the links to the spec and
plan. An issue belongs to at most one milestone and at most one epic.
Example: milestone `M1 Core architecture` holds the epic "Storage" with
a spike, ADRs and implementation tasks as children, the epic "Search",
and a standalone `infra` issue "CI workflow" that belongs to no epic.

**Milestones.** Each milestone is one increment and maps to one version
tag (section 9). The initial set follows the brief:

| Milestone | Content |
| --------- | ------- |
| `M0 Process` | This document, repository bootstrap, backlog setup |
| `M1 Core architecture` | Storage, search, sync model, Swift toolchain for all targets |
| `M2 Feature-module architecture` | How a feature module is structured, wired and tested |
| `M3 Navigation` | The navigation epic (#67): routes, windows, links, restoration and the first iPhone build, brought forward on 2026-10-14 so that product screens are built on settled mechanics |
| `M4+` | Product functionality, planned after M3 |

**Project.** The private GitHub Project `Todo app`
(`users/maldrakar/projects/2`), linked to this repository, holds what
an issue and a milestone cannot: the order of the backlog and the status
of each issue. Milestones stay the increments and version tags (section
9); the project does not replace them. Its items are issues only, a
pull request showing on its issue through `Closes #N`. Every open issue
is an item, those without a milestone included. Only GitHub's built-in
fields are used: Status, Milestone, Labels, Parent issue, Sub-issues
progress and Linked pull requests.

| Status | Meaning |
| ------ | ------- |
| `Todo` | Not started |
| `In progress` | The engineer is working on it |
| `In review` | A pull request is open or an answer is awaited; the owner's move is marked by the `needs-owner` label, not by the status |
| `Done` | Closed |

The project has two views. `Backlog` is a table of every open issue
grouped by milestone, and its row order is the priority: the engineer
reorders the rows when grooming, and the owner may reprioritize by
dragging them. `Board` lays the current milestone's issues out by
status.

The project's workflows add every new issue of the repository and every
sub-issue of an item, set `Todo` on an added or reopened item,
`In review` when a pull request is linked to the issue, and `Done` when
the issue closes; moving an item to `Done` closes its issue. The
engineer moves the rest by hand:

- `In progress` when work on the issue starts.
- `In review` when an answer is awaited and no pull request is linked,
  such as a spec handed to the owner for review.
- Out of `In review` when the owner answers and the issue stays open:
  back to `In progress` on a request for changes, and on an approval
  that leaves work to do, such as an approved spec whose issue becomes
  the epic.
- `In review` again when the requested changes are pushed.

The owner never has to move a status.

## 5. Sizes of work

Every task is classified before work starts, and the classification is
said out loud in chat so the owner can override it.

| Size | When | Produces |
| ---- | ---- | -------- |
| Spike | A feasibility question: "can we", "is it possible" | An answer written into the issue. Any code is throwaway. An answer that changes the architecture goes to the owner as a spec or an ADR. |
| Bounded | A small change to a flow that already exists in the repo | A short design written into the issue or the pull request, then code; no owner's OK |
| Architectural | A new subsystem, a feature module, a change to interfaces others depend on | A spec (section 7) and the owner's review of it, then the engineer's implementation plan; the issue becomes an epic and the plan's tasks become its sub-issues |

When in doubt, the heavier size is chosen. If hidden complexity shows up
mid-task, the task is upgraded, never downgraded. A task that turns out
mid-way to need an owner's gate is upgraded, labeled `needs-owner`, and
stops for the owner.

An architectural issue is not replaced by a new one. Once the plan is
written, the same issue gets the `epic` label, the plan's tasks are
created as its sub-issues, and the spec and plan PRs reference it.

## 6. Task lifecycle

```mermaid
flowchart LR
  I[Top Todo row<br/>in current milestone] --> C{Size?}
  C -->|spike| S[Investigate,<br/>answer in issue]
  C -->|bounded| D[Short design<br/>in issue or PR]
  C -->|architectural| B[Brainstorm, spec,<br/>owner's review]
  B --> L[Plan,<br/>child issues]
  D --> W[Branch, TDD, check,<br/>cross-model review]
  L --> W
  W --> P[PR with Closes #N,<br/>CI green]
  P --> G{Owner's gate?}
  G -->|no: the engineer merges| M[Squash into main,<br/>issue closes]
  G -->|yes: needs-owner| O[Owner decides]
  O -->|OK in chat, or merge button| M
```

1. **Pick.** The engineer takes the top `Todo` row of the current
   milestone in the project's `Backlog` view and classifies it
   (section 5). Each of its acceptance criteria is then matched with the
   check that will show it: one made on the development Mac, one made
   in CI, or, for what only a person can perceive, an entry in the issue
   of hand checks (section 2). Only then does the issue move to
   `In progress` (section 4). A criterion nothing can check, for example
   one that needs an OS version neither that Mac nor the runner has, is
   corrected on the issue before the start. When it cannot be
   corrected, the issue gets a comment naming the criterion and why
   nothing checks it, stays `Todo`, and the engineer takes the next row.
   The next pick passes over a row that carries such a comment until
   its criterion is corrected. In the trial #199 was closed without its
   macOS 26 walk, and #220's criterion was corrected mid-task.
2. **Branch.** `<type>/<issue-number>-<slug>`, for example
   `feature/12-task-repository`. Development is test-first.
3. **Verify.** Before opening a PR: build and tests in one command,
   `scripts/check.sh` (section 10), which the orchestrator's test gate
   also runs before an implementer finishes, and a cross-model review
   pass by a second agent (`orch-reviewer`) in a fresh context, pointed
   at the task's brief (with the relevant spec or plan section) and
   `docs/style.md` and asked to justify every finding with a file, a
   line and a failure scenario. There is no separate self-review pass
   over the full spec and plan: the coordinator inspects the diff on
   acceptance and gives the implementer and reviewer only the narrow
   section the piece needs beside `docs/style.md`. Skip the second
   agent's review for trivial pieces — documentation, mechanical
   renames, and changes or post-review follow-ups of a few lines whose
   done check covers all of their behavior — while requiring it for
   non-trivial code, changes or deletions of tests, concurrency, data
   migrations, public or module interfaces, and implementation plans
   (section 7). Blockers hold the merge, and every code bug is confirmed
   by a failing test before the code changes. Non-blocking notes on an
   accepted review (such as wording, a comment, a line of the changelog
   or a local rename) do not hold the merge and do not trigger a round
   of their own: fold them into a blocker round that is happening
   anyway, or collect them for a batch pass on the fast/cheaper model
   (`--fast`); only a note whose fix needs a check of its own, such as
   a walk, a measurement or a hand check, becomes an issue. A change to
   the list screen also
   runs its walks, `scripts/ui-walks.sh` (`README.md`, "Walking the
   list screen"), and the PR says which ran and how they ended. The
   `Walks` workflow runs them every night on `main` and can be
   dispatched on any branch (section 10); until its nightly run is
   green, a dispatched run is compared with the last nightly run and
   does not replace the local one.
4. **Pull request.** Follows the PR template: what changed, how it was
   verified, the decisions made without the owner, `Closes #N`. The
   title uses Conventional Commits with a scope, for example
   `feat(core): add task repository`. Scopes: `core`, `apple`, `web`,
   `docs`, `infra`, `ci`. Linking the PR moves its issue to `In review`.
   A PR that carries an owner's gate is labeled `needs-owner`. A change
   to the process, `docs/process.md` or `AGENTS.md`, travels in a pull
   request of its own, apart from code, so that the code merges under
   the common rule and only the process lines wait for the owner: PR
   #236, which changed `docs/process.md` and `CLAUDE.md` beside its
   workflow, waited about five hours for its few process lines.
5. **Merge.** The engineer merges with `gh pr merge --squash` once any
   required second-agent review has passed and CI is green. A PR labeled `needs-owner` waits for the owner's explicit OK in
   chat, or the owner merges it in GitHub; when the owner asks for
   changes, the issue goes back to `In progress`, and to `In review`
   again once they are pushed. Squash merge, one commit per issue, the
   branch is deleted and the issue closes automatically. The squash
   commit message is the PR title, so `main` history reads as a list of
   Conventional Commits.

**Working from a plan.** A task that comes from a plan (section 7)
starts by reading its section against the code its dependencies
actually shipped, because the plan was written before any of it
compiled. A departure from the section is made in the task's own PR and
stated in the PR body with its reason. The section itself is not
rewritten to match: after the merge the code, the tests, the ADRs and
the changelog are the record. What is updated, in the same PR, is the
section of every later task that depends on the changed interface.

**Parallel work.** The top `Todo` rows of the current milestone, taken
in their order, may run at the same time when they are bounded tasks
that share no files, and step 1 applies to each. A row that shares
files with one already running waits, and the rows below it may still
run. Each is built by an implementing agent in its own git worktree
and reviewed by a second agent where step 3 requires it. At most one of them uses the
simulator at a time, so each agent runs the walks with the command
`lockf /tmp/todo-ui-walks.lock scripts/ui-walks.sh`, which waits while
another agent's walks hold the lock; `scripts/ui-walks.sh` takes no
lock itself.

**Open questions.** A question that is an owner's gate is asked in chat,
or goes into a thread on an item labeled `needs-owner`, where the
reactions below track it. Any other question the engineer settles, and
records the decision in the PR's section "Decisions made without the
owner". The PR body is not the place for a question: text there carries
no reaction, so a question written into it has no way to show that it
is still open, and the ones written there so far went unanswered.

**Code rules.** `docs/style.md` holds the rules the owner's reviews have
established: tightest visibility, no member without a caller, no policy
of the client in a lower layer, immutable values, one shape everywhere
it fits, no trap on data from outside. It is written for the engineer
and for every agent that implements or reviews a diff, and both get it
before they start. The owner edits it directly. A new rule, or a change
to one, is the owner's (section 2): the engineer proposes it in a pull
request labeled `needs-owner`, for example when reviews find the same
fault twice. An example or a clarification under an existing rule is
the engineer's.

**Reactions on review comments.** They cover the threads the owner
opens, on any pull request or issue, and the comments on items labeled
`needs-owner`. On other pull requests the engineer does not park
questions for the owner: it decides, and records the decision in the
PR's section "Decisions made without the owner". The reaction on a
comment is left by its recipient, not by its author, and a comment
without one has not been triaged yet.

| Reaction | From the owner, on the engineer's comment | From the engineer, on the owner's comment |
| -------- | ----------------------------------------- | ----------------------------------------- |
| 👍 | Accepted, implement it | Understood, implementing it as written |
| 👀 | Still under discussion, do not implement | There is a counter-argument or a question, and it goes into the thread before any code is written |
| 👎 | Rejected, do not raise it again | The owner withdrew the comment after that discussion |

The engineer's 👎 is set only with the owner's agreement; disagreement is
expressed as 👀 with the argument in the thread, and the owner decides.
Once a review has been read, no comment is left without a reaction, and
👀 is a temporary state that resolves into 👍 or 👎. Only 👍 threads are
implemented, and a thread is resolved after the change is pushed. This
covers comments on pull requests and issues; spec review in an Artifact
has no reactions and follows section 7.

**Definition of Done** for a task: acceptance criteria met, those only
a person can check entered in the issue of hand checks, tests written
and green, CI green, the diff holds to `docs/style.md`, spec or ADR
updated if behavior or architecture changed, no `TODO` in code without a
linked issue.

## 7. Specs and how they are reviewed

A spec has two readers with different needs. The owner needs to make a
decision: what is being built, why this way, where the boundaries are,
what the risks are. The engineer needs to execute: every type, every
interface, every file. A single document written for both drifts to the
engineer's level of detail and becomes hard for the owner to read. So
the two are separated.

**Spec** (`docs/specs/<topic>.md`) is written for the owner.

- Sections: Problem, Goals and non-goals, Chosen approach, Rejected
  alternatives with reasons, Components and data flow (as diagrams),
  Open questions, Risks.
- Length is whatever the topic needs. The bar is readability, not page
  count.
- Types are described when the design genuinely depends on them, for
  example module contracts in the feature-module architecture. Every
  type defined outside the document gets a one-line reminder at its
  first mention, and the spec ends with a glossary of the external types
  it relies on, so the reader never has to recall them from memory.
- Diagrams are Mermaid blocks inside the markdown. GitHub renders them,
  and so does the review page below.

**Review flow.**

1. The engineer publishes the spec as a private Artifact page rendered
   from the markdown: text, tables and diagrams, with comment threads.
2. The owner reads it there and leaves comments in threads.
3. The engineer reads the threads, updates the markdown, republishes the
   page, replies in each thread and resolves it. Every republished page
   opens with a Revision notes block: what changed since the previous
   version and which thread prompted it. The text diff itself lives in
   git, since every revision of the spec is a commit in its PR.
4. Approval is an explicit "approved" from the owner in chat. The spec
   is then merged into `main` through a PR labeled `docs`.

The markdown in the repository is the source of truth. The Artifact is a
rendered view for review and is regenerated from the markdown; HTML is
never committed as a spec. The page is rendered and checked in both
themes with the scripts in `tools/spec-review`, whose README holds the
steps.

**Plan** (`docs/plans/<topic>.md`, copy `TEMPLATE.md`) is written for
the engineer and is derived from the approved spec. It fixes what the
tasks are, in what order, and what each one promises to the next; it
does not carry the implementation. The first plan of M1 did, at 5,400
lines of which four fifths were Swift written without a compiler, and
for the tasks with real logic in them half to all of that code was
rewritten once it met the compiler, the tests and a measurement, while
the task table, the global constraints and the interfaces between tasks
held from the day they were approved. So a plan holds:

- Global constraints and a file map, once for the whole plan.
- Per task, 50 to 100 lines: the goal and the files it touches; its
  interface as signatures, meaning types, methods, errors and their
  visibility, since that is what later tasks depend on; the invariants
  in prose, the "why" a signature cannot say; the list of tests, one
  line each saying what the test proves; and the facts verified by hand
  together with the traps found on the way.
- Code only where it already ran: a spike's result, a compiler probe, a
  measured query. Code that has not been executed is a draft, and a
  draft belongs in the task's branch, not in the plan.

The plan is the engineer's (section 2), and its PR merges like any
other (section 6). The second agent's review of it covers the task
table, which becomes the child issues of the epic, and the interface of
each task, because names, visibility and members without a caller are
exactly what a code review would otherwise catch one task too late.
Once a task ships, its section is history: a departure is stated in the
PR and fixed forward into the sections that depend on it (section 6),
never back into the shipped one.

## 8. Architecture decision records

A decision that constrains future work is recorded as an ADR in
`docs/adr/NNNN-title.md` with Context, Decision and Consequences. An ADR
is proposed through a PR labeled `arch` and `needs-owner`; merging the
PR moves it from Proposed to Accepted, and only the owner's OK merges
it (section 2). Superseded ADRs are kept and marked as such.

ADRs appear at two moments:

- **After a spec is approved.** The decisions in it that constrain
  future work are extracted into ADRs, in the same PR as the spec or
  right after it.
- **During implementation**, when an unplanned decision is made that
  would be expensive to reverse.

Example for M1. The toolchain spike ends with ADR-0001 "Build the core
in full Swift on the standard library and FoundationEssentials", which
constrains every module. The spec "Core storage and search" is approved,
and out of it comes ADR-0002 "Persistence is an append-only event log on
top of SQLite", which constrains sync and search. Later, implementation
runs into the size of the web bundle, and ADR-0003 "The search index is
rebuilt on open instead of persisted" records that. Naming a function is
not an ADR; anything a newcomer would ask "why is it this way" about is.

## 9. Closing an increment

A milestone is closed when all of the following hold:

- Every issue in the milestone is closed.
- CI is green on `main`.
- `CHANGELOG.md` moves the Unreleased section into a versioned one.
- `main` is tagged `v0.N.0` and a GitHub Release is created with
  `gh release create`.
- The project's `Board` view is filtered to the next milestone.
- There is something runnable on at least one platform. For M0 that is
  the repository with the process in place; for M1, the core test suite
  and a command-line demo of the core.

Closing is an owner's gate: the engineer prepares all of it, and the tag
and the release wait for the owner's go.

Versions are `v0.N.0` with `N` equal to the milestone number until the
first public release.

## 10. Continuous integration

CI is two jobs, and both run on every pull request, on `main` and on
demand. The Linux job runs build, the test suite on the host, the same
suite on wasm32 under WasmKit, and a release wasm build checked against
the size budget in `scripts/wasm-size.sh`, which is one script so that
the run in CI and the run on a laptop are the same command. The macOS job first checks
that Xcode's toolchain is the version `.swift-version` pins, then
compiles the core, and the Apple UI library from `Apps/Apple`, against
the iOS and watchOS SDKs, builds and tests `Apps/Apple`, and builds
both packages with Xcode's toolchain too. Those builds stay because
Apple accepts store builds from Xcode's toolchain, and because they are
what shows that, from Xcode 27 on, the pinned toolchain and Xcode's are
one version (ADR-0008). Its last step builds the iPhone and iPad app
from the Xcode project for the simulator, unsigned, together with the
list screen's walks, which it builds and does not run. Both jobs are
required checks of the `main` ruleset (section 3).

The walks run in a workflow of their own, `Walks`
(`.github/workflows/walks.yml`), on the same macOS runner: every night
on `main` at 02:17 UTC, and on any branch on demand,
`gh workflow run walks.yml --ref <branch>`. Each class of the iPhone's
walks runs in a job of its own, three jobs at a time, on an iPhone 17
with the newest runtime the runner has that offers one, iOS 27.2 today
(2026-12-08), where some walks fail that pass on iOS 26.3, the runtime
they were tuned on (#235). So until the nightly run is green, a
dispatched run is compared with the last nightly run and does not
replace the local run section 6 asks for. The iPad's walks, the classes
that walk the wide window, do not run in CI yet. A walk that runs
across the simulator's midnight fails (#226), so a job refuses to start
from 22:00 UTC on, and a run dispatched late in the UTC day is refused.
A walk that fails or hangs fails the run, and the run keeps the walks'
log and their result bundle, with a screenshot of each failure, as
artifacts. It runs on no pull request by itself and is no required
check.

A new check or workflow in CI merges green. A walk or a test known to
fail there is marked by name with its issue, skipped or expected to
fail, and is never left to turn the run red. `Walks` merged before
this rule with its nightly run red, and #235 brings it under the rule.

The local check is one command, `scripts/check.sh`: it builds and tests
the root package and tests `Apps/Apple`, and leaves wasm32, the Xcode
project's build and the walks to CI and to `scripts/ui-walks.sh`. The
orchestrator's test gate runs the same script, named in
`.agy/test-command` (`.claude/test-command` is a symlink to it).

Constraint: the macOS job runs on pull requests only while the
repository is public. The repository was made public on 2026-10-24, when
the private plan's minutes ran out, and GitHub-hosted runners, the
macOS one included, cost nothing on a public repository. On the free
plan a repository that is private has 2000 Actions minutes per month,
and macOS runners consume them at a 10x multiplier, which leaves roughly
200 macOS minutes. If the repository goes private again, the macOS job
goes back to `main` and on demand, and a change that needs it before a
merge starts it from the Actions tab.

## 11. M0 deliverables

1. Local repository initialized, private GitHub repository created via
   `gh`, bootstrap commit with the layout from section 3.
2. Labels, the four milestones, issue and PR templates.
3. `docs/process.md` (this document), `CLAUDE.md`, `docs/brief.md`.
4. First M1 issues: a spike on the Embedded Swift toolchain for WASM and
   watchOS, and the storage and search architecture discussion.
5. Tag `v0.0.0` and a release, so the increment-closing ritual runs once
   end to end.

## 12. Known gaps

- `docs/style.md` was written from the reviews of M1's first seven tasks
  and is not complete; it grows with the rules the owner adds or accepts
  (section 6).
- Part of the project's setup lives only in GitHub's web interface. The
  API sets a field's options, an item's position and a view's name,
  layout, filter and visible fields, but not a view's grouping or
  sorting and not the workflows, which it can only read or delete. If
  the project is ever rebuilt, section 4 is its description and those
  settings are made by hand.
