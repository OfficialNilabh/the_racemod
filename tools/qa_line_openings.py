"""Line QA r4: where a line runs through or skims (within SKIM x L, 0.3 m for a 5 inch, drone radius counted) the
opening of a gate it is not crossing there - e.g. an orbit laid against a row of gates.
  python tools/qa_line_openings.py <run> [--src tracks] [--only text]
Per line: events [gate slot, kind, min |z| m, s]. kind 'through' = crosses the plane inside the opening away from that
gate's own crossings (gate_s), 'skim' = comes within SKIM of the plane inside the opening without crossing."""
import argparse, glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_metrics as M
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'


def check(d):
    P = np.array(d['lap'], float); S = M.arc(P); lap = S[-1]; L = max(float(d['hint']), 0.6)
    skim = min(max(L * 0.1, 0.08), 0.3)
    cps = [n for n in d['nodes'] if n.get('type') == 'cp' and n.get('xf') and n.get('size')]
    gs = list(d.get('gate_s', []))
    out = []
    for gi, n in enumerate(cps):
        o = np.array(n['xf']['o']); ax = np.array(n['xf']['x']); ay = np.array(n['xf']['y']); az = np.array(n['xf']['z'])
        hw, hh = n['size'][0] / 2, n['size'][1] / 2
        Q = P - o
        x, y, z = Q @ ax, Q @ ay, Q @ az
        inside = (np.abs(x) <= hw + 0.1) & (np.abs(y) <= hh + 0.1)
        # own crossings: every gate_s of a node at the same place (a gate flown twice)
        own = [gs[k] for k, m in enumerate(cps) if k < len(gs) and np.linalg.norm(np.array(m['xf']['o']) - o) < 0.05]
        near_own = np.zeros(len(P), bool)
        for g in own:
            dd = np.abs(((S - g + lap / 2) % lap) - lap / 2)
            near_own |= dd < max(0.35 * L, 0.3) + 0.2
        cross = np.zeros(len(P), bool)
        cross[:-1] = (np.sign(z[:-1]) != np.sign(z[1:])) & inside[:-1] & inside[1:]
        for i in np.where(cross & ~near_own)[0]:
            out.append([int(n.get('slot', gi)), 'through', 0.0, round(float(S[i]), 1)])
        sk = inside & (np.abs(z) < skim) & ~near_own
        # drop points next to an unexpected crossing (already reported)
        idx = np.where(sk)[0]
        if len(idx):
            runs = np.split(idx, np.where(np.diff(idx) > 1)[0] + 1)
            for r in runs:
                if cross[max(r[0] - 3, 0):r[-1] + 3].any():
                    continue
                k = r[np.argmin(np.abs(z[r]))]
                out.append([int(n.get('slot', gi)), 'skim', round(float(abs(z[k])), 3), round(float(S[k]), 1)])
    return out


if __name__ == '__main__':
    ap = argparse.ArgumentParser(); ap.add_argument('run'); ap.add_argument('--src', default='tracks'); ap.add_argument('--only', default='')
    a = ap.parse_args()
    tot = {'through': 0, 'skim': 0}; lines = 0
    for f in sorted(glob.glob(ROOT + a.run + '/' + a.src + '/*.json')):
        if a.only not in f:
            continue
        d = json.load(open(f))
        if not d.get('lap'):
            continue
        ev = check(d)
        if ev:
            lines += 1
            for e in ev:
                tot[e[1]] += 1
            print('%-50s %s' % (os.path.basename(f)[:-5], ev[:6]))
    print('totals', tot, 'lines', lines)
