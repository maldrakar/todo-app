#!/usr/bin/env bash
# Runs the list screen's walks, the UI-test target `TodoUITests` of Apps/Apple/Todo.xcodeproj, on a simulator of its
# own (#197). It creates a new device, never touching one that exists, builds the command-line tool and the app with
# its walks, seeds a store through the tool, runs the walks named or all of them, and deletes the device on every
# exit. Each walk launches the app over a fresh copy of that store.
#
# usage: scripts/ui-walks.sh [--device TYPE] [--runtime ID] [--record] [CLASS[/TEST] ...]
#   CLASS[/TEST]  a walk class of Apps/Apple/UITests, DropWalks, or one walk, DropWalks/testDropInsideABlock;
#                 none runs them all
#   --device      the simulator's device type, "iPhone 17" unless given
#   --runtime     the iOS runtime's id, unless given the newest installed that offers the device type; on the
#                 development Mac today that is iOS 26.3 for an iPhone 17, the runtime the walks were tuned on
#   --record      records the device's screen to walks.mp4, for what a walk cannot assert, such as a tint
#
# It fails when a walk fails, when no walk ran, and when every walk that ran was skipped, which walks nothing: a walk
# skips itself in a window that is not the one it walks, so PaneWalks, the class of the wide window, skips every walk
# on an iPhone, and every other class on an iPad (#237). A walk that skips for a reason of its own, as
# BackWalks/testTurnedWideAndBack does on an iPhone that stays narrow sideways, fails a run of it alone in the same
# way. It fails too when the device cannot be created, `simctl create` printing something that is not a device's id.
#
# It runs with the Xcode `xcode-select` or DEVELOPER_DIR names, whose toolchain must be the Swift .swift-version pins:
# Xcode 27.2 for Swift 6.4.2. What the run keeps is in a new directory under TMPDIR, which the run prints: the log, the
# result bundle, the store of each walk and the video.
set -euo pipefail
cd "$(dirname "$0")/.."

device="iPhone 17"
runtime=""
record=""
walks=()
while [ $# -gt 0 ]; do
  case $1 in
    --device) device=$2; shift 2 ;;
    --runtime) runtime=$2; shift 2 ;;
    --record) record=1; shift ;;
    -h | --help) sed -n '2,23p' "$0" | cut -c3-; exit 0 ;;
    -*) echo "ui-walks: unknown option $1" >&2; exit 2 ;;
    *) walks+=("$1"); shift ;;
  esac
done

pin=$(cat .swift-version)
case "$(xcrun swift --version 2>&1)" in
  *"swiftlang-$pin."*) ;;
  *)
    echo "ui-walks: Xcode's toolchain is not Swift $pin, which .swift-version pins; set DEVELOPER_DIR to the Developer" \
      "directory of the Xcode that ships it, as README.md names it" >&2
    exit 1
    ;;
esac
# The newest runtime need not offer the device type: iOS 27.1 offers the iPhone Duo alone.
if [ -z "$runtime" ]; then
  runtime=$(xcrun simctl list runtimes -j available | jq -r --arg device "$device" '
    [.runtimes[] | select(.platform == "iOS" and any(.supportedDeviceTypes[]?; .name == $device or .identifier == $device))]
    | sort_by(.version | split(".") | map(tonumber)) | last | .identifier // empty')
  if [ -z "$runtime" ]; then
    echo "ui-walks: no installed iOS runtime offers the device type $device" >&2
    exit 1
  fi
fi

tmp=${TMPDIR:-/tmp}
out=$(mktemp -d "${tmp%/}/ui-walks.XXXXXX")
name="ui-walks-$$"
udid=""
recorder=""
# A device's id, as `simctl create` prints it and `simctl list` names it.
is_device_id() {
  [[ $1 =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]
}
cleanup() {
  status=$?
  # A second Ctrl-C would end the cleanup before the device is deleted.
  trap '' INT TERM
  if [ -n "$recorder" ]; then kill -INT "$recorder" 2>/dev/null || true; wait "$recorder" 2>/dev/null || true; fi
  # A Ctrl-C during `simctl create` can leave a device that `udid` never got: it is found by its name.
  if [ -z "$udid" ]; then
    udid=$(xcrun simctl list devices | sed -nE "s/^ *$name \(([0-9A-F-]{36})\).*/\1/p" | head -1) || true
  fi
  if is_device_id "$udid"; then
    xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
    if xcrun simctl delete "$udid" >/dev/null 2>&1; then
      echo "ui-walks: deleted the device $udid"
    else
      echo "ui-walks: could not delete the device $udid; \`xcrun simctl delete $udid\` does" >&2
    fi
  fi
  # The builds are half a gigabyte a run and the next run makes its own.
  rm -rf "$out/build" "$out/cli"
  echo "ui-walks: what the run keeps is in $out"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# `simctl create` prints some of its failures where it prints the id, a device type the runtime does not offer among
# them ("Unable to create a device for device type: iPhone 17 ..., runtime: iOS 27.1 ..."), so `udid` takes only an id.
created=$(xcrun simctl create "$name" "$device" "$runtime") || true
if ! is_device_id "$created"; then
  echo "ui-walks: could not create a device of type $device on $runtime${created:+: $created}" >&2
  exit 1
fi
udid=$created
echo "ui-walks: a new $device on $runtime, $udid"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null
# The software keyboard stays up for a typed text only with this off, and the setting is read at boot.
xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool false
xcrun simctl shutdown "$udid"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null

echo "ui-walks: building the command-line tool, the app and its walks"
cli=$(xcrun swift build --product todo --scratch-path "$out/cli" --show-bin-path)
xcrun swift build --product todo --scratch-path "$out/cli" >"$out/cli.log" 2>&1 \
  || { tail -20 "$out/cli.log" >&2; exit 1; }
xcodebuild build-for-testing -project Apps/Apple/Todo.xcodeproj -scheme Todo \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$out/build" >"$out/build.log" 2>&1 \
  || { grep -E "error:" "$out/build.log" | head -20 >&2; exit 1; }
xctestrun=$(ls "$out"/build/Build/Products/*.xctestrun | head -1)

mkdir "$out/store"
project=$(Apps/Apple/UITests/seed.sh "$cli/todo" "$out/store/todo.sqlite")

if [ -n "$record" ]; then
  xcrun simctl io "$udid" recordVideo --codec h264 --force "$out/walks.mp4" 2>/dev/null &
  recorder=$!
fi

only=()
for walk in ${walks[@]+"${walks[@]}"}; do only+=("-only-testing:TodoUITests/$walk"); done
echo "ui-walks: walking ${walks[*]:-every walk}"
status=0
# A failure keeps its screenshot in the result bundle; the device's logs it would add are 400 MB a run. A walk that
# runs ten minutes, four times the longest, has hung, and fails rather than holding the run for ever.
TEST_RUNNER_WALK_STORE="$out/store/todo.sqlite" TEST_RUNNER_WALK_PROJECT="$project" xcodebuild test-without-building -xctestrun "$xctestrun" \
  -destination "platform=iOS Simulator,id=$udid" ${only[@]+"${only[@]}"} -resultBundlePath "$out/walks.xcresult" \
  -collect-test-diagnostics never -test-timeouts-enabled YES -default-test-execution-time-allowance 600 \
  >"$out/walks.log" 2>&1 || status=$?
grep -E "^Test Case .*(passed|failed|skipped)|: error: " "$out/walks.log" | sed -E 's/^Test Case //' || true
passed=$(grep -cE "^Test Case .* passed" "$out/walks.log" || true)
failed=$(grep -cE "^Test Case .* failed" "$out/walks.log" || true)
skipped=$(grep -cE "^Test Case .* skipped" "$out/walks.log" || true)
echo "ui-walks: $passed passed, $failed failed, $skipped skipped; the log is $out/walks.log, the results" \
  "$out/walks.xcresult"
if [ "$status" -eq 0 ] && [ $((passed + failed + skipped)) -eq 0 ]; then
  echo "ui-walks: no walk ran; is each name a class of Apps/Apple/UITests or a class and one of its walks?" >&2
  status=1
fi
if [ "$status" -eq 0 ] && [ "$skipped" -gt 0 ] && [ $((passed + failed)) -eq 0 ]; then
  echo "ui-walks: every walk was skipped, so nothing was walked; a walk skips itself in a window that is not the one" \
    "it walks, so this is usually a class of the wide window, PaneWalks, on an iPhone, or another class on an iPad," \
    "each walk's reason being in the log" >&2
  status=1
fi
exit "$status"
