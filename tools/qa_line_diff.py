"""Line QA r4 helper: per-line flaw diff between two scored runs (summary.json of qa_line_metrics.py).
  python tools/qa_line_diff.py <runA> <runB> [--src tracks] [--kinds kink zigzag ...]"""
import argparse, json
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
ap = argparse.ArgumentParser(); ap.add_argument('a'); ap.add_argument('b'); ap.add_argument('--src', default='tracks')
ap.add_argument('--kinds', nargs='*', default=None)
x = ap.parse_args()
A = json.load(open(ROOT + x.a + '/summary.json'))['lines']; B = json.load(open(ROOT + x.b + '/summary.json'))['lines']
tot = {}
for k in sorted(set(A) | set(B)):
    if not k.startswith(x.src + '/'):
        continue
    fa = A.get(k, {}).get('flaws', {}); fb = B.get(k, {}).get('flaws', {})
    ch = []
    for kind in sorted(set(fa) | set(fb)):
        if x.kinds and kind not in x.kinds:
            continue
        ca = fa.get(kind, {}).get('count', 0); cb = fb.get(kind, {}).get('count', 0)
        t = tot.setdefault(kind, [0, 0]); t[0] += ca; t[1] += cb
        if ca != cb:
            ch.append('%s %d->%d' % (kind, ca, cb))
    sa = A.get(k, {}).get('score'); sb = B.get(k, {}).get('score')
    if ch or sa != sb:
        print('%-55s %5s -> %5s  %s' % (k.split('/', 1)[1], sa, sb, ', '.join(ch)))
print('totals:', ', '.join('%s %d->%d' % (k, v[0], v[1]) for k, v in sorted(tot.items())))
