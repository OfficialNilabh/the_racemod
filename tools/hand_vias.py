"""Hand-set racing-line points read off an organiser's drawing (recheck 2026-12-19), written to
research/tracks/<slug>/hand_vias.json for make_tracks.py: {"source", "vias": [{"after_n", "sheet": [x, y], "y"}]}.

Each point is given in the layout's sheet frame after the sheet number of the pass it follows. Its height is taken
from the current guide line (work/lines/guide_<slug>.json from tests/dump_lines.gd) at the nearest point in plan,
unless given as a third number. "after_n" may be a flag or a gate; a pass flown twice uses its last pass unless the
number is written "n!" (first pass).
usage: hand_vias.py <slug> "<after_n>:x,y[,h]; ..." [source text] [arc_off_n,...]   (an empty list removes the file)"""
import json, math, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import make_tracks


def main():
    slug, spec_s = sys.argv[1], sys.argv[2]
    source = sys.argv[3] if len(sys.argv) > 3 else 'organiser drawing'
    out = '%s/research/tracks/%s/layout.json' % (ROOT, slug)
    lay = json.load(open(out, encoding='utf8'))
    spec = next(s for s in make_tracks.TRACKS if s['slug'] == slug)
    place, _ = make_tracks.sheet_place(spec, lay)
    hf = '%s/research/tracks/%s/hand_vias.json' % (ROOT, slug)
    items = [p.strip() for p in spec_s.split(';') if p.strip()]
    if not items:
        if os.path.exists(hf):
            os.remove(hf)
        print('removed', hf)
        return
    T = json.load(open('%s/godot/racemod/tracks/%s.json' % (ROOT, slug), encoding='utf8'))
    D = json.load(open('%s/test/audit/builtin_%s.json' % (ROOT, slug), encoding='utf8'))
    c = [D['items'][0]['pos'][k] - T['items'][0]['pos'][k] for k in range(3)]
    gl = '%s/work/lines/guide_%s.json' % (ROOT, slug)
    pts = json.load(open(gl, encoding='utf8'))['pts'] if os.path.exists(gl) else []
    vias = []
    for it in items:
        n_s, xy = it.split(':')
        q = [float(t) for t in xy.split(',')]
        e, n = place(q[0], q[1])
        if len(q) > 2:
            h = q[2]
        elif pts:
            w = (e + c[0], -n + c[2])
            best = min(pts, key=lambda p: (p[0] - w[0]) ** 2 + (p[2] - w[1]) ** 2)
            h = best[1] - c[1]
        else:
            h = 1.5
        v = {'after_n': int(n_s.rstrip('!')), 'sheet': [q[0], q[1]], 'y': round(h, 2)}
        if n_s.endswith('!'):
            v['pass'] = 'first'
        vias.append(v)
    doc = {'source': source, 'vias': vias}
    if len(sys.argv) > 4 and sys.argv[4]:
        doc['arc_off_n'] = [int(k) for k in sys.argv[4].split(',')]
    json.dump(doc, open(hf, 'w', encoding='utf8'), indent=1, ensure_ascii=False)
    print('%s: %d points -> %s' % (slug, len(vias), hf))
    for v in vias:
        print('  after %s  sheet %s  y %.2f' % (v['after_n'], v['sheet'], v['y']))


if __name__ == '__main__':
    main()
