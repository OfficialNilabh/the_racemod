"""Two line-QA runs against each other, track by track: qa_line_versus.py <before> <after> [src: tracks|ai|beginner]
What a new map can cause is listed in full (map, ground, roof), then every line that got worse."""
import json, sys
R = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
src = sys.argv[3] if len(sys.argv) > 3 else 'tracks'
A, B = ({k: v for k, v in json.load(open(R + r + '/summary.json'))['lines'].items() if k.startswith(src + '/')} for r in sys.argv[1:3])
BAD = ('through_map', 'runup_through_map', 'underground', 'ceiling', 'runup_underground', 'gate_missed', 'order', 'through_structure', 'runup_through_structure', 'too_low')
T, U, worse = {}, {}, []
for i, r in B.items():
    fa = {k: v['count'] for k, v in A[i]['flaws'].items()} if i in A else {}; fb = {k: v['count'] for k, v in r['flaws'].items()}
    for D, f in ((T, fa), (U, fb)):
        for k, n in f.items(): D[k] = D.get(k, 0) + n
    for k in BAD:
        if k in r['flaws']: print('!! %-46s %-8s %-18s was %d now %d  %s' % (i.split('/')[1], r['zone'], k, fa.get(k, 0), fb[k], '; '.join('%s at %s' % (e['text'], e['at']) for e in r['flaws'][k]['events'][:3])))
    if i in A and r['score'] < A[i]['score'] - 2: worse.append((r['score'] - A[i]['score'], i.split('/')[1], r['zone'], {k: (fa.get(k, 0), fb[k]) for k in fb if fb[k] > fa.get(k, 0)}))
print('kind                     before after'); [print('  %-24s %4d %4d' % (k, T.get(k, 0), U.get(k, 0))) for k in sorted(set(T) | set(U), key=lambda k: -U.get(k, 0))]
m = lambda D: sum(v['score'] for v in D.values()) / max(len(D), 1)
print('lines %d %d, mean score %.1f -> %.1f' % (len(A), len(B), m(A), m(B))); [print('worse %.1f %s (%s) %s' % w) for w in sorted(worse, key=lambda w: w[0])[:40]]
