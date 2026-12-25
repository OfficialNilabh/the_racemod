"""Line QA r4 (QA agent 2026-12-22): more pilot behaviour for the race view's highlight, replayed with the r3 tracker
('trk', as in qa_line_follow_stress.py) and the r4 tracker ('cur', tools/qa_line_tracker.py = guide._follow) on any
run's dumps, so r3 and r4 lines are judged on the same flights.

  python tools/qa_line_follow_r4.py <run> [--src tracks] [--only text] [--out suffix]

Scenarios (whole lap unless said; one tracker call per simulated 60 fps frame):
  wide_out  every turn flown wider (outward, never back along the line): up to 1.5 L at turns of 90 deg or more over
            +-1 L, faded out within 0.5-2 L of each gate. 8 L/s.
  cut       corners cut: the line averaged over +-1.5 L (a pilot's lookahead). 8 L/s.
  fast      12 L/s, weaving +-0.3 L every 3.1 L and bobbing +-0.15 L (faded at gates).
  gfrac     G at 10/30/50/70/90 % of every stretch > 4 L, then on from the gate (one flight per fraction).
  goff      halfway along each stretch > 4 L the drone drifts 2 L off sideways (crash spot), then G, then on.
Measures per scenario: hidden m (window start > max(1.5 L, 2 m) ahead of the drone's true place), lag m (start more
than that BEHIND the drone while the drone is within 0.5 L of the line), and jumps (frames where the window start moves
back by more than max(0.5 L, 1 m) while the drone flies on, i.e. visible flicker / pumping).
Writes <run>/follow_r4<suffix>.json + .txt.
"""
import argparse, glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_metrics as M
from qa_line_extra import at_s
from qa_line_tracker import Tracker
import qa_line_follow_stress as FS

ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
ALGOS = ('trk', 'cur')


def make(P, S, lap, G, hint, algo):
    return FS.Sim(P, S, lap, G, hint, algo)


def turn_at(P, S, lap, s, L):
    a = at_s(P, S, s % lap) - at_s(P, S, (s - L) % lap)
    b = at_s(P, S, (s + L) % lap) - at_s(P, S, s % lap)
    u = np.array([a[0], a[2]]); v = np.array([b[0], b[2]])
    if np.linalg.norm(u) < 1e-4 or np.linalg.norm(v) < 1e-4:
        return 0.0
    cr = u[0] * v[1] - u[1] * v[0]
    return float(np.degrees(np.arctan2(cr, u @ v)))


def fade(G, lap, s, L):
    d = min(abs(((s - g) + lap * 0.5) % lap - lap * 0.5) for g in G)
    return float(np.clip((d - 0.5 * L) / (1.5 * L), 0.0, 1.0))


def next_gate(G, lap, sl):
    aheads = [((g - sl) % lap) for g in G]
    cand = [(x, gj) for gj, x in enumerate(aheads) if x > 1e-4]
    return min(cand)[1] if cand else 0


def run_line(d):
    if not d.get('lap') or len(d['lap']) < 4 or len(d.get('gate_s', [])) < 2:
        return None
    P = np.array(d['lap'], float); S = M.arc(P); lap = float(S[-1])
    G = [float(g) for g in d['gate_s']]
    hint = float(d['hint']); L = max(hint, 0.6)
    thr = max(1.5 * L, 2.0)
    jump_thr = max(0.5 * L, 1.0)
    out = {}
    side = lambda s: FS.side(P, S, s % lap, lap)

    def err(f, s):
        return ((f - s + lap * 0.5) % lap) - lap * 0.5

    def lap_flight(sim, step, posfn, near_fn=None):
        res = {'hidden': 0.0, 'lag': 0.0, 'jumps': 0, 'worst': [0.0, 0.0]}
        prev_f = None
        for k in range(int(lap / step)):
            s = G[0] + 0.05 + k * step
            sl = s % lap
            p = posfn(s)
            f = sim.step(p, next_gate(G, lap, sl))
            e = err(f, sl)
            if e > thr:
                res['hidden'] += step
                if e > res['worst'][0]:
                    res['worst'] = [round(e, 2), round(sl, 1)]
            elif e < -thr and (near_fn is None or near_fn(s, p)):
                res['lag'] += step
            if prev_f is not None:
                df = f - prev_f
                if -lap * 0.5 < df < -jump_thr:
                    res['jumps'] += 1
            prev_f = f
        res['hidden'] = round(res['hidden'], 1); res['lag'] = round(res['lag'], 1)
        return res

    for algo in ALGOS:
        r = {}
        # wide_out
        def pos_wide(s):
            tr = turn_at(P, S, lap, s, L)
            w = min(abs(tr) / 90.0, 1.0) * 1.5 * L * fade(G, lap, s, L)
            return at_s(P, S, s % lap) + side(s) * (-w if tr > 0 else w)
        r['wide_out'] = lap_flight(make(P, S, lap, G, hint, algo), 8 * L / 60, pos_wide)
        # cut
        def pos_cut(s):
            acc = np.zeros(3)
            for j in range(7):
                acc += at_s(P, S, (s + (j - 3) / 3.0 * 1.5 * L) % lap)
            return acc / 7.0
        r['cut'] = lap_flight(make(P, S, lap, G, hint, algo), 8 * L / 60, pos_cut)
        # fast
        def pos_fast(s):
            f = fade(G, lap, s, L)
            return at_s(P, S, s % lap) + side(s) * (0.3 * L * np.sin(2 * np.pi * s / (3.1 * L)) * f) + np.array([0, 1.0, 0]) * (0.15 * L * np.sin(2 * np.pi * s / (4.3 * L) + 1.1) * f)
        r['fast'] = lap_flight(make(P, S, lap, G, hint, algo), 12 * L / 60, pos_fast,
                               near_fn=lambda s, p: True)
        # on (lag / jumps on a clean flight)
        r['on'] = lap_flight(make(P, S, lap, G, hint, algo), 8 * L / 60, lambda s: at_s(P, S, s % lap))
        # gfrac / goff
        step = 8 * L / 60
        gf = {'hidden': 0.0, 'worst': []}
        go = {'hidden': 0.0, 'worst': []}
        for gi in range(len(G)):
            nxt = (gi + 1) % len(G)
            a = G[gi]; b = G[nxt]
            if b <= a:
                b += lap
            ln = b - a
            if ln < 4 * L:
                continue
            for frac in (0.1, 0.3, 0.5, 0.7, 0.9):
                sim = make(P, S, lap, G, hint, algo)
                s = a + 0.05
                while s < a + frac * ln:
                    sim.step(at_s(P, S, s % lap), nxt); s += step
                sim.reset()
                s = a + 0.6; hid = 0.0
                while s < b - 0.05:
                    f = sim.step(at_s(P, S, s % lap), nxt)
                    if err(f, s % lap) > thr:
                        hid += step
                    s += step
                gf['hidden'] += hid
                if hid > 0:
                    gf['worst'].append([round(hid, 1), frac, gi, round(a, 1)])
            # off the line then G
            sim = make(P, S, lap, G, hint, algo)
            s = a + 0.05
            c0 = a + 0.5 * ln
            while s < c0:
                sim.step(at_s(P, S, s % lap), nxt); s += step
            base = at_s(P, S, c0 % lap); sd = side(c0)
            for t in np.linspace(0, 1, 20):
                sim.step(base + sd * 2 * L * t, nxt)
            sim.reset()
            s = a + 0.6; hid = 0.0
            while s < b - 0.05:
                f = sim.step(at_s(P, S, s % lap), nxt)
                if err(f, s % lap) > thr:
                    hid += step
                s += step
            go['hidden'] += hid
            if hid > 0:
                go['worst'].append([round(hid, 1), 'goff', gi, round(a, 1)])
        gf['hidden'] = round(gf['hidden'], 1); go['hidden'] = round(go['hidden'], 1)
        gf['worst'] = sorted(gf['worst'], reverse=True)[:5]; go['worst'] = sorted(go['worst'], reverse=True)[:5]
        r['gfrac'] = gf; r['goff'] = go
        out[algo] = r
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--src', nargs='+', default=['tracks'])
    ap.add_argument('--only', default='')
    ap.add_argument('--out', default='')
    a = ap.parse_args()
    base = ROOT + a.run + '/'
    allres = {}
    txt = []
    keys = ('wide_out', 'cut', 'fast', 'on', 'gfrac', 'goff')
    for src in a.src:
        per = {}
        for f in sorted(glob.glob(base + src + '/*.json')):
            if a.only and a.only not in os.path.basename(f):
                continue
            r = run_line(json.load(open(f)))
            if r is not None:
                per[os.path.basename(f)[:-5]] = r
        allres[src] = per
        txt.append('== %s %s (%d lines): hidden m / lines, lag m, back-jumps' % (a.run, src, len(per)))
        for algo in ALGOS:
            parts = []
            for k in keys:
                h = sum(r[algo][k]['hidden'] for r in per.values())
                nl = sum(1 for r in per.values() if r[algo][k]['hidden'] > 0)
                lg = sum(r[algo][k].get('lag', 0) for r in per.values())
                jp = sum(r[algo][k].get('jumps', 0) for r in per.values())
                parts.append('%s %.0f/%d' % (k, h, nl) + (' lag %.0f jumps %d' % (lg, jp) if k in ('wide_out', 'cut', 'fast', 'on') else ''))
            txt.append('  %-4s ' % algo + ' | '.join(parts))
        worst = sorted(((sum(r['cur'][k]['hidden'] for k in keys), n) for n, r in per.items()), reverse=True)[:10]
        for x, n in worst:
            if x > 0:
                r = per[n]['cur']
                txt.append('  cur worst %-46s %.1f m  ' % (n, x) + ' '.join('%s %.1f%s' % (k, r[k]['hidden'], (' @%s' % (r[k]['worst'][:2],)) if r[k]['hidden'] else '') for k in keys if r[k]['hidden']))
    json.dump(allres, open(base + 'follow_r4%s.json' % a.out, 'w'), indent=1)
    open(base + 'follow_r4%s.txt' % a.out, 'w').write('\n'.join(txt))
    print('\n'.join(txt))


if __name__ == '__main__':
    main()
