#!/bin/bash
# line QA in the real game, all parts one after the other: qa_chain.sh <run>
cd /d/ClaudeProjects/zone-racemod; PY=map_kowloon/.venv/Scripts/python.exe; R=$1
$PY tools/qa_line_run.py --run $R --mode built --timeout 400 --budget 340 2>&1 | tail -3
$PY tools/qa_line_run.py --run ${R}_mirror --mode built --mirror --timeout 400 --budget 340 2>&1 | tail -3
$PY tools/qa_line_run.py --run $R --mode beginner --timeout 590 2>&1 | tail -3
for r in "0 70" "70 141"; do set -- $r; $PY tools/qa_line_run.py --run $R --mode ai --from $1 --to $2 --timeout 598 --budget 540 2>&1 | tail -4; done
echo CHAIN DONE
