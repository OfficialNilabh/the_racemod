"""Guide line vs kinetic line, top and side view (test/kinetic/<id>.json from test/checkproj/tests/kinetic_test.gd).

usage: kinetic_plot.py <id> [gate,gate,...]   -> test/kinetic/<id>.png (zooms on the listed gates, else on the misses)
Guide line grey, kinetic line coloured by speed (blue slow -> red fast), gates as bars across their opening (white,
red when the kinetic drone missed it).
"""
import json, math, os, sys
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
tid = sys.argv[1]
d = json.load(open('%s/test/kinetic/%s.json' % (ROOT, tid)))
G, K, S = d['guide'], d['kinetic'], d['speeds']
gates = d['gates']
missed = set(int(m) for m in d['missed'])
zoom = [int(a) for a in sys.argv[2].split(',')] if len(sys.argv) > 2 else sorted(missed)[:3]
vmax = max(S) if S else 1.0


def col(v):
    t = max(0.0, min(1.0, v / vmax))
    return (int(40 + 215 * t), int(120 + 80 * (1 - abs(t - 0.5) * 2)), int(255 * (1 - t)))


def panel(img, box, pts_sets, centre=None, span=None, side=False):
    x0, y0, x1, y1 = box
    dr = ImageDraw.Draw(img)
    dr.rectangle(box, outline=(70, 70, 70))
    ax = (lambda p: (p[0], p[2])) if not side else (lambda p: (p[2], p[1]))
    allp = [ax(p) for p in G] if centre is None else None
    if centre is None:
        xs = [p[0] for p in allp]; ys = [p[1] for p in allp]
        cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
        span = max(max(xs) - min(xs), max(ys) - min(ys)) * 1.05
    else:
        cx, cy = ax(centre)
    sc = min(x1 - x0, y1 - y0) / span

    def tp(p):
        a, b = ax(p)
        return (x0 + (x1 - x0) / 2 + (a - cx) * sc, y0 + (y1 - y0) / 2 + ((b - cy) * sc if not side else -(b - cy) * sc))

    def inside(q):
        return x0 <= q[0] <= x1 and y0 <= q[1] <= y1
    for i in range(len(G) - 1):
        a, b = tp(G[i]), tp(G[i + 1])
        if inside(a) and inside(b):
            dr.line([a, b], fill=(150, 150, 150), width=1)
    for i in range(len(K) - 1):
        a, b = tp(K[i]), tp(K[i + 1])
        if inside(a) and inside(b):
            dr.line([a, b], fill=col(S[i]), width=2)
    for gi, g in enumerate(gates):
        p, dv, h = g['pos'], g['dir'], g['half']
        right = [-dv[2], 0.0, dv[0]]
        ln = math.hypot(right[0], right[2]) or 1.0
        right = [right[0] / ln, 0.0, right[2] / ln]
        if not side:
            a = [p[0] - right[0] * h[0], p[1], p[2] - right[2] * h[0]]
            b = [p[0] + right[0] * h[0], p[1], p[2] + right[2] * h[0]]
        else:
            a = [p[0], p[1] - h[1], p[2]]
            b = [p[0], p[1] + h[1], p[2]]
        qa, qb = tp(a), tp(b)
        c = (255, 60, 60) if gi in missed else (255, 255, 255)
        if inside(qa) and inside(qb):
            dr.line([qa, qb], fill=c, width=3)
            q = tp(p)
            e = tp([p[0] + dv[0] * h[0], p[1] + dv[1] * h[0], p[2] + dv[2] * h[0]])
            dr.line([q, e], fill=(255, 220, 0), width=1)
            dr.text((q[0] + 4, q[1] + 2), str(gi), fill=c)


W, H = 1500, 900
img = Image.new('RGB', (W, H), (24, 28, 34))
panel(img, (0, 0, 900, 900), [])
for r, gi in enumerate(zoom[:3]):
    g = gates[gi]
    panel(img, (900, r * 300, 1200, r * 300 + 300), [], centre=g['pos'], span=max(8.0 * d['hint'], 4.0))
    panel(img, (1200, r * 300, 1500, r * 300 + 300), [], centre=g['pos'], span=max(8.0 * d['hint'], 4.0), side=True)
    ImageDraw.Draw(img).text((905, r * 300 + 4), 'gate %d%s' % (gi, ' MISSED' if gi in missed else ''), fill=(255, 255, 255))
ImageDraw.Draw(img).text((8, 6), '%s  kinetic lap %.2f s  top %.1f m/s  missed %s' % (tid, d['lap_time'], d['top_speed'], sorted(missed)),
                         fill=(255, 255, 255))
out = '%s/test/kinetic/%s.png' % (ROOT, tid)
img.save(out)
print(out)
