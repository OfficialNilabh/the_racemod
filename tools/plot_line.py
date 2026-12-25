"""Plots the racing line from test/linedemo/line_points.json + course_dump.json: top view and side view."""
import json, sys
from PIL import Image, ImageDraw
D = 'D:/ClaudeProjects/zone-racemod/test/linedemo/'
TAG = sys.argv[1] if len(sys.argv) > 1 else ''
line = json.load(open(D + ('line_points_%s.json' % TAG if TAG else 'line_points.json')))
dump = json.load(open(D + ('course_dump_%s.json' % TAG if TAG else 'course_dump.json')))
P = line['points']
xs = [p[0] for p in P] + [n['pos'][0] for n in dump['nodes']]
zs = [p[2] for p in P] + [n['pos'][2] for n in dump['nodes']]
ys = [p[1] for p in P]
x0, x1, z0, z1 = min(xs) - 3, max(xs) + 3, min(zs) - 3, max(zs) + 3
S = float(sys.argv[2]) if len(sys.argv) > 2 else 14.0
W, H = int((z1 - z0) * S), int((x1 - x0) * S)
SH = int((max(ys) + 2) * S) + 20
img = Image.new('RGB', (W, H + SH + 20), (25, 30, 35))
d = ImageDraw.Draw(img)
def tp(x, z): return ((z - z0) * S, (x1 - x) * S)
def sp(x, y, z=None): return ((z - z0) * S, H + 20 + SH - y * S)
for i in range(0, int(z1 - z0) + 1, 5):
    d.line([((i) * S, 0), ((i) * S, H + 20 + SH)], fill=(40, 45, 50))
for k in range(len(P) - 1):
    c = (int(255 * k / len(P)), 200, 255 - int(255 * k / len(P)))
    d.line([tp(P[k][0], P[k][2]), tp(P[k + 1][0], P[k + 1][2])], fill=c, width=2)
    d.line([sp(P[k][0], P[k][1], P[k][2]), sp(P[k + 1][0], P[k + 1][1], P[k + 1][2])], fill=c, width=2)
for i, n in enumerate(dump['nodes']):
    x, y, z = n['pos']
    if n['type'] == 'cp':
        dx, dy, dz = n['dir']
        w = n['size'][0] / 2
        px, pz = -dz, dx
        d.line([tp(x - px * w, z - pz * w), tp(x + px * w, z + pz * w)], fill=(255, 80, 200), width=4)
        d.line([tp(x, z), tp(x + dx * 2, z + dz * 2)], fill=(255, 255, 0), width=2)
        d.text(tp(x + 0.5, z + 0.5), str(i), fill=(255, 255, 255))
        h = n['size'][1] / 2
        d.rectangle([sp(0, y + h, z - 0.15), sp(0, y - h, z + 0.15)], outline=(255, 80, 200))
    else:
        d.ellipse([tp(x + 0.4, z - 0.4), tp(x - 0.4, z + 0.4)], fill=(255, 140, 0))
for t in dump['tops']:
    d.line([sp(0, t[1], t[2] - 1.5), sp(0, t[1], t[2] + 1.5)], fill=(120, 120, 120))
d.line([sp(0, 0, z0), sp(0, 0, z1)], fill=(90, 160, 90))
out = D + ('line_plot_%s.png' % TAG if TAG else 'line_plot.png')
img.save(out)
print(out, img.size)
