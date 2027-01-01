#!/bin/zsh
# Usage: SIMULATOR_UDID=<udid> tools/test_release.sh [scheme]
# Runs the unit tests against the optimized app, the kind that goes on a phone. The usual tests run the
# Debug build, which hid a crash at launch that only the optimized build had.
cd "$(dirname "$0")/.."
scheme=${1:-AfterlifeLocal}; [[ $scheme == AfterlifeConnected ]] && tests=AfterlifeConnectedTests || tests=AfterlifeTests
out=.build/verification; data=$out/ReleaseTests-$scheme; log=$out/$scheme-release-tests.log; mkdir -p $out; touch $out/.release-started
args=(-project Afterlife.xcodeproj -scheme $scheme -configuration Release -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" -derivedDataPath $data ONLY_ACTIVE_ARCH=YES ENABLE_TESTABILITY=YES)
xcodebuild build-for-testing $args > $log 2>&1 && xcodebuild test-without-building $args -only-testing:$tests >> $log 2>&1
code=$?
grep -E "error: |✘|Fatal error|Restarting after unexpected exit|Test run with|BUILD (FAILED|SUCCEEDED)" $log | grep -v "CoreData: error" | cut -c1-200 | sort -u
grep -qE "Fatal error|Restarting after unexpected exit" $log && code=1
tools/crash_reports.sh $out/.release-started || code=1
rm -r $data
exit $code
