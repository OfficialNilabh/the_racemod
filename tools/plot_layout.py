"""Draws a track's research layout (research/tracks/<slug>/layout.json) in its OWN frame, the way the organiser's
diagram is drawn, so the two can be compared side by side:

  python tools/plot_layout.py <slug> [--flip-y] [--source <image in the track folder>]

Writes research/tracks/<slug>/_check.png: left the layout plot (+x right, +y up unless --flip-y), right the source
diagram (default: the largest image in the folder) scaled to the same height. Elements: gates as bars across the
flight direction with an arrow, numbered in flight order; flags as circles with L / R (side passed); launch pads as
green squares; tower / double / ladder / dive heights printed next to them.
"""
import json, math, os, sys, glob
from PIL import Image, ImageDraw

ROOT = 'D:/ClaudeProjects/zone-racemod'
slug = sys.argv[1]
flip = '--flip-y' in sys.argv
src = sys.argv[sys.argv.index('--source') + 1] if '--source' in sys.argv else None
folder = '%s/research/tracks/%s' % (ROOT, slug)
lay = json.load(open(folder + '/layout.json', encoding='utf8'))
els = [e for e in lay.get('elements', []) if e.get('x') is not None and e.get('y') is not None]
unit = lay.get('units', 'ft')
gate_w = 7.0 if unit == 'ft' else 2.13
if lay.get('class') in ('whoop', 'stem'):
    gate_w = 3.0 if unit == 'ft' else 0.9
xs = [e['x'] for e in els]
ys = [e['y'] for e in els]
x0, x1, y0, y1 = min(xs) - gate_w, max(xs) + gate_w, min(ys) - gate_w, max(ys) + gate_w
H = 900
S = H / max(y1 - y0, 1e-3)
W = int((x1 - x0) * S)
if W > 1400:
    S = 1400 / (x1 - x0)
    W, H = 1400, int((y1 - y0) * S)
img = Image.new('RGB', (W + 20, H + 40), (24, 28, 32))
d = ImageDraw.Draw(img)


def P(x, y):
    return (10 + (x - x0) * S, 30 + ((y - y0) if flip else (y1 - y)) * S)


ordered = sorted([e for e in els if e.get('n') is not None], key=lambda e: e['n'])
for a, b in zip(ordered, ordered[1:] + ordered[:1]):
    d.line([P(a['x'], a['y']), P(b['x'], b['y'])], fill=(70, 90, 110), width=1)
for e in els:
    x, y = e['x'], e['y']
    t = e['type']
    if t == 'launch':
        d.rectangle([P(x - gate_w * 0.3, y + gate_w * 0.3), P(x + gate_w * 0.3, y - gate_w * 0.3)] if not flip else
                    [P(x - gate_w * 0.3, y - gate_w * 0.3), P(x + gate_w * 0.3, y + gate_w * 0.3)], outline=(80, 255, 80), width=2)
        continue
    if t in ('flag', 'cone'):
        r = gate_w * 0.15 * S
        c = P(x, y)
        d.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], outline=(255, 160, 0), width=2)
        d.text((c[0] + r + 2, c[1] - 6), '%s%s' % (e.get('n') if e.get('n') is not None else '-', (e.get('pass') or '?')[0].upper()), fill=(255, 190, 80))
        continue
    h = e.get('heading_deg')
    hr = math.radians(h if h is not None else 0.0)
    fx, fy = math.cos(hr), math.sin(hr)
    px, py = -fy, fx
    n = {'side2': 2, 'side3': 3}.get(t, 1)
    w = gate_w * n / 2
    col = (255, 90, 200) if h is not None else (200, 200, 90)
    d.line([P(x - px * w, y - py * w), P(x + px * w, y + py * w)], fill=col, width=4)
    d.line([P(x, y), P(x + fx * gate_w * 0.8, y + fy * gate_w * 0.8)], fill=(255, 255, 0), width=2)
    label = str(e.get('n'))
    if t not in ('gate', 'start'):
        label += ' ' + t
    if e.get('height'):
        label += ' h%s' % e['height']
    c = P(x, y)
    d.text((c[0] + 6, c[1] + 4), label, fill=(255, 255, 255))
d.text((10, 8), '%s   (%s, %s, laps %s)   %s' % (lay.get('name', slug)[:70], unit, lay.get('field_size'), lay.get('laps'), 'y down' if flip else 'y up'), fill=(255, 255, 255))
if src is None:
    cands = [f for f in glob.glob(folder + '/*') if f.lower().endswith(('.png', '.jpg', '.jpeg', '.webp')) and not os.path.basename(f).startswith('_')]
    src = max(cands, key=os.path.getsize) if cands else None
elif not os.path.isabs(src):
    src = folder + '/' + src
out = img
if src:
    s = Image.open(src).convert('RGB')
    s = s.resize((int(s.width * img.height / s.height), img.height))
    out = Image.new('RGB', (img.width + s.width + 10, img.height), (0, 0, 0))
    out.paste(img, (0, 0))
    out.paste(s, (img.width + 10, 0))
out.save(folder + '/_check.png')
print(folder + '/_check.png', os.path.basename(src) if src else '-')
