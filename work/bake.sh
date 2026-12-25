cd /d/ClaudeProjects/zone-racemod; PY=map_kowloon/.venv/Scripts/python.exe
bash tools/go.sh 2>&1 | tail -2
$PY tools/qa_line_run.py --run lines --mode lines --script test/bake_lines.gd --timeout 400 2>&1 | tail -2; cat test/line_qa/lines/done_lines.json; echo
bash tools/go.sh 2>&1 | tail -2
