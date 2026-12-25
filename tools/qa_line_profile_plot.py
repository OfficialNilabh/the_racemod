"""Line QA r4 (QA agent 2026-12-22): height profile of a track's line along the lap (or its run-up) for several QA runs:
the shown line (solid), the same line without the map fence lift (follow/ dump 'lift', dotted), the ground under it,
gate crossings (white ticks) and where the bare line hits the map (red ticks).

  python tools/qa_line_profile_plot.py <track id> <out.png> [--runs r3 r4] [--s0 a --s1 b] [--run_up]
"""
import argparse, json, os
import numpy as np
from PIL import Image, ImageDraw
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
COL = {'r3': (255, 70, 200), 'r4': (60, 230, 255), 'r2': (160, 160, 160), 'r5': (255, 200, 60)}  # r5 added by QA r5


def arc(P):
    return np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('id'); ap.add_argument('out')
    ap.add_argument('--runs', nargs='+', default=['r3', 'r4'])
    ap.add_argument('--s0', type=float, default=None); ap.add_argument('--s1', type=float, default=None)
    ap.add_argument('--run_up', action='store_true')
    a = ap.parse_args()
    series = []
    for r in a.runs:
        t = json.load(open(ROOT + '%s/tracks/%s.json' % (r, a.id)))
        if a.run_up:
            P = np.array(t['run'], float); g = np.array(t.get('run_ground', [0] * len(P)), float)
            s = arc(P) - arc(P)[-1]
            series.append((r, s, P[:, 1], None, g, [], [0.0]))
            continue
        P = np.array(t['lap'], float); s = arc(P)
        g = np.array(t.get('lap_ground', [0] * len(P)), float)
        bare = None; hits = []
        fp = ROOT + '%s/follow/%s.json' % (r, a.id)
        if os.path.exists(fp):
            f = json.load(open(fp))
            lift = np.array(f.get('lift', []), float)
            if len(lift) == len(P):
                bare = P[:, 1] - lift
                hits = [s[h['i']] for h in f.get('lift_hits', []) if h['i'] < len(s)]
        series.append((r, s, P[:, 1], bare, g, hits, [float(x) for x in t['gate_s']]))
    s0 = a.s0 if a.s0 is not None else min(x[1][0] for x in series)
    s1 = a.s1 if a.s1 is not None else max(x[1][-1] for x in series)
    ys = np.concatenate([x[2] for x in series] + [x[4] for x in series])
    y0, y1 = float(min(ys.min(), 0.0)) - 0.3, float(ys.max()) + 0.5
    W, H, M = 1400, 520, 50
    im = Image.new('RGB', (W, H), (22, 26, 30)); dr = ImageDraw.Draw(im)
    X = lambda v: M + (v - s0) / (s1 - s0) * (W - 2 * M)
    Y = lambda v: H - M - (v - y0) / (y1 - y0) * (H - 2 * M)
    for yy in np.arange(np.floor(y0), y1, 0.5):
        dr.line([(M, Y(yy)), (W - M, Y(yy))], fill=(45, 50, 55) if yy % 1 else (70, 75, 80))
        if yy % 1 == 0:
            dr.text((8, Y(yy) - 6), '%.0f m' % yy, fill=(180, 180, 180))
    for k, (r, s, y, bare, g, hits, gs) in enumerate(series):
        m = (s >= s0) & (s <= s1)
        col = COL.get(r, (200, 200, 200))
        if k == 0:
            dr.line([(X(a_), Y(b_)) for a_, b_ in zip(s[m], g[m])], fill=(120, 90, 50), width=2)
            for gx in gs:
                if s0 <= gx <= s1:
                    dr.line([(X(gx), H - M), (X(gx), M)], fill=(90, 90, 90))
                    dr.text((X(gx) + 2, M - 14), 'gate', fill=(230, 230, 230))
            for hx in hits:
                if s0 <= hx <= s1:
                    dr.line([(X(hx), H - M), (X(hx), H - M - 14)], fill=(255, 60, 60), width=3)
        if bare is not None:
            pts = [(X(a_), Y(b_)) for a_, b_ in zip(s[m], bare[m])]
            for i in range(0, len(pts) - 1, 2):
                dr.line([pts[i], pts[i + 1]], fill=tuple(int(c * 0.55) for c in col), width=1)
        dr.line([(X(a_), Y(b_)) for a_, b_ in zip(s[m], y[m])], fill=col, width=2)
    dr.text((M, 8), '%s %s  s %.0f..%.0f m   %s   brown = ground, dotted = line before the fence lift, red ticks = bare line hits the map' % (
        a.id, 'run-up' if a.run_up else 'lap', s0, s1, '  '.join('%s %s' % (r, 'magenta' if r == 'r3' else 'cyan') for r, *_ in series)), fill=(230, 230, 230))
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    im.save(a.out)
    print('saved', a.out)


if __name__ == '__main__':
    main()
