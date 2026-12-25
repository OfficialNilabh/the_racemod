#!/bin/bash
# compile check, pack, install (game closed)
cd /d/ClaudeProjects/zone-racemod
cp godot/racemod/*.gd godot/racemod/*.gdshader test/checkproj/racemod/
r=$("$(ls /e/Godot_v4.7.2-stable_win64.exe/*console.exe)" --headless --path test/checkproj --script res://tests/compile_check.gd 2>&1 | grep -v "^Godot\|^$"); echo "$r"
echo "$r" | grep -q "0 failing" || exit 1
map_kowloon/.venv/Scripts/python.exe tools/build_pck.py | tail -1 && powershell -ExecutionPolicy Bypass -File tools/install.ps1 -Action install
