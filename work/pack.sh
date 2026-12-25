#!/bin/bash
# after a new bake: import, relink, compile check, pack (nothing is installed)
cd /d/ClaudeProjects/zone-racemod
map_kowloon/.venv/Scripts/python.exe tools/board_assets.py > /dev/null
map_kowloon/.venv/Scripts/python.exe tools/stale_scenes.py
/e/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe --headless --path godot --import > work/import.log 2>&1
grep -i -E "error|fail" work/import.log | head
map_kowloon/.venv/Scripts/python.exe tools/relink_scenes.py | tail -1
map_kowloon/.venv/Scripts/python.exe tools/gate_mips.py | tail -2
bash tools/offline.sh compile_check.gd | tail -4
map_kowloon/.venv/Scripts/python.exe tools/build_pck.py | tail -1
