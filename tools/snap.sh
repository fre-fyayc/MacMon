#!/bin/zsh
# Snapshots of the window, the menu bar label, and every Settings tab in light and dark, with fixed sample apps.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=window,settings tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
# Launches through LaunchServices (open), not the binary: started straight
# from a sandboxed shell, the app gets no window server connection and no window.
set -u
app=~/Applications/MacMon.app
shots=/tmp/MacMon-shots
log=/tmp/MacMon-snap.log
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.fre.macmon.savedState
rm -rf $shots
: > $log
env=(--env APP_SEED=1 --env APP_SNAPSHOT=$shots)
[[ -n "${APP_SNAPSHOT_PAGES:-}" ]] && env+=(--env "APP_SNAPSHOT_PAGES=$APP_SNAPSHOT_PAGES")
[[ -n "${APP_ACCENT:-}" ]] && env+=(--env "APP_ACCENT=$APP_ACCENT")
open -n -W --stdout $log --stderr $log $env $app --args "$@"
cat $log
