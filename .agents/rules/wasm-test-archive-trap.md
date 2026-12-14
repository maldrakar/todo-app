---
trigger: model_decision
description: Read when building or debugging wasm32 tests, renaming or deleting Swift test files, or seeing wasm-ld duplicate symbol errors.
---

# Wasm32 Static Archive Trap for Deleted or Renamed Tests

A test file built for `wasm32` and subsequently deleted or renamed stays inside `.build/out/Products/Debug-webassembly-wasm32/lib<Target>.a` (or the scratch build's `Products/Debug-webassembly-wasm32/lib<Target>.a`), because the static archive retains old object members (`ar t` shows both).

- **Symptom:** Next local `wasm32` test build fails with `wasm-ld: error: duplicate symbol` even after deleting object files and target intermediates. Clean CI builds never fail on it.
- **Fix:** After removing or renaming a test file (or throwaway `@testable` probe) built for `wasm32`, delete the target archive:
  ```sh
  rm -f .build/out/Products/Debug-webassembly-wasm32/lib<Target>.a
  ```
