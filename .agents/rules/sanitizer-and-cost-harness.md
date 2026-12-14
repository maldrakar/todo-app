---
trigger: model_decision
description: Read when running ThreadSanitizer (TSan) on Swift packages or measuring performance / SQLite query cost on a 50,000-task store.
---

# ThreadSanitizer & 50k-Task Cost Harness

## ThreadSanitizer (TSan)

```sh
export PATH="$HOME/.swiftly/bin:$PATH"
mkdir -p .build
swift test --sanitize=thread --scratch-path <scratch>/tsan/build
```

- **Traps:**
  1. `StoreOpenTests`, `TodoCLITests`, and `DeviceFileTests` write `.build/<name>.sqlite` relative to the package root. When `--scratch-path` points outside the checkout, they fail with `SQLITE_CANTOPEN (14)` unless `mkdir -p .build` exists in the checkout.
  2. A run that emits TSan warnings (`grep -c 'WARNING: ThreadSanitizer'`) may exit with signal 6 and slow timing tests (`rebuildingATenThousandDeepChainStaysLinear`) enough to fail from reporting overhead.

## 50,000-Task Cost Harness (`docs/style.md` release-build measurements)

- Always measure **release** builds (debug is 4–6x slower).
- Seed #144's realistic fixture (from PR #154): 50,000 tasks via `receive`, 500 projects, 40% `when`, 10% `deadline`, 70% `done`, 2% `trashed`, 10 tags.
- **Rank key trap:** Use fixed-width rank keys when seeding 50k tasks; chaining `Rank.between(last, nil)` 50,000 times bloats the SQLite file to ~1 GB.
- Compare against `main` using two sibling harness executables (one depending on a detached worktree of `main`, one on the candidate branch) over 6 interleaved rounds, reporting medians. Remove temporary worktrees and build directories once done.
