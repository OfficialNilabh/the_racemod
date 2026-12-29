#!/bin/bash
# compile check, pack, install (game closed)
#   go.sh        only the small update pack (what changed since the released big pack, tools/build_update.py)
#   go.sh full   the big pack anew: a new full release, everybody downloads 1 GB again
cd /d/ClaudeProjects/zone-racemod
cp godot/racemod/*.gd godot/racemod/*.gdshader test/checkproj/racemod/
r=$("$(ls /e/Godot_v4.7.2-stable_win64.exe/*console.exe)" --headless --path test/checkproj --script res://tests/compile_check.gd 2>&1 | grep -v "^Godot\|^$"); echo "$r"
echo "$r" | grep -q "0 failing" || exit 1
PY=map_kowloon/.venv/Scripts/python.exe
if [ "$1" = full ]; then $PY tools/build_pck.py | tail -1 && $PY tools/build_update.py --base; else $PY tools/build_update.py | tail -1; fi || exit 1
powershell -ExecutionPolicy Bypass -File tools/install.ps1 -Action install
