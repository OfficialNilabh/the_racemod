"""Racing-line QA round 3 (2026-12-21): how steep the line climbs / dives, on any run's dumps (r2 and r3 alike).
  python tools/qa_line_climb.py <run> [--src tracks ai beginner]
Per line: slope over 0.5 L of line, away from asked loops / split-S / orbits (+-3 L of the element). Metres of line
steeper than 35 / 45 / 55 / 70 deg, split into 'near' (within 1.5 L of a gate crossing) and 'away'. Also the slope
change (vertical kink) > 40 deg within 0.3 L. Writes <run>/climb.json + climb.txt.
"""
import argparse, glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_metrics as M
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'


def one(d):
    if not d.get('lap') or len(d['lap']) < 4:
        return None
    P = np.array(d['lap'], float)
    L = max(float(d['hint']), 0.6)
    ds = 0.03 * L
    Q, s = M.resample(P, ds)
    lap = s[-1]
    k = max(int(round(0.25 * L / ds)), 2)
    n = len(Q)
    idx = np.arange(n)
    A = Q[np.clip(idx - k, 0, n - 1)]; B = Q[np.clip(idx + k, 0, n - 1)]
    dy = B[:, 1] - A[:, 1]; dh = np.linalg.norm((B - A)[:, [0, 2]], axis=1)
    ang = np.degrees(np.arctan2(dy, np.maximum(dh, 1e-6)))
    skip = np.zeros(n, bool)
    node_s = d.get('node_s', [])
    for j, nd in enumerate(d['nodes']):
        if nd.get('loop_over') or nd.get('split_s') or nd.get('orbit'):
            if j < len(node_s) and node_s[j] is not None and node_s[j] >= 0:
                sj = node_s[j]
                for off in (-lap, 0, lap):
                    skip |= np.abs(s - (sj + off)) < 3 * L
    gs = np.array(d.get('gate_s', []), float)
    near = np.zeros(n, bool)
    for g in gs:
        for off in (-lap, 0, lap):
            near |= np.abs(s - (g + off)) < 1.5 * L
    out = {}
    a = np.abs(ang)
    for th in (35, 45, 55, 70):
        m = (a > th) & ~skip
        out['near_%d' % th] = round(float(ds * (m & near).sum()), 2)
        out['away_%d' % th] = round(float(ds * (m & ~near).sum()), 2)
    # vertical kink: slope change over 0.3 L
    k2 = max(int(round(0.15 * L / ds)), 1)
    dang = np.abs(ang[np.clip(idx + k2, 0, n - 1)] - ang[np.clip(idx - k2, 0, n - 1)])
    vk = (dang > 40) & ~skip
    ev = M.events(vk, s, dang)
    out['vkink'] = len(ev)
    out['max_away'] = round(float(a[~skip & ~near].max()) if (~skip & ~near).any() else 0.0, 1)
    out['max_near'] = round(float(a[~skip & near].max()) if (~skip & near).any() else 0.0, 1)
    w = int(np.argmax(np.where(skip, 0, a)))
    out['worst'] = [round(float(a[w]), 1), round(float(s[w]), 1), [round(float(x), 2) for x in Q[w]]]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--src', nargs='+', default=['tracks', 'ai', 'beginner'])
    a = ap.parse_args()
    base = ROOT + a.run + '/'
    res = {}
    txt = []
    for src in a.src:
        per = {}
        for f in sorted(glob.glob(base + src + '/*.json')):
            d = json.load(open(f))
            if src == 'ai' and not str(d.get('line_from', '')).startswith('ai'):
                continue
            r = one(d)
            if r:
                per[os.path.basename(f)[:-5]] = r
        res[src] = per
        keys = ['near_35', 'away_35', 'near_45', 'away_45', 'near_55', 'away_55', 'near_70', 'away_70']
        txt.append('== %s (%d lines)' % (src, len(per)))
        txt.append('  ' + '  '.join('%s %.1f m/%d' % (k, sum(r[k] for r in per.values()), sum(1 for r in per.values() if r[k] > 0)) for k in keys))
        txt.append('  vertical kinks (slope change > 40 deg in 0.3 L): %d on %d lines' % (sum(r['vkink'] for r in per.values()), sum(1 for r in per.values() if r['vkink'])))
        for nm, r in sorted(per.items(), key=lambda t: -t[1]['worst'][0])[:10]:
            txt.append('  %-48s worst %.0f deg at s=%.1f %s  away>45 %.1f m near>55 %.1f m vk %d' % (nm, r['worst'][0], r['worst'][1], r['worst'][2], r['away_45'], r['near_55'], r['vkink']))
    json.dump(res, open(base + 'climb.json', 'w'), indent=1)
    open(base + 'climb.txt', 'w').write('\n'.join(txt))
    print('\n'.join(txt))


if __name__ == '__main__':
    main()
