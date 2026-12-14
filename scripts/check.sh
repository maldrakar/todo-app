#!/bin/sh
# Runs the fast local checks of the whole repository, one step after another, and stops at the first that fails: the
# root package's build, a fresh copy of westron's Antigravity CLI (agy) plugin in .agents/plugins/westron from the
# westron checkout the build resolved (git-ignored, listed by .agents/plugins.json), westron's raw-values lint and the
# root package's suite on the host, and on macOS the suite of the package in
# Apps/Apple and the build of its Mac app with the SDK's version stamped in it (scripts/mac-sdk-stamp.sh), all with the
# toolchain .swift-version pins. It is the command the orchestrator's test gate runs in an implementer's worktree
# (.agy/test-command) and the one to run before a pull request (#216). The wasm32 suite, the size budget and the
# Xcode project's build stay in CI, and the list screen's walks in scripts/ui-walks.sh.
set -eu
cd "$(dirname "$0")/.."

# swiftly's proxy runs the toolchain .swift-version names, found from the directory it runs in, Apps/Apple's included;
# a plain `swift` on a Mac is Xcode's, whatever version that Xcode ships.
swift="$HOME/.swiftly/bin/swift"
[ -x "$swift" ] || swift=swift

pin=$(cat .swift-version)
version=$("$swift" --version 2>&1 || true)
# swift.org's toolchain and Xcode's both print a release ending in .0 without it, 6.4.0 as "Swift version 6.4", and any
# other in full, 6.4.2 as "Swift version 6.4.2".
case "$version" in
  *"Swift version $pin "* | *"Swift version ${pin%.0} "*) ;;
  *)
    echo "check: $swift is not Swift $pin, which .swift-version pins; its \`--version\` printed:"
    echo "$version"
    exit 1
    ;;
esac

step() {
  dir=$1
  shift
  echo "check: swift $* in $dir"
  (cd "$dir" && "$swift" "$@") || {
    status=$?
    echo "check: failed at swift $* in $dir"
    exit "$status"
  }
}

step . build
# The build has resolved westron, so its checkout holds the installer; the copy follows the revision Package.swift pins.
if [ -x .build/checkouts/westron/plugins/westron/install-agy.sh ]; then
  echo "check: .build/checkouts/westron/plugins/westron/install-agy.sh"
  .build/checkouts/westron/plugins/westron/install-agy.sh . || {
    status=$?
    echo "check: failed at .build/checkouts/westron/plugins/westron/install-agy.sh"
    exit "$status"
  }
fi
step . package westron-lint
step . test
# Apps/Apple imports SwiftUI and AppKit, which only a Mac's SDK has.
if [ "$(uname -s)" = Darwin ]; then
  step Apps/Apple test
  # The Mac app, which `swift test` does not link, built to read the SDK it names (#241).
  step Apps/Apple build --product todo-mac
  echo "check: scripts/mac-sdk-stamp.sh"
  scripts/mac-sdk-stamp.sh || {
    status=$?
    echo "check: failed at scripts/mac-sdk-stamp.sh"
    exit "$status"
  }
fi
echo "check: every step passed"
