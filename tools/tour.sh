#!/bin/zsh
# Records the scripted tour of AfterlifeLocal on a simulator you've already booted.
# Usage: SIMULATOR_UDID=<id> tools/tour.sh <testActivities|testAttention> <file.mp4>
# Build first with: tools/build.sh AfterlifeLocal build-for-testing
set -u
cd "$(dirname "$0")/.."
: ${SIMULATOR_UDID:?Set SIMULATOR_UDID to a booted simulator}
rm -f "$2"
xcrun simctl io "$SIMULATOR_UDID" recordVideo --codec h264 --force "$2" &
recorder=$!
TEST_RUNNER_AFTERLIFE_TOUR=1 xcodebuild test-without-building -project Afterlife.xcodeproj -scheme AfterlifeLocal -derivedDataPath .build/verification/DerivedData \
    -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" -only-testing:"AfterlifeUITests/Tour/$1" 2>&1 | grep -E "error: -|^Test Case.*(passed|failed)|skipped"
kill -INT $recorder
wait $recorder
