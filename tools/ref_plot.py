"""Overlay: the reference's drawn racing line (green) on the guide's line (blue) from the in-game dump
(test/audit/builtin_<slug>.json, or a refit file given as 3rd arg with {"line": [...]}), true top view (x right, north up).
usage: ref_plot.py <slug> <out.png> [line.json] [cx cz R]"""
import json, sys, os
from PIL import Image, ImageDraw
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
slug, out = sys.argv[1], sys.argv[2]
D = json.load(open('%s/test/audit/builtin_%s.json' % (ROOT, slug), encoding='utf8'))
T = json.load(open('%s/godot/racemod/tracks/%s.json' % (ROOT, slug), encoding='utf8'))
line = D.get('line', [])
if len(sys.argv) > 3 and sys.argv[3] != '-':
    line = json.load(open(sys.argv[3]))['line']
c = [D['items'][0]['pos'][0] - T['items'][0]['pos'][0], D['items'][0]['pos'][2] - T['items'][0]['pos'][2]]
ref = [[[p[0] + c[0], p[1] + c[1]] for p in l] for l in T.get('ref_line', {}).get('lines', [])]
xs = [p[0] for p in line] + [p[0] for l in ref for p in l]
zs = [p[2] for p in line] + [p[1] for l in ref for p in l]
if len(sys.argv) > 6:
    cx, cz, R = float(sys.argv[4]), float(sys.argv[5]), float(sys.argv[6])
else:
    cx, cz = (min(xs) + max(xs)) / 2, (min(zs) + max(zs)) / 2
    R = max(max(xs) - min(xs), max(zs) - min(zs)) / 2 + 2
W = 1100
im = Image.new('RGB', (W, W), (22, 26, 30)); dr = ImageDraw.Draw(im)
P = lambda x, z: ((x - cx + R) / (2 * R) * W, (z - cz + R) / (2 * R) * W)     # north (-z) up
for l in ref:
    q = [P(*p) for p in l]; dr.line(q, fill=(60, 220, 90), width=3)
q = [P(p[0], p[2]) for p in line]; dr.line(q, fill=(80, 170, 255), width=2)
for i, n in enumerate([n for n in D['nodes'] if n['type'] != 'via']):
    x, y = P(n['pos'][0], n['pos'][2])
    if n['type'] == 'mark':
        col = (255, 150, 0) if n.get('side') == 'left' else (255, 60, 200)
        dr.ellipse([x - 5, y - 5, x + 5, y + 5], fill=col)
    else:
        d = n['dir']; dr.line([(x, y), P(n['pos'][0] + d[0] * 2, n['pos'][2] + d[2] * 2)], fill=(255, 255, 0), width=3)
    dr.text((x + 6, y - 6), str(i), fill=(255, 255, 255))
fit = '%s/research/tracks/%s/ref_fit.json' % (ROOT, slug)
if os.path.exists(fit) and len(sys.argv) > 3 and sys.argv[3] != '-':
    for k, sp in enumerate(json.load(open(fit))['line_shape']):
        x, y = P(sp['pos'][0] + c[0], sp['pos'][2] + c[1])
        dr.rectangle([x - 2, y - 2, x + 2, y + 2], outline=(255, 255, 255))
        dr.text((x + 3, y + 2), '%d/%d' % (k, sp['after']), fill=(160, 160, 160))
dr.text((8, 8), '%s  green = reference line, blue = guide; orange = flag left, pink = flag right' % slug, fill=(230, 230, 230))
im.save(out); print('saved', out)
