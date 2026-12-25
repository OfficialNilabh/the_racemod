"""Racing-line QA round 3 (2026-12-21): the race highlight under things a real pilot does, replayed in Python on any
run's dumps with the r2 lookup ("new": window -1 L .. +5 L from the last place) and the r3 tracker ("trk":
guide._tracked_s + the lost-reset), so both builds are judged on the same flights.

  python tools/qa_line_follow_stress.py <run> [--src tracks ai beginner]

Scenarios per gate-to-gate stretch longer than 4 L (drone steps 0.3 m, 0.12 m when L <= 1):
  gback50 / gback90  fly the stretch to 50 % / 90 %, press G: drone put 0.6 m past the gate it last passed (main.gd
                     keeps the same next gate), then fly on. Counts hidden metres AFTER the respawn.
  wide               halfway along, the pilot drifts sideways off the line (smooth bump, peak max(2 L, 3 m) over 4 L of
                     progress) and comes back. Counts hidden metres in the stretch.
  offL / offR / weave  whole lap flown 0.5 L left / right of the line, or weaving +-0.25 L every 3 L.
  back               halfway along, the pilot turns round and flies 2 L back along the line, then forward again (a missed
                     line / overshoot). Counts hidden metres in the stretch.
"hidden" = the lit window starts more than max(1.5 L, 2 m) ahead of the drone's true place on the line (the line it is
about to fly is dark). Writes <run>/follow_stress.json + .txt.
"""
import argparse, glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_metrics as M
from qa_line_extra import at_s, nearest_s, tracked_s
from qa_line_tracker import Tracker

ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
# new = r2 code, trk = r3 code, cur = r4 code (guide._follow, qa_line_tracker.py)
ALGOS = ('new', 'trk', 'cur')
WORST = 'cur'


class Sim:
    def __init__(self, P, S, lap, G, hint, algo):
        self.P, self.S, self.lap, self.G, self.hint, self.algo = P, S, lap, G, hint, algo
        self.key, self.fs, self.fp = None, -1e9, None
        # r4: the tracker in guide.gd (_follow), ported step for step in qa_line_tracker.py.
        self.trk4 = Tracker(P, S, lap, hint) if algo == 'cur' else None

    def reset(self):
        # The drone was teleported: in game respawn() emits the player's "teleported" signal (and laps.gd G calls
        # guide.reset_follow() too). The r2 / r3 code had no such hook.
        if self.trk4 is not None:
            self.trk4.reset()

    def step(self, p, nxt):
        G, lap = self.G, self.lap
        if self.algo == 'cur':
            return self.trk4.step(p, nxt, G)
        prev = (nxt - 1) % len(G)
        frm, to = G[prev], G[nxt]
        if to <= frm:
            to += lap
        if self.algo == 'trk':
            expect = frm
            if self.key == nxt and frm - 1e-3 <= self.fs <= to + 1e-3:
                expect = min(self.fs + min(float(np.linalg.norm(p - self.fp)), max(self.hint, 1.0) * 1.5), to)
            f, fd = tracked_s(self.P, self.S, p, frm, to, lap, expect)
            if fd > max(self.hint * 3.0, 4.0):
                again = nearest_s(self.P, self.S, p, frm, to, lap)
                if np.linalg.norm(at_s(self.P, self.S, again % lap) - p) < fd * 0.5:
                    f = again
            self.fp = p
        else:
            lo, hi = frm, to
            if self.key == nxt and frm - 1e-3 <= self.fs <= to + 1e-3:
                lo = max(frm, self.fs - self.hint * 1.0)
                hi = min(to, self.fs + self.hint * 5.0)
            f = nearest_s(self.P, self.S, p, lo, hi, lap)
        self.key, self.fs = nxt, f
        return f


def side(P, S, s, lap):
    a = at_s(P, S, (s - 0.2) % lap); b = at_s(P, S, (s + 0.2) % lap)
    t = b - a; t[1] = 0
    n = np.array([-t[2], 0.0, t[0]])
    ln = np.linalg.norm(n)
    return n / ln if ln > 1e-6 else np.array([1.0, 0, 0])


def run_line(d):
    if not d.get('lap') or len(d['lap']) < 4 or len(d.get('gate_s', [])) < 2:
        return None
    P = np.array(d['lap'], float); S = M.arc(P); lap = float(S[-1])
    G = [float(g) for g in d['gate_s']]
    hint = float(d['hint']); L = max(hint, 0.6)
    ds = 0.3 if L > 1.0 else 0.12
    thr = max(1.5 * L, 2.0)
    out = {}
    for algo in ALGOS:
        res = {'gback50': 0.0, 'gback90': 0.0, 'wide': 0.0, 'wide_rev': 0.0, 'back': 0.0, 'worst': []}
        for gi in range(len(G)):
            nxt = (gi + 1) % len(G)
            a = G[gi]; b = G[nxt]
            if b <= a:
                b += lap
            ln = b - a
            if ln < 4 * L:
                continue
            def err_of(f, s_true):
                return ((f - s_true + lap * 0.5) % lap) - lap * 0.5
            # gate-back
            for nm, frac in (('gback50', 0.5), ('gback90', 0.9)):
                sim = Sim(P, S, lap, G, hint, algo)
                s = a + 0.05
                while s < a + frac * ln:
                    sim.step(at_s(P, S, s % lap), nxt); s += ds
                sim.reset()
                s = a + 0.6
                hid = 0.0
                while s < b - 0.05:
                    f = sim.step(at_s(P, S, s % lap), nxt)
                    if err_of(f, s % lap) > thr:
                        hid += ds
                    s += ds
                res[nm] += hid
                if hid > 0:
                    res['worst'].append([round(hid, 1), nm, gi, round(a, 1)])
            # wide drift
            sim = Sim(P, S, lap, G, hint, algo)
            s = a + 0.05; hid = 0.0
            peak = max(2 * L, 3.0); c0 = a + 0.5 * ln; w = 2 * L
            rev = False; pp = None
            while s < b - 0.05:
                off = peak * np.exp(-((s - c0) / w) ** 2 * 2.0) if abs(s - c0) < 2 * w else 0.0
                p = at_s(P, S, s % lap) + side(P, S, s % lap, lap) * off
                # r4 note: where the drift is wider than the line's own turn radius on the inside of a turn, the
                # drift path runs BACKWARDS along the line (it loops the other way round): no tracker can know the
                # "true" place there. Counted apart as wide_rev (and still in wide).
                if pp is not None and np.dot(p - pp, at_s(P, S, (s + 0.1) % lap) - at_s(P, S, (s - 0.1) % lap)) < 0:
                    rev = True
                pp = p
                f = sim.step(p, nxt)
                if err_of(f, s % lap) > thr:
                    hid += ds
                s += ds
            res['wide'] += hid
            if rev:
                res['wide_rev'] += hid
            if hid > 0:
                res['worst'].append([round(hid, 1), 'wide', gi, round(a, 1)])
            # turn back 2 L then on
            sim = Sim(P, S, lap, G, hint, algo)
            path = list(np.arange(a + 0.05, a + 0.5 * ln, ds))
            path += list(np.arange(a + 0.5 * ln, a + 0.5 * ln - 2 * L, -ds))
            path += list(np.arange(a + 0.5 * ln - 2 * L, b - 0.05, ds))
            hid = 0.0
            for s in path:
                f = sim.step(at_s(P, S, s % lap), nxt)
                if err_of(f, s % lap) > thr:
                    hid += ds
            res['back'] += hid
            if hid > 0:
                res['worst'].append([round(hid, 1), 'back', gi, round(a, 1)])
        for k in ('gback50', 'gback90', 'wide', 'wide_rev', 'back'):
            res[k] = round(res[k], 1)
        # Whole-lap flights off the line: a constant sideways offset of 0.5 L (left, then right: on one side every turn
        # is flown wide, so the drone flies further than the line) and a weave of +-0.25 L every 3 L (corrections).
        for nm, fn in (('offL', lambda s: 0.5 * L), ('offR', lambda s: -0.5 * L), ('weave', lambda s: 0.25 * L * np.sin(2 * np.pi * s / (3 * L)))):
            sim = Sim(P, S, lap, G, hint, algo)
            hid = 0.0
            for k in range(int(lap / ds)):
                s = G[0] + 0.05 + k * ds
                sl = s % lap
                aheads = [((g - sl) % lap) for g in G]
                cand = [(x, gj) for gj, x in enumerate(aheads) if x > 1e-4]
                nx = min(cand)[1] if cand else 0
                p = at_s(P, S, sl) + side(P, S, sl, lap) * fn(s)
                f = sim.step(p, nx)
                if (((f - sl + lap * 0.5) % lap) - lap * 0.5) > thr:
                    hid += ds
            res[nm] = round(hid, 1)
        res['worst'].sort(reverse=True)
        res['worst'] = res['worst'][:5]
        out[algo] = res
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--src', nargs='+', default=['tracks', 'ai', 'beginner'])
    ap.add_argument('--only', default='', help='only dumps whose name contains this')
    ap.add_argument('--out', default='', help='write follow_stress<OUT>.json/.txt (keeps an earlier run\'s files)')
    a = ap.parse_args()
    base = ROOT + a.run + '/'
    allres = {}
    txt = []
    for src in a.src:
        tot = {algo: {k: [0.0, 0] for k in ('gback50', 'gback90', 'wide', 'wide_rev', 'back', 'offL', 'offR', 'weave')} for algo in ALGOS}
        per = {}
        for f in sorted(glob.glob(base + src + '/*.json')):
            if a.only and a.only not in os.path.basename(f):
                continue
            d = json.load(open(f))
            if src == 'ai' and 'flown' not in str(d.get('line_from', '')).lower() and 'ai' not in str(d.get('line_from', '')).lower():
                pass
            r = run_line(d)
            if r is None:
                continue
            per[os.path.basename(f)[:-5]] = r
            for algo in r:
                for k in tot[algo]:
                    tot[algo][k][0] += r[algo][k]
                    tot[algo][k][1] += 1 if r[algo][k] > 0 else 0
        allres[src] = {'totals': tot, 'lines': per}
        txt.append('== %s (%d lines)  hidden metres / lines with any' % (src, len(per)))
        for algo in ALGOS:
            txt.append('  %-4s ' % algo + '  '.join('%s %.0f m / %d' % (k, v[0], v[1]) for k, v in tot[algo].items()))
        worst = sorted(((sum(r[WORST][k] for k in ('gback50', 'gback90', 'wide', 'back', 'offL', 'offR', 'weave')), n, r[WORST]['worst']) for n, r in per.items()), reverse=True)[:8]
        for x, n, w in worst:
            if x > 0:
                txt.append('  ' + WORST + ' worst %-50s %.1f m %s' % (n, x, w[:3]))
    json.dump(allres, open(base + 'follow_stress%s.json' % a.out, 'w'), indent=1)
    open(base + 'follow_stress%s.txt' % a.out, 'w').write('\n'.join(txt))
    print('\n'.join(txt))


if __name__ == '__main__':
    main()
