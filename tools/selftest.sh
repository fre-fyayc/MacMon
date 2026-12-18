#!/bin/zsh
# Runs the in-app self-test on this Mac's live processes. Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.fre.macmon.savedState
~/Applications/MacMon.app/Contents/MacOS/MacMon --selftest
