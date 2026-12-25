"""Line QA r5: report of test/line_qa/<run>/gatewait/*.json (probe_gatewait.gd): per track and scenario, gates lost
(not counted by the game's own triggers) in b11 vs noWait (the wait rule forced off), early counts, and for the G
scenario whether G put the drone past the next gate's crossing (G spot) or the gate was lost while a checkpoint waited.
  python tools/qa_line_gatewait_report.py <run>
"""
import glob, json, sys
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
run = sys.argv[1]
sub = sys.argv[2] if len(sys.argv) > 2 else 'gatewait'  # QA r5: gatewait2 (G0/G25/T)
tot = {}
for f in sorted(glob.glob(ROOT + run + '/' + sub + '/*.json')):
    d = json.load(open(f))
    rows = {}
    for sc in d['scen']:
        key = (sc['kind'], sc['mode'])
        early = [c for c in sc['counts'] if len(c) >= 5 and c[4] == 'EARLY']
        gpast = [c for c in sc['counts'] if len(c) >= 5 and c[4] == 'G past next gate']
        lost = [(x['gate'], bool(x['waiting'])) for x in sc['lost']]
        rows[key] = (lost, early, gpast)
        t = tot.setdefault(key, [0, 0, 0, 0])
        t[0] += len(lost); t[1] += sum(1 for g, w in lost if w); t[2] += len(early); t[3] += len(gpast)
    line = d['id'][8:]
    for kind in ['lap', 'fast', 'G', 'R', 'G0', 'G25', 'T']:
        a = rows.get((kind, 'b11')); b = rows.get((kind, 'noWait'))
        if not a:
            continue
        la = set(g for g, w in a[0]); lb = set(g for g, w in b[0]) if b else set()
        only = sorted(la - lb)
        if a[0] or a[1] or (b and (b[0] or b[1])):
            print('%-34s %-4s b11 lost %-22s noWait lost %-22s only-b11 %-10s early b11/noWait %d/%d  G-past %d' % (
                line, kind, str(sorted(la)), str(sorted(lb)), str(only), len(a[1]), len(b[1]) if b else -1, len(a[2])))
print('TOTALS (lost, lost while some checkpoint waited, early, G-past):')
for k in sorted(tot):
    print('  %-14s %s' % ('/'.join(k), tot[k]))
