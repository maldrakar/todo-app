---
trigger: model_decision
description: Read when building or testing Apps/Apple from Linux via the ios CLI, running or debugging iOS simulator UI walks/screenshots, or hand-checking todo-mac via Accessibility/CGEvent.
---

# macOS App Hand-Checks & Local iOS Simulator Notes

## `ios` CLI Bridge (Linux Container → Mac)

When running inside the Linux workspace container (`uname -s` is `Linux`) and `ios` (`/usr/local/bin/ios`) is on `PATH`, use it to run Xcode builds, tests, and simulator tasks on the connected development Mac:

- `ios devices` — check the Mac connection, list available simulators, and show the selected paired physical iPhone.
- `ios apple-test` — run `swift test` in `Apps/Apple` on the Mac (`TodoAppleUITests` and `ProjectFileTests`).
- `ios test [Class[/testMethod]]` — run iOS simulator UI walks (`Apps/Apple/UITests`, e.g. `ios test CardWalks/testListsScreenBottomBarLayout`) on the Mac.
- `ios build` — build the iOS app for Simulator on the Mac.
- `ios run` — launch the app in Simulator on the Mac.
- `ios logs` — stream/read simulator app logs from the Mac.
- `ios screenshot [png]` — capture a PNG screenshot from Simulator on the Mac.

Simulators on the Mac are a shared resource across concurrent workers, so never run two `ios test` / `ios run` / `ios device` commands concurrently.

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
