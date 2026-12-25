"""Plots the offline racing line of every track (test/audit/_line_<id>.json from line_audit.gd): the whole lap from
above, plus zoomed top and side views around the worst kinks. Writes test/audit/lines/<id>.png.
Usage: plot_kinks.py [id-substring]"""
import json, math, os, sys
from PIL import Image, ImageDraw

D = 'D:/ClaudeProjects/zone-racemod/test/audit/'
OUT = D + 'lines/'
os.makedirs(OUT, exist_ok=True)
only = sys.argv[1] if len(sys.argv) > 1 else ''
AT = [int(a) for a in sys.argv[2].split(',')] if len(sys.argv) > 2 else []


def ang(u, w):
    lu = math.sqrt(sum(c * c for c in u)); lw = math.sqrt(sum(c * c for c in w))
    if lu < 1e-6 or lw < 1e-6:
        return 0.0
    return math.degrees(math.acos(max(-1.0, min(1.0, sum(a * b for a, b in zip(u, w)) / (lu * lw)))))


def sub(a, b):
    return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]


def kinks(P, step):
    out = []
    i = step
    while i + step < len(P):
        a = ang(sub(P[i], P[i - step]), sub(P[i + step], P[i]))
        if a > 25.0:
            out.append((i, a))
        i += step
    return out


RAW_PTS = []


def draw_view(img, box, P, nodes, centre, half, axes, kk, hint):
    """axes: (h, v) indices into xyz with signs, e.g. top view = (z, -x)."""
    x0, y0, x1, y1 = box
    d = ImageDraw.Draw(img)
    d.rectangle(box, outline=(80, 80, 80))
    S = (x1 - x0) / (2 * half)
    (hi, hs), (vi, vs) = axes

    def tp(p):
        return (x0 + (hs * (p[hi] - centre[hi]) + half) * S, y0 + (half - vs * (p[vi] - centre[vi])) * S)

    def inside(p):
        q = tp(p)
        return x0 <= q[0] <= x1 and y0 <= q[1] <= y1
    R = RAW_PTS
    for k in range(len(R) - 1):
        if inside(R[k]) or inside(R[k + 1]):
            d.line([tp(R[k]), tp(R[k + 1])], fill=(110, 110, 110), width=1)
    n = len(P)
    for k in range(n - 1):
        if inside(P[k]) or inside(P[k + 1]):
            c = (int(255 * k / n), 200, 255 - int(255 * k / n))
            d.line([tp(P[k]), tp(P[k + 1])], fill=c, width=2)
    for i, nd in enumerate(nodes):
        p = nd['pos']
        if not inside(p):
            continue
        q = tp(p)
        if nd['type'] == 'cp':
            dr = nd['dir']
            e = [p[j] + dr[j] * hint * 0.8 for j in range(3)]
            d.line([q, tp(e)], fill=(255, 255, 0), width=2)
            d.ellipse([q[0] - 4, q[1] - 4, q[0] + 4, q[1] + 4], outline=(255, 80, 200), width=2)
        else:
            d.ellipse([q[0] - 5, q[1] - 5, q[0] + 5, q[1] + 5], fill=(255, 140, 0))
        d.text((q[0] + 6, q[1] - 6), str(i), fill=(255, 255, 255))
    for i, a in kk:
        if inside(P[i]):
            q = tp(P[i])
            d.ellipse([q[0] - 7, q[1] - 7, q[0] + 7, q[1] + 7], outline=(255, 0, 0), width=2)


for f in sorted(os.listdir(D)):
    if not f.startswith('_line_') or only not in f:
        continue
    tid = f[len('_line_builtin_'):-5]
    L = json.load(open(D + f))
    P, nodes, hint, step = L['pts'], L['nodes'], float(L.get('hint', 1.5)), int(L.get('step', 2))
    RAW_PTS = L.get('raw', [])
    kk = kinks(P, step)
    xs = [p[0] for p in P]; zs = [p[2] for p in P]
    cx, cz = (min(xs) + max(xs)) / 2, (min(zs) + max(zs)) / 2
    half = max(max(xs) - min(xs), max(zs) - min(zs)) / 2 + hint
    W = 900
    worst = sorted(kk, key=lambda t: -t[1])
    picks = []
    for i, a in worst:
        if all(abs(i - j) > step * 12 for j, _ in picks):
            picks.append((i, a))
        if len(picks) == 3:
            break
    if AT:
        picks = []
    for m in (AT or L.get('miss', [])[:3 - min(len(picks), 2)]):
        # nearest line point to the missed opening
        c = nodes[m]['pos']
        best = min(range(len(P)), key=lambda q: sum((P[q][j] - c[j]) ** 2 for j in range(3)))
        picks.append((best, -1000 - m))
    img = Image.new('RGB', (W + 600, max(W, 300 * max(len(picks), 1))), (25, 30, 35))
    draw_view(img, (0, 0, W, W), P, nodes, [cx, 0, cz], half, ((2, 1), (0, 1)), kk, hint)
    ImageDraw.Draw(img).text((8, 8), '%s  kinks %d  hint %.2f' % (tid, len(kk), hint), fill=(255, 255, 255))
    for r, (i, a) in enumerate(picks):
        zh = max(hint * (2.4 if AT else 1.6), 0.8)
        draw_view(img, (W, r * 300, W + 300, r * 300 + 300), P, nodes, P[i], zh, ((2, 1), (0, 1)), kk, hint)
        draw_view(img, (W + 300, r * 300, W + 600, r * 300 + 300), P, nodes, P[i], zh, ((2, 1), (1, 1)), kk, hint)
        ImageDraw.Draw(img).text((W + 6, r * 300 + 6), ('top  %.0f deg  s=%.1f' % (a, L['s'][i])) if a > -1000 else 'MISSED opening %d' % (-1000 - a), fill=(255, 255, 255))
        ImageDraw.Draw(img).text((W + 306, r * 300 + 6), 'side (z, y)', fill=(255, 255, 255))
    img.save(OUT + tid + '.png')
    print('%-40s kinks %3d' % (tid, len(kk)))
