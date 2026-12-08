#!/bin/sh
# Checks that the built `todo-mac` names the macOS SDK it was built against, the `sdk` of its LC_BUILD_VERSION, and
# not the oldest macOS it runs on (#241). SwiftUI picks its behaviour by that SDK version, and on an executable stamped
# `sdk 14.0` macOS 27 takes the path of the releases before 26, which draws the sidebar's rows 40 pt below where it
# hit-tests them, so every click selects the row below the one aimed at. Swift Build, SwiftPM's build system since
# 6.4.0, stamped the deployment target there, and `Apps/Apple/Package.swift` now passes the linker the version xcrun
# names, the one this script compares with. No test in `swift test` can hold this: `xctest` carries the SDK's real
# version and never takes the old path. The binary is read from where `swift build` in Apps/Apple puts it, so build it
# first; `scripts/check.sh` and the macOS job of CI do.
set -eu
cd "$(dirname "$0")/.."

BINARY=Apps/Apple/.build/debug/todo-mac
[ -f "$BINARY" ] || { echo "sdk stamp: nothing to read: no $BINARY; build it with \`swift build --product todo-mac\` in Apps/Apple"; exit 1; }

# `otool -l` prints the load command as lines of a name and a value, `sdk 14.0` among them. Both readings are the tail
# of a pipeline, where `set -e` sees only the last command, so an empty one is refused below by name.
STAMPED=$(otool -l "$BINARY" | awk '$1 == "cmd" { build = ($2 == "LC_BUILD_VERSION") } build && $1 == "sdk" { print $2; exit }')
SDK=$(xcrun --sdk macosx --show-sdk-version)
[ -n "$STAMPED" ] || { echo "sdk stamp: $BINARY has no LC_BUILD_VERSION with an sdk"; exit 1; }
[ -n "$SDK" ] || { echo "sdk stamp: xcrun printed no macOS SDK version"; exit 1; }

# Major and minor only, a missing minor read as 0: otool prints a version with a patch of 0 without it, the two may
# spell one SDK with and without its patch, and SwiftUI's choice of a path goes by the release, never by its patch.
release() {
  echo "$1" | awk -F. '{ printf "%s.%s\n", $1, ($2 == "" ? 0 : $2) }'
}

echo "sdk stamp: $BINARY says sdk $STAMPED, the macOS SDK is $SDK"
if [ "$(release "$STAMPED")" != "$(release "$SDK")" ]; then
  echo "sdk stamp: $(release "$STAMPED") is not $(release "$SDK"): SwiftUI would take an older release's path, which" \
    "puts every sidebar click on the row below (#241); the \`-platform_version\` linker flag of \`todo-mac\` in" \
    "Apps/Apple/Package.swift, whose SDK version the manifest asks of xcrun once, when it is evaluated, did not" \
    "reach the link or named another SDK; if the selected Xcode changed since the last build, SwiftPM may have" \
    "reused a manifest evaluated under the other one: remove Apps/Apple/.build and build again"
  exit 1
fi
echo "sdk stamp: $(release "$STAMPED") is the SDK's release"
