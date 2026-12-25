"""Line QA b10 (builder fork, 2026-12-22): from test/line_qa/<run>/respawn/*.json (probe_respawn_follow.gd) lists every
scenario where the game's own gate count ran ahead of the line's planned crossings (the respawn report's "GAME COUNTED
A GATE EARLY"), with the frames around it. Needs no tracks/ dump.   python tools/b10_respawn_desync.py <run>
"""
import glob, json, os, sys

run = sys.argv[1]
base = 'D:/ClaudeProjects/zone-racemod/test/line_qa/%s/respawn/' % run
total = 0
for f in sorted(glob.glob(base + '*.json')):
    d = json.load(open(f))
    tgt = d['tgt']; n = len(d['gate_s'])
    line = []
    for sc in d['scen']:
        desync = None
        for i, row in enumerate(sc['trace']):
            st, nxt, started = row[0], row[3], row[4]
            if started:
                want = next((k for k in range(1, len(tgt)) if tgt[k] > st + 1e-3), len(tgt) - 1) % n
                if int(nxt) != want and abs(st - tgt[0]) > 0.5:
                    desync = (round(st, 1), int(nxt), want)
                    break
        line.append('%s%s' % (sc['kind'], ' EARLY at s %.1f (game next %d, line %d)' % desync if desync else ' ok'))
        total += 1 if desync else 0
    print('%-40s %s' % (d['id'], ' | '.join(line)))
print('early counts:', total)
