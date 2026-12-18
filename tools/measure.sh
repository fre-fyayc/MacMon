#!/bin/zsh
# MacMon's own cost, the low-resource goal in docs/BRIEF.md.
# Measures CPU time and memory footprint over 60 s with the window open,
# then with the window closed (menu bar only). Quits MacMon between runs.
# Targets (docs/STORIES.md S-001, S-007): window open under 1 % CPU,
# menu bar only 0.0–0.2 % CPU.
set -u
app=~/Applications/MacMon.app
secs=${1:-60}
seconds() { echo $1 | awk -F: '{ if (NF==3) print $1*3600+$2*60+$3; else print $1*60+$2 }'; }
run() {
  osascript -e 'quit app "MacMon"' 2>/dev/null; sleep 2
  open "$@" $app; sleep 10
  local pid=$(pgrep -x MacMon)
  local t0=$(seconds $(ps -o cputime= -p $pid)); sleep $secs
  local t1=$(seconds $(ps -o cputime= -p $pid))
  local mem=$(footprint $pid 2>/dev/null | grep -m1 -o 'Footprint: [0-9]* MB')
  printf "%-14s CPU %.2f %%   %s\n" "$label" $(( (t1 - t0) * 100.0 / secs )) "$mem"
}
label="window open";   run
label="menu bar only"; run --env APP_CLOSE_WINDOW=1
osascript -e 'quit app "MacMon"' 2>/dev/null
