#!/bin/zsh
# Runs the in-app self-test on this Mac's live processes. Exit code 0 when every check passed.
# Launches through LaunchServices (open): see tools/snap.sh.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.fre.macmon.savedState
log=/tmp/MacMon-selftest.log
: > $log
open -n -W --stdout $log --stderr $log ~/Applications/MacMon.app --args --selftest
cat $log
grep -q "^SELFTEST PASS" $log
