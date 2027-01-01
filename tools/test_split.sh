#!/bin/zsh
# Usage: tools/test_split.sh <scheme> "<udid>=<Target/Suite[/test]>[,…]" …
# Runs already-built tests at the same time, one group per simulator. Build first with build-for-testing.
cd "$(dirname "$0")/.."
# A crashed test host restarts quietly and can still end in "passed", so look for it by name.
crash_check() { grep -hE "Restarting after unexpected exit|BUG IN CLIENT" "$@" | cut -c1-160 | sort -u | sed 's/^/PROBLEM: /'; ! grep -qE "Restarting after unexpected exit|BUG IN CLIENT" "$@"; }
scheme=$1; shift; out=.build/verification; stamp=$(date +%s); index=0; pids=()
touch $out/.started
for group in "$@"; do
  index=$((index + 1)); udid=${group%%=*}; only=()
  for item in ${(s:,:)${group#*=}}; do only+=("-only-testing:$item"); done
  xcodebuild test-without-building -project Afterlife.xcodeproj -scheme $scheme -derivedDataPath $out/DerivedData -destination "platform=iOS Simulator,id=$udid" \
    -resultBundlePath $out/$scheme-split$index-$stamp.xcresult $only > $out/$scheme-split$index-$stamp.log 2>&1 &
  pids+=($!)
  ln -sf $scheme-split$index-$stamp.log $out/$scheme-split$index.log
done
code=0; for pid in $pids; do wait $pid || code=1; done
for i in {1..$index}; do echo "== group $i"; grep -E "error: -|^Test Case.*(passed|failed)|^✘|Test run with" $out/$scheme-split$i-$stamp.log | cut -c1-300 | sort -u; done
for i in {1..$index}; do crash_check $out/$scheme-split$i-$stamp.log || code=1; done
tools/crash_reports.sh $out/.started || code=1
exit $code
