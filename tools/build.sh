#!/bin/zsh
# Usage: tools/build.sh <scheme> [build|test] [extra xcodebuild arguments]
# Set SIMULATOR_UDID to choose a simulator. Logs and results stay in .build/verification.
set -o pipefail
cd "$(dirname "$0")/.."
# A crashed test host restarts quietly and can still end in "passed", so look for it by name.
crash_check() { grep -hE "Restarting after unexpected exit|BUG IN CLIENT" "$@" | cut -c1-160 | sort -u | sed 's/^/PROBLEM: /'; ! grep -qE "Restarting after unexpected exit|BUG IN CLIENT" "$@"; }
# SwiftUI animates on a background thread. This spelling compiles, then crashes there. Use a nonisolated animatableData instead.
if grep -rnE "@preconcurrency +Animatable" Afterlife Shared Targets Extensions --include="*.swift"; then echo "PROBLEM: these would crash while animating"; exit 1; fi
scheme=${1:-AfterlifeLocal}; action=${2:-build}; shift 2 2>/dev/null
out=.build/verification; mkdir -p $out
log=$out/$scheme-$action.log
args=(-project Afterlife.xcodeproj -scheme $scheme -derivedDataPath $out/DerivedData)
[[ $action == test ]] && args+=(-resultBundlePath "$out/$scheme-$(date +%s).xcresult")
touch $out/.started
xcodebuild $args -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" $action "$@" > $log 2>&1
code=$?
grep -E "error:|warning: |\*\* |✘|Test run with|Executed [0-9]+ test|failed \(" $log | grep -v "appintentsmetadataprocessor" | sort -u | head -${LINES_MAX:-60}
crash_check $log || code=1
[[ $action == build* ]] || tools/crash_reports.sh $out/.started || code=1
exit $code
