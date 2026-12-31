#!/bin/zsh
# Usage: SIMULATOR_UDID=… tools/shot.sh <name> [tab] [fixture] — captures one screen with fictional data only.
cd "$(dirname "$0")/.."
app=$(plutil -extract CFBundleIdentifier raw .build/verification/DerivedData/Build/Products/Debug-iphonesimulator/AfterlifeLocal.app/Info.plist)
name=$1; tab=${2:-today}; fixture=${3:-sample}; out=.build/shots; mkdir -p $out
SIMCTL_CHILD_AFTERLIFE_TEST_STORE=shots-$fixture SIMCTL_CHILD_AFTERLIFE_FIXTURE=$fixture SIMCTL_CHILD_AFTERLIFE_TAB=$tab ${=EXTRA_ENV:+env $EXTRA_ENV} \
  xcrun simctl launch --terminate-running-process $SIMULATOR_UDID $app >/dev/null
sleep ${WAIT:-2.5}
xcrun simctl io $SIMULATOR_UDID screenshot $out/$name.png >/dev/null 2>&1 && sips -Z 1000 $out/$name.png --out $out/$name-s.png >/dev/null
