"""Top + side view of one track's lines, r1 vs r2 (built and AI), round a point or a slot range (QA round 2).
  python tools/qa_line_compare_plot.py <track id> <out.png> [--slots a b] [--at x z] [--span m] [--runs r1 r2] [--src tracks ai]
"""
import argparse, json, os, sys
import numpy as np
from PIL import Image, ImageDraw
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
COLS = {('r1', 'tracks'): (120, 120, 255), ('r2', 'tracks'): (60, 230, 255), ('r1', 'ai'): (255, 140, 140), ('r2', 'ai'): (255, 220, 60),
        ('r1', 'beginner'): (120, 120, 255), ('r2', 'beginner'): (60, 230, 255),
        ('r3', 'tracks'): (255, 70, 200), ('r3', 'ai'): (110, 255, 110), ('r3', 'beginner'): (255, 70, 200),
        ('r4', 'tracks'): (255, 120, 60), ('r4', 'ai'): (255, 160, 120), ('r4', 'beginner'): (255, 120, 60),
        ('r5', 'tracks'): (60, 230, 255), ('r5', 'ai'): (110, 255, 110), ('r5', 'beginner'): (60, 230, 255),  # QA r5
        ('r6', 'tracks'): (255, 70, 200), ('r6', 'ai'): (255, 220, 60), ('r6', 'beginner'): (255, 70, 200)}  # QA r6

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('id'); ap.add_argument('out')
    ap.add_argument('--slots', nargs=2, type=int); ap.add_argument('--at', nargs=2, type=float)
    ap.add_argument('--span', type=float, default=0); ap.add_argument('--runs', nargs='+', default=['r1', 'r2'])
    ap.add_argument('--src', nargs='+', default=['tracks', 'ai'])
    a = ap.parse_args()
    lines = []
    d0 = None
    for run in a.runs:
        for src in a.src:
            p = ROOT + '%s/%s/%s.json' % (run, src, a.id)
            if os.path.exists(p):
                d = json.load(open(p))
                d0 = d0 or d
                lines.append((run, src, d))
    d = d0
    L = max(float(d['hint']), 0.6)
    cps = [n for n in d['nodes'] if n['type'] in ('cp', 'mark')]
    if a.at:
        cx, cz = a.at
    elif a.slots:
        sel = [n for n in cps if a.slots[0] <= n['slot'] <= a.slots[1]]
        cx = np.mean([n['pos'][0] for n in sel]); cz = np.mean([n['pos'][2] for n in sel])
    else:
        P = np.array(d['lap']); cx, cz = P[:, 0].mean(), P[:, 2].mean()
    span = a.span or (max(np.ptp([n['pos'][0] for n in sel]), np.ptp([n['pos'][2] for n in sel])) / 2 + 3 * L if a.slots else 30)
    W, H = 1000, 1000
    img = Image.new('RGB', (W, H + 330), (22, 26, 30)); dr = ImageDraw.Draw(img)
    sc = W / (2 * span)
    tp = lambda p: (W / 2 + (p[0] - cx) * sc, H / 2 + (p[2] - cz) * sc)
    for it in d.get('items', []):
        o, X, Z = np.array(it['o']), np.array(it['x']), np.array(it['z']); b = it['box']
        cs = [o + X * b[0] + Z * b[2], o + X * b[3] + Z * b[2], o + X * b[3] + Z * b[5], o + X * b[0] + Z * b[5]]
        dr.polygon([tp(c) for c in cs], outline=(240, 200, 60) if it['kind'] in ('flag', 'pole') else (170, 170, 190))
    for n in d['nodes']:
        if n['type'] in ('cp', 'mark'):
            c = tp(n['pos'])
            if n['type'] == 'cp':
                e = tp(np.array(n['pos']) + np.array(n['dir']) * L * 0.4); dr.line([c, e], fill=(255, 255, 255))
            dr.text((c[0] + 4, c[1] + 2), ('%d' % n['slot']) + (n.get('side', '')[:1].upper() if n['type'] == 'mark' else '') + (' LO' if n.get('loop_over') else '') + (' SS' if n.get('split_s') else ''), fill=(255, 255, 255))
    y = 6
    for run, src, dd in lines:
        P = np.array(dd['lap']); col = COLS.get((run, src), (255, 200, 60) if run not in ("r1", "r2") else (200, 200, 200))
        for i in range(len(P) - 1):
            if abs(P[i, 0] - cx) < span * 1.3 and abs(P[i, 2] - cz) < span * 1.3:
                dr.line([tp(P[i]), tp(P[i + 1])], fill=col, width=2)
        dr.text((8, y), '%s %s (%s)' % (run, src, dd.get('line_from', '')[:40]), fill=col); y += 14
    dr.text((8, y), '%s  %.0f m across, white ticks = gate direction' % (a.id, 2 * span), fill=(200, 200, 200))
    # Side view: height against distance along the lap, for the part inside the box.
    for k, (run, src, dd) in enumerate(lines):
        P = np.array(dd['lap']); S = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))])
        m = (np.abs(P[:, 0] - cx) < span) & (np.abs(P[:, 2] - cz) < span)
        if not m.any():
            continue
        idx = np.nonzero(m)[0]
        s0 = S[idx[0]]; s1 = S[idx[-1]]
        ymin = min(P[idx, 1].min(), 0) - 0.5; ymax = P[idx, 1].max() + 0.5
        for i in idx[:-1]:
            if i + 1 in idx:
                x0 = 10 + (S[i] - s0) / max(s1 - s0, 1e-3) * (W - 20); x1 = 10 + (S[i + 1] - s0) / max(s1 - s0, 1e-3) * (W - 20)
                yy0 = H + 320 - (P[i, 1] - ymin) / max(ymax - ymin, 1e-3) * 300; yy1 = H + 320 - (P[i + 1, 1] - ymin) / max(ymax - ymin, 1e-3) * 300
                dr.line([(x0, yy0), (x1, yy1)], fill=COLS.get((run, src), (255, 200, 60) if run not in ("r1", "r2") else (200, 200, 200)), width=1)
    dr.text((8, H + 8), 'height profile of the part inside the box (each line scaled to its own length/height)', fill=(200, 200, 200))
    img.save(a.out)

if __name__ == '__main__':
    main()
