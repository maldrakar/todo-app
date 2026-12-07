# Plan: Topic

- Status: Draft | Merged YYYY-MM-DD
- Spec: `docs/specs/<topic>.md`, approved YYYY-MM-DD
- Epic: #N

Written for the engineer and derived from the approved spec. The plan
fixes what the tasks are, in what order, and what each one promises to
the next. It does not carry the implementation: code appears only where
it already ran. A task section is 50 to 100 lines. Once a task ships its
section is history; a departure is stated in the task's pull request and
fixed forward into the sections that depend on it, never back into the
shipped one (`docs/process.md`, sections 6 and 7).

A plan is written by hand from this template, and it holds four things
besides the task sections:

- A file map: for every file the plan creates or changes, the tasks that
  change it, so that a task knows who else touches its files.
- Tasks sized so that one is one issue, one branch and one pull request,
  and its section stays within 50 to 100 lines. A task that needs more
  is split; one that is a few lines is folded into its neighbour.
- For every task, the interfaces it produces for later tasks, as
  signatures, and the ones it consumes from earlier tasks, named by task
  and symbol.
- A self-review against the spec at the end, which names the task that
  covers each section of the spec and states every deviation.

A plan is executed task by task, as `docs/process.md` describes (section
5: the tasks become the sub-issues of the epic; section 6: branch,
test-first work, the second agent's review, the pull request that closes
the issue, and "Working from a plan"). The implementer, and the second
agent that reviews its diff, read the global constraints, the spec, the
task's section and `docs/style.md`. The section needs no step-level code.

## Global constraints

The rules every task obeys, each with the spec section or ADR it comes
from.

-

## File map

| File | Task | Holds |
| ---- | ---- | ----- |
|      |      |       |

## Tasks

| # | Issue | Title | Labels | Depends on |
| - | ----- | ----- | ------ | ---------- |
| 1 |       |       |        |            |

The second agent's review of the plan covers this table and the
interface of every task below (`docs/process.md`, section 7).

### Task 1: Title

**Goal.** What exists when the task is done that did not before.

**Files.** Created or changed, with the target each belongs to.

**Interface.** Signatures only: the types, methods, errors and their
visibility that later tasks or the outside call. Nothing without a
caller in this task or in a named later one. What the task consumes from
earlier tasks is named here by task and symbol, not repeated as
signatures.

```swift
public struct Example {
    public init()
    public func run() throws(ExampleError)
}
```

**Rules.** The invariants in prose, the "why" a signature cannot say,
each with the spec section or ADR it comes from.

-

**Tests.** One line per test: its name and what it proves. The issue's
acceptance criteria map onto these.

- `aTestName`:

**Verified facts and traps.** What was run or measured by hand, with the
date, and the failure modes already known on the way. Code here only if
it was executed.

-

## Self-review against the spec

Section by section of the spec, which task covers it. Deviations from
the spec, each stated where it happens.
