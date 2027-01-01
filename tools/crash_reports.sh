#!/bin/zsh
# Usage: tools/crash_reports.sh <file touched before the run>
# Fails if the app crashed since then. A test can pass although it did, for example just after the app goes to the background.
sleep 20 # iOS takes a while to write a report.
found=$(find ~/Library/Logs/DiagnosticReports -name "Afterlife*.ips" -newer "$1" 2>/dev/null)
[[ -z $found ]] && exit 0
echo "PROBLEM: the app crashed. Reports:"; echo "$found"; exit 1
