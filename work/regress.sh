#!/bin/bash
# both zips as a fresh install, then the wider checks in the game
cd /d/ClaudeProjects/zone-racemod; P=map_kowloon/.venv/Scripts/python.exe
echo "##### zip with the mod"; $P tools/install_test.py 2>&1 | tail -8
echo "##### zip for the game without the mod"; $P tools/install_test.py --vanilla 2>&1 | tail -3; grep "FAIL\|DONE" test/line_qa/install_vanilla/log_vanilla.txt
q() { echo "##### $1"; $P tools/qa_line_run.py --run reg_$1 --mode $2 --script test/$1.gd --timeout ${3:-560} "${@:4}" 2>&1 | grep -v "^exit=0\|^{}" | tail -4; cat test/line_qa/reg_$1/log*.txt 2>/dev/null | grep "FAIL\|DONE\|failed\|failures" | tail -8; }
q probe_openings openings
q probe_evening evening
q probe_boards boards
q probe_editor_map editor
q probe_laps laps
q probe_transition trans 900
