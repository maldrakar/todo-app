---
trigger: model_decision
description: Read when building, signing, or installing the iOS app onto the owner's physical iPhone or iPad (via the ios CLI from Linux or Xcode on macOS).
---

# Building and Installing on the Owner's Physical iPhone / iPad

## Primary Path from Linux Container: `ios` CLI Bridge

When running inside the Linux workspace container (`uname -s` is `Linux`) and `ios` (`/usr/local/bin/ios`) is on `PATH`, it bridges directly to Xcode on the connected development Mac:

- `ios devices` — verify the Mac connection, list available simulators, and check the selected paired physical iPhone.
- `ios device` — sync, build, sign, install, and launch `Todo` (`dev.maldrakar.todo`) on the Mac's paired physical iPhone. Installation succeeds even when the phone is locked; auto-launch requires the iPhone screen to be unlocked.
- `ios device --build-only` — build and sign without installing or launching.

Do not run `ios device` concurrently with `ios test` or `ios run` on another worker.

## Direct macOS Path (`xcodebuild` + `xcrun devicectl`)

Use these steps in a native macOS shell where `ios` is not present:

- **Device:** Find the connected iPhone's or iPad's UUID with `xcrun devicectl list devices` and use it as `<DEVICE_UUID>` below. An iPhone stays reachable over Wi-Fi (`localNetwork`) after it has been paired by cable once.
- **Isolation:** Export a clean copy so no worktree is dirtied:
  ```sh
  mkdir -p <scratch>/iphone/src
  git archive HEAD | tar -x -C <scratch>/iphone/src
  cp Apps/Apple/Signing.xcconfig <scratch>/iphone/src/Apps/Apple/Signing.xcconfig
  ```
  (`Apps/Apple/Signing.xcconfig` is git-ignored, copied from `Signing.xcconfig.example`, and holds the owner's `DEVELOPMENT_TEAM`; free team profiles expire after 7 days and renew on rebuild; first install requires trusting the developer certificate on the phone under Settings → General → VPN & Device Management.)
- **Build & Install (Xcode 27.2):**
  Pass `-allowProvisioningUpdates` alone (adding `-allowProvisioningDeviceRegistration` previously failed with a profile format error):
  ```sh
  DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer \
    nice -n 10 xcodebuild \
    -project <scratch>/iphone/src/Apps/Apple/Todo.xcodeproj \
    -scheme Todo \
    -destination 'id=<DEVICE_UUID>' \
    -configuration Debug \
    -derivedDataPath <scratch>/iphone/dd \
    -allowProvisioningUpdates build

  xcrun devicectl device install app --device <DEVICE_UUID> \
    <scratch>/iphone/dd/Build/Products/Debug-iphoneos/Todo.app
  xcrun devicectl device process launch --device <DEVICE_UUID> dev.maldrakar.todo
  ```
- Remove `<scratch>/iphone` once the owner confirms no reinstall is needed.
