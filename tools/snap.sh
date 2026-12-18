#!/bin/zsh
# Snapshots of the window and every Settings tab in light and dark, with fixed sample apps.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=window,settings tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
set -u
app=~/Applications/MacMon.app/Contents/MacOS/MacMon
shots=/tmp/MacMon-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.fre.macmon.savedState
rm -rf $shots
APP_SEED=1 APP_SNAPSHOT=$shots $app "$@"
