#!/bin/zsh
# Usage: tools/check_release.sh <path to a Release .app>
# Looks inside a finished Release app for things that must not ship. Exits 1 if it finds any.
app=$1; bad=0
[[ -d $app ]] || { echo "No app at $app"; exit 1; }
binaries=($app/${app:t:r}); for extra in $app/{PlugIns,Extensions}/*.appex(N); do binaries+=($extra/${extra:t:r}); done
for file in $binaries; do
  text=$(strings - $file)
  hooks=$(print -r -- "$text" | grep -c "AFTERLIFE_")
  web=$(print -r -- "$text" | grep -cE "^https?://")
  net=$(xcrun nm -u $file 2>/dev/null | grep -cE "NSURLSession|NSURLConnection|_nw_connection|CFSocketCreate|WKWebView")
  outside=$(otool -L $file | tail -n +2 | grep -vcE "^\s+(/usr/lib/|/System/Library/)")
  echo "${file:t}: test hooks $hooks, web addresses $web, network classes $net, bundled libraries $outside"
  (( hooks + web + net + outside )) && bad=1
done
for bundle in $app $app/{PlugIns,Extensions}/*.appex(N); do [[ -f $bundle/PrivacyInfo.xcprivacy ]] || { echo "No privacy manifest in ${bundle:t}"; bad=1; }; done
exit $bad
