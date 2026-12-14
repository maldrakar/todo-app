---
trigger: model_decision
description: Read when hand-checking todo-mac via Accessibility/CGEvent or running/debugging local iOS simulator UI walks.
---

# macOS App Hand-Checks & Local iOS Simulator Notes

## Local iOS Simulator Runtimes & Walks (`scripts/ui-walks.sh`)

- `xcode-select` points to Xcode 27.2 (Swift 6.4.2, matching `.swift-version`).
- Both **iOS 26.3** and **iOS 27.2** (`com.apple.CoreSimulator.SimRuntime.iOS-27-2`, 8.32 GB) runtimes are installed on this Mac (ignore `...iOS-27-2-iPhone19-4`, which offers no iPhone 17).
- `scripts/ui-walks.sh` automatically selects the **newest** runtime offering iPhone 17, so local runs default to **iOS 27.2** unless `--runtime com.apple.CoreSimulator.SimRuntime.iOS-26-3` is passed.
- Always wrap `scripts/ui-walks.sh` in `lockf /tmp/todo-ui-walks.lock scripts/ui-walks.sh ...` so concurrent agents never contend for Simulator.
- Never touch or click inside the owner's own booted simulators (`xcrun simctl list devices booted`). Always delete/shut down any simulator booted manually.

## `todo-mac` Hand-Checks

- Build `todo-mac` with a separate `--scratch-path` and scratch `TODO_DB` so it never touches real data or contends with `.build`; always kill launched processes before finishing.
- **Ask the owner in chat before driving real mouse clicks or HID keyboard input on screen.**
- Window-only screenshots (`screencapture -x -o -l<windowID>` via `CGWindowListCopyWindowInfo`) capture only the `todo-mac` window — never capture the whole screen.
- The owner uses Stage Manager and dark mode. Never send `⌥⌘N` (Arc's global hotkey). After any modifier key posted through HID (`CGEvent`), send modifier key-up events so `Command` never stays stuck.
