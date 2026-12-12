#!/bin/bash
# Checks the project:
#   1. type-checks the app and the widget (each with the Shared code), as the compiler would on iOS 18
#   2. runs the unit tests (GhostWidgetTests/) on macOS
#   3. builds the ghost engines (Packages/ShioriEngines: Kawari, Satori, YAYA) and runs their tests, which load the
#      sample ghosts in reference_files/
#   4. with Xcode installed: builds the app and widget for the iOS simulator with Xcode, and runs GhostWidgetTests
#      on an iPhone simulator (unsigned, into its own build folder, so an open Xcode isn't disturbed)
#   5. on request only (they take minutes): the UI tests (GhostUITests/), which drive the app as a person would and
#      save screenshots, on an iPhone simulator (`ui`, the widget on the home screen too) or on the iPhone plugged in
#      (`device`: signed with the project's team; the iPhone must be unlocked, trust the developer, and have
#      Settings > Developer > Enable UI Automation on). The screenshots are saved, named by test, to
#      $TMPDIR/ukagaka-ui/<ui|device>/.
#
#     scripts/check/check.sh            # all four (4 only when Xcode is installed)
#     scripts/check/check.sh typecheck  # only 1
#     scripts/check/check.sh test       # only 2
#     scripts/check/check.sh engines    # only 3
#     scripts/check/check.sh ios        # only 4
#     scripts/check/check.sh ui         # 5 on a simulator
#     scripts/check/check.sh device     # 5 on the iPhone
#
# Steps 1-3 need only the command line tools.
# Sources are copied to a temporary folder and adjusted for macOS first: UIKit is replaced by the stand-ins in
# MacShims.swift, ZIPFoundation is stubbed, and `@concurrent` (Swift 6.2, newer than the Mac's compiler) is dropped.
# The real build is still Xcode's; this catches type errors and logic regressions before a device test.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
SDK=$(xcrun --show-sdk-path)
TARGET=arm64-apple-macos15   # the macOS release of the same year as iOS 18, the app's minimum
MODE=${1:-all}

# Copies Swift files into $1, adjusted for macOS
adjusted() {
    local out=$1; shift
    mkdir -p "$out"
    for f in "$@"; do
        sed -e 's/@concurrent//' \
            -e 's/^import UIKit/import AppKit/' \
            -e 's/^import ZIPFoundation//' \
            -e 's/#if canImport(ZIPFoundation)/#if true/' \
            -e 's/#if !canImport(ZIPFoundation)/#if false/' \
            -e 's/\.navigationBarTrailing/.automatic/g' \
            -e 's/#available(iOS \([0-9.]*\), \*)/#available(macOS \1, *)/g' \
            "$f" > "$out/${f//\//__}"
    done
}

SHARED=(Shared/*/*.swift)
WIDGET_SHARED=(Shared/Engine/*.swift Shared/Models/*.swift Shared/Views/*.swift)   # the widget target doesn't compile Shared/Services
APP=(Ghost_Widget_Project/*.swift Ghost_Widget_Project/*/*.swift)
WIDGET=(GhostWidget/*.swift GhostWidget/*/*.swift)
status=0
# The engines package, built once and kept between runs (the first build compiles SQLite and takes a minute)
ENGINES_BUILD="${TMPDIR:-/tmp}/ukagaka-engines-build"

# The command line tools don't always find Swift Testing's macros (@Test, @Suite: "plugin for module 'TestingMacros'
# not found"); point at them when they're there
TESTING_PLUGINS=()
CLT_PLUGINS=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
[[ -z ${DEVELOPER_DIR:-} && -d $CLT_PLUGINS ]] && TESTING_PLUGINS=(-Xswiftc -plugin-path -Xswiftc "$CLT_PLUGINS")
if [[ $MODE == all || $MODE == typecheck ]]; then
    # The app and widget import ShioriEngines: build it and point the compiler at its module and the C modules under it
    if ! swift build --package-path Packages/ShioriEngines --build-path "$ENGINES_BUILD" --target ShioriEngines > "$WORK/engines-build.log" 2>&1; then
        echo "✘ engines package doesn't build:"; grep -E "error:" "$WORK/engines-build.log" | head -20; exit 1
    fi
    debug="$ENGINES_BUILD/arm64-apple-macosx/debug"
    ENGINE_FLAGS=(-I "$debug/Modules")
    for m in CKawari CSatori CYAYA CSaori CLzma; do ENGINE_FLAGS+=(-Xcc "-fmodule-map-file=$debug/$m.build/module.modulemap"); done
    for target in app widget; do
        dir="$WORK/$target"
        if [[ $target == app ]]; then adjusted "$dir" "${SHARED[@]}" "${APP[@]}"; else adjusted "$dir" "${WIDGET_SHARED[@]}" "${WIDGET[@]}"; fi
        cp scripts/check/MacShims.swift "$dir/"
        # MemberImportVisibility as in the Xcode project: a file must import a module itself to use its methods
        if swiftc -typecheck -D DEBUG -sdk "$SDK" -target "$TARGET" -enable-upcoming-feature MemberImportVisibility "${ENGINE_FLAGS[@]}" "$dir"/*.swift 2> "$WORK/$target.log"; then
            echo "✔ $target type-checks"
        else
            echo "✘ $target has errors:"
            grep -E "error:" "$WORK/$target.log" | grep -v "^ " | sed -e "s#$dir/##" -e 's#__#/#g' || true
            status=1
        fi
    done
fi

if [[ $MODE == all || $MODE == test ]]; then
    # A Swift package whose library is the app's code (module Ukagaka_Ghost_Widget, as in Xcode) minus its @main,
    # using the engines package. Kept in one place between runs, so the engines aren't rebuilt every time.
    pkg="${TMPDIR:-/tmp}/ukagaka-check-package"
    rm -rf "$pkg/Sources" "$pkg/Tests"
    app_files=()
    for f in "${APP[@]}"; do [[ $f == */MyApp.swift ]] || app_files+=("$f"); done
    adjusted "$pkg/Sources/Ukagaka_Ghost_Widget" "${SHARED[@]}" "${app_files[@]}"
    cp scripts/check/MacShims.swift "$pkg/Sources/Ukagaka_Ghost_Widget/"
    mkdir -p "$pkg/Tests/GhostWidgetTests"
    cp GhostWidgetTests/*.swift "$pkg/Tests/GhostWidgetTests/"
    cat > "$pkg/Package.swift" <<'EOF'
// swift-tools-version:6.0
import PackageDescription
let package = Package(
    name: "GhostWidgetCheck",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "ROOT/Packages/ShioriEngines")],
    targets: [
        .target(name: "Ukagaka_Ghost_Widget", dependencies: [.product(name: "ShioriEngines", package: "ShioriEngines")], swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("MemberImportVisibility")]),
        .testTarget(name: "GhostWidgetTests", dependencies: ["Ukagaka_Ghost_Widget"], swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("MemberImportVisibility")])
    ]
)
EOF
    sed -i '' "s#ROOT/#$ROOT/#" "$pkg/Package.swift"
    if (cd "$pkg" && swift test --quiet ${TESTING_PLUGINS[@]+"${TESTING_PLUGINS[@]}"} > "$WORK/test.log" 2>&1); then
        grep -E "^✔ Test run" "$WORK/test.log" || echo "✔ tests passed"
    else
        echo "✘ tests failed:"
        grep -E "error:|✘|recorded an issue" "$WORK/test.log" | sed -e 's#^.*/Tests/#Tests/#' -e 's#^.*/Sources/[^/]*/#Sources/#' -e 's#__#/#g' | head -60
        status=1
    fi
fi
if [[ $MODE == all || $MODE == engines ]]; then
    # One test at a time across suites too: the engines keep global state, and suites run side by side crashed (SIGBUS)
    if swift test --no-parallel ${TESTING_PLUGINS[@]+"${TESTING_PLUGINS[@]}"} --package-path Packages/ShioriEngines --build-path "$ENGINES_BUILD" > "$WORK/engines.log" 2>&1; then
        grep -E "^✔ Test run" "$WORK/engines.log" | sed 's/^✔ /✔ engines: /' || echo "✔ engine tests passed"
    else
        echo "✘ engine tests failed:"
        grep -E "error:|✘|recorded an issue|signal" "$WORK/engines.log" | head -40
        status=1
    fi
fi
if [[ $MODE == all || $MODE == ios ]]; then
    XCODE=/Applications/Xcode.app/Contents/Developer
    if [[ ! -d $XCODE ]]; then
        [[ $MODE == ios ]] && { echo "✘ Xcode isn't installed"; status=1; }
    else
        export DEVELOPER_DIR=$XCODE   # whatever xcode-select points at (often the command line tools)
        IOS_BUILD="${TMPDIR:-/tmp}/ukagaka-check-xcode"
        # The first available iPhone simulator
        SIM=$(xcrun simctl list devices available | grep -m1 -E "^ +iPhone" | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
        if xcodebuild -project Ghost_Widget_Project.xcodeproj -scheme Ghost_Widget_Project -configuration Debug \
               -destination 'generic/platform=iOS Simulator' -derivedDataPath "$IOS_BUILD" CODE_SIGNING_ALLOWED=NO build \
               > "$WORK/ios-build.log" 2>&1; then
            echo "✔ iOS: app and widget build"
        else
            echo "✘ iOS build failed:"
            grep -E "error:" "$WORK/ios-build.log" | sed "s#$ROOT/##" | sort -u | head -40
            status=1
        fi
        if [[ -z $SIM ]]; then
            echo "✘ no iPhone simulator to run the tests on"; status=1
        elif xcodebuild -project Ghost_Widget_Project.xcodeproj -scheme GhostWidgetTests -destination "platform=iOS Simulator,id=$SIM" \
                 -derivedDataPath "$IOS_BUILD" CODE_SIGNING_ALLOWED=NO test > "$WORK/ios-test.log" 2>&1; then
            grep -E "^✔ Test run" "$WORK/ios-test.log" | sed 's/^✔ /✔ iOS simulator: /' || echo "✔ iOS simulator tests passed"
        else
            echo "✘ iOS simulator tests failed:"
            grep -E "error:|✘|recorded an issue" "$WORK/ios-test.log" | sed "s#$ROOT/##" | head -40
            status=1
        fi
    fi
fi
if [[ $MODE == ui || $MODE == device ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    SHOTS="${TMPDIR:-/tmp}/ukagaka-ui/$MODE"
    if [[ $MODE == device ]]; then
        # The first iPhone that's paired and reachable (plugged in, or on the same network)
        xcrun devicectl list devices -j "$WORK/devices.json" > /dev/null 2>&1
        UDID=$(python3 -c "
import json, sys
for d in json.load(open(sys.argv[1]))['result']['devices']:
    p = d.get('hardwareProperties', {})
    c = d.get('connectionProperties', {})
    if p.get('reality') == 'physical' and p.get('deviceType') == 'iPhone' and c.get('pairingState') == 'paired' \\
       and c.get('tunnelState') != 'unavailable' and d.get('deviceProperties', {}).get('bootState') == 'booted':
        print(p['udid']); break
" "$WORK/devices.json")
        [[ -z $UDID ]] && { echo "✘ no iPhone available (plugged in, unlocked and paired?)"; exit 1; }
        DEST="id=$UDID"; SIGNING=(-allowProvisioningUpdates)
    else
        SIM=$(xcrun simctl list devices available | grep -m1 -E "^ +iPhone" | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
        DEST="platform=iOS Simulator,id=$SIM"; SIGNING=(CODE_SIGN_IDENTITY=-)   # signed ad hoc, so the App Group exists
    fi
    if xcodebuild -project Ghost_Widget_Project.xcodeproj -scheme GhostUITests -destination "$DEST" "${SIGNING[@]}" \
           -derivedDataPath "${TMPDIR:-/tmp}/ukagaka-ui-build-$MODE" -resultBundlePath "$WORK/ui.xcresult" test > "$WORK/ui.log" 2>&1; then
        echo "✔ UI tests ($MODE): $(grep -cE "Test Case .* passed" "$WORK/ui.log") passed"
    else
        echo "✘ UI tests ($MODE) failed:"
        grep -E "error:|Test Case .* failed" "$WORK/ui.log" | sed "s#$ROOT/##" | head -30
        status=1
    fi
    # The screenshots, named by what they show
    rm -rf "$SHOTS" "$WORK/attachments"; mkdir -p "$SHOTS"
    if xcrun xcresulttool export attachments --path "$WORK/ui.xcresult" --output-path "$WORK/attachments" > /dev/null 2>&1; then
        python3 - "$WORK/attachments" "$SHOTS" <<'PY'
import json, os, re, shutil, sys
src, out = sys.argv[1:]
for test in json.load(open(os.path.join(src, "manifest.json"))):
    for a in test["attachments"]:
        name = a.get("suggestedHumanReadableName", "")
        if a["exportedFileName"].endswith(".png") and not name.startswith(("UI Snapshot", "Screen Recording")):
            shutil.copy(os.path.join(src, a["exportedFileName"]), os.path.join(out, re.sub(r"_\d+_[0-9A-F-]{36}", "", name)))
PY
        echo "  screenshots: $SHOTS"
    fi
fi
exit $status
