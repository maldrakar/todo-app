---
trigger: model_decision
description: Read when the owner asks to build, sign, or install the iOS app onto their physical iPhone or iPad.
---

# Building and Installing on the Owner's Physical iPhone / iPad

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
