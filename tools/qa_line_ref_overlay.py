"""Line QA r4 (QA agent 2026-12-22): the organiser's drawn line (godot/racemod/tracks/<slug>.json ref_line, green) on
the dumped built lines of several QA runs (r3 magenta, r4 cyan, others grey), top view north up, flags (triangles,
slot number, side letter) and gates (bars, slot number), optionally zoomed.

  python tools/qa_line_ref_overlay.py <slug> <out.png> [--runs r3 r4] [--at x z] [--span m] [--src tracks]
"""
import argparse, json, os
from PIL import Image, ImageDraw
ROOT = 'D:/ClaudeProjects/zone-racemod/'
COL = {'r3': (255, 70, 200), 'r4': (255, 120, 60), 'r2': (150, 150, 150), 'b9': (255, 200, 60), 'r5': (60, 230, 255)}  # QA r5: r4 orange, r5 cyan


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('slug'); ap.add_argument('out')
    ap.add_argument('--runs', nargs='+', default=['r3', 'r4'])
    ap.add_argument('--at', nargs=2, type=float); ap.add_argument('--span', type=float, default=0)
    ap.add_argument('--src', default='tracks')
    a = ap.parse_args()
    T = json.load(open(ROOT + 'godot/racemod/tracks/%s.json' % a.slug, encoding='utf8'))
    dumps = {}
    for r in a.runs:
        p = ROOT + 'test/line_qa/%s/%s/builtin_%s.json' % (r, a.src, a.slug)
        if os.path.exists(p):
            dumps[r] = json.load(open(p))
    d0 = next(iter(dumps.values()))
    it0 = d0['items'][0]
    c = [it0['o'][0] - T['items'][0]['pos'][0], it0['o'][2] - T['items'][0]['pos'][2]]
    ref = [[[p[0] + c[0], p[1] + c[1]] for p in l] for l in T.get('ref_line', {}).get('lines', [])]
    if a.at:
        cx, cz = a.at; R = a.span or 15.0
    else:
        xs = [p[0] for p in d0['lap']]; zs = [p[2] for p in d0['lap']]
        cx, cz = (min(xs) + max(xs)) / 2, (min(zs) + max(zs)) / 2
        R = max(max(xs) - min(xs), max(zs) - min(zs)) / 2 + 3
    W = 1100
    im = Image.new('RGB', (W, W), (22, 26, 30)); dr = ImageDraw.Draw(im)
    P = lambda x, z: ((x - cx + R) / (2 * R) * W, (z - cz + R) / (2 * R) * W)
    for l in ref:
        dr.line([P(*p) for p in l], fill=(60, 220, 90), width=5)
    for r, d in dumps.items():
        dr.line([P(p[0], p[2]) for p in d['lap']], fill=COL.get(r, (200, 200, 200)), width=2)
    for n in d0['nodes']:
        if n['type'] == 'via':
            continue
        x, y = P(n['pos'][0], n['pos'][2])
        if n['type'] == 'mark':
            dr.polygon([(x, y - 9), (x - 8, y + 7), (x + 8, y + 7)], outline=(255, 90, 60))
            dr.text((x + 9, y - 6), '%d%s' % (n['slot'], (n.get('side') or '?')[0].upper()), fill=(255, 150, 120))
        else:
            dd = n.get('dir', [0, 0, 1]); hw = n.get('size', [1.5, 1])[0] / 2
            sx, sz = -dd[2], dd[0]
            dr.line([P(n['pos'][0] - sx * hw, n['pos'][2] - sz * hw), P(n['pos'][0] + sx * hw, n['pos'][2] + sz * hw)], fill=(255, 255, 255), width=3)
            dr.text((x + 6, y + 4), str(n['slot']), fill=(255, 255, 255))
    y = 8
    dr.text((8, y), '%s  green = organiser line   ' % a.slug + '  '.join('%s = %s' % (r, {'r3': 'magenta', 'r4': 'orange', 'r5': 'cyan'}.get(r, 'other')) for r in dumps), fill=(230, 230, 230))
    dr.text((8, W - 18), 'view %.1f m across, centre (%.1f, %.1f), north up' % (2 * R, cx, cz), fill=(200, 200, 200))
    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    im.save(a.out)
    print('saved', a.out)


if __name__ == '__main__':
    main()
