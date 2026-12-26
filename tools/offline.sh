#!/bin/bash
# offline test: offline.sh orbit_test.gd
cd /d/ClaudeProjects/zone-racemod; cp godot/racemod/*.gd godot/racemod/*.gdshader test/ai/*.gd test/checkproj/racemod/
timeout 200 "$(ls /e/Godot_v4.7.2-stable_win64.exe/*console.exe)" --headless --path test/checkproj --script res://tests/$1 2>&1 | grep -v "^Godot\|^$"
