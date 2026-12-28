#!/bin/bash
# Real test: full screen, Spotify playing quietly, screen recorded. Puts Spotify back as it was.
# Usage: ./try.sh <output folder> [seconds] [start second]
out="$1"; secs="${2:-20}"; at="$3"; mkdir -p "$out"; rm -f "$out/probe.txt" "$out/screen.mov"
sp() { osascript -e "tell application \"Spotify\" to $1"; }
[[ "$(sp 'player state as string')" == playing ]] && { echo "Spotify is in use, not touching it"; exit 1; }
vol=$(sp 'sound volume'); pos=$(sp 'player position' | tr , .)
restore() { sp pause; sp "set player position to $pos"; sp "set sound volume to $vol"; }
trap restore EXIT
osascript -e 'quit app id "local.afterglow.app"'; sleep 0.7
sp "set sound volume to 12"; sp play
[[ -n "$at" ]] && sp "set player position to $at"
open "$(dirname "$0")/build/Afterglow.app" --args --probe "$out/probe.txt" --fullscreen --seconds "$secs" $EXTRA
sleep 7; screencapture -v -V "${REC:-6}" -x "$out/screen.mov" >/dev/null 2>&1
for i in $(seq "$secs"); do [[ -f "$out/probe.txt" ]] && break; sleep 0.5; done
cat "$out/probe.txt"
python3 "$(dirname "$0")/Tests/screen.py" "$out/screen.mov"
