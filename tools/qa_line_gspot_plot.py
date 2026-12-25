"""Line QA r6: top + side view round one gate's G spot (test/line_qa/<run>/gspot/<id>.json + tracks/<id>.json):
the line (grey, the stretch after the gate bright), item boxes (white), the gate's opening (green), the next gate (cyan),
G spots: b14 red, r5 orange, r4 yellow, nose as a short tick.
  python tools/qa_line_gspot_plot.py <run> <track id> <gate idx> <out.png> [--span m]"""
import json, sys, numpy as np
from PIL import Image, ImageDraw
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
run, tid, gi, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
span = float(sys.argv[sys.argv.index('--span') + 1]) if '--span' in sys.argv else 4.0
g = json.load(open(ROOT + run + '/gspot/' + tid + '.json'))
d = json.load(open(ROOT + run + '/tracks/' + tid + '.json'))
gate = g['gates'][gi]
P = np.array(d['lap']); S = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
cps = [n for n in d['nodes'] if n['type'] == 'cp']
c0 = cps[gi]; c1 = cps[(gi + 1) % len(cps)]
ctr = np.array(c0['xf']['o'])
W, H = 1400, 700
img = Image.new('RGB', (W, H), (22, 24, 30)); dr = ImageDraw.Draw(img)
sc = (W / 2 - 40) / span
def tp(p, view):  # view 0: top (x,z), 1: side (x or z along the gate normal, y)
    q = np.array(p, float) - ctr
    if view == 0:
        return (W / 4 + q[0] * sc, H / 2 + q[2] * sc)
    n = np.array(c0['xf']['z']); n[1] = 0; nn = np.linalg.norm(n)
    n = n / nn if nn > 1e-3 else np.array([0, 0, 1.0])
    return (3 * W / 4 + (q[0] * n[0] + q[2] * n[2]) * sc, H / 2 - q[1] * sc)
s_k = d['gate_s'][gi]
for view in (0, 1):
    for it in d['items']:
        o = np.array(it['o']); bx = it['box']
        X = np.array(it['x']); Y = np.array(it['y']); Z = np.array(it['z'])
        cs = [o + X * x + Y * y + Z * z for x in (bx[0], bx[3]) for y in (bx[1], bx[4]) for z in (bx[2], bx[5])]
        if min(np.linalg.norm(np.array(c) - ctr) for c in cs) > span * 1.5:
            continue
        pts = [tp(c, view) for c in cs]
        for a in range(8):
            for b in range(8):
                if bin(a ^ b).count('1') == 1:
                    dr.line([pts[a], pts[b]], fill=(200, 200, 200), width=1)
    for i in range(len(P) - 1):
        if np.linalg.norm(P[i] - ctr) > span * 1.6:
            continue
        hot = 0 <= (S[i] - s_k) % S[-1] < 3.0
        dr.line([tp(P[i], view), tp(P[i + 1], view)], fill=(255, 70, 200) if hot else (110, 110, 120), width=3 if hot else 1)
    for c, col in ((c0, (80, 255, 80)), (c1, (60, 220, 255))):
        xf = c['xf']; o = np.array(xf['o']); X = np.array(xf['x']); Y = np.array(xf['y']); hs = np.array(c['size']) / 2
        rect = [o + X * sx * hs[0] + Y * sy * hs[1] for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1), (-1, -1))]
        dr.line([tp(p, view) for p in rect], fill=col, width=2)
        dr.line([tp(o, view), tp(o + np.array(xf['z']) * 0.4, view)], fill=col, width=2)
    for r, col in (('r4', (255, 230, 60)), ('r5', (255, 150, 40)), ('b14', (255, 50, 50))):
        p = np.array(gate[r]['p']); a = tp(p, view)
        dr.ellipse([a[0] - 6, a[1] - 6, a[0] + 6, a[1] + 6], outline=col, width=2)
dr.text((10, 10), '%s gate %d  b14 tier %s  ball %s  from gate %s  nose vs line %.0f deg  off line %.2f m  past next on line %s' % (
    tid, gi, gate['tier'], gate['b14']['ball'][:1], gate['b14']['from_gate'], gate['b14']['nose_vs_line'], gate['b14']['off_line'], gate['b14']['to_next'] < 0),
    fill=(230, 230, 230))
dr.text((10, 28), 'left: top view   right: side view along the gate normal   %.1f m half-span   green gate / cyan next gate / magenta 3 m of line after the gate / red b14 G spot, orange r5, yellow r4' % span, fill=(170, 170, 170))
img.save(out)
