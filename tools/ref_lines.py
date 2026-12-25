"""Racing lines drawn on the track references, in each layout's sheet frame (layout units), written to
research/tracks/<slug>/ref_line.json as {"lines": [[[x, y], ...], ...], "source": str, "kind": "vector"|"raster"}.
The guide follows them where they exist (owner 2026-12-17: "if the track reference has line follow them").

JDL: the blue vector path of the organiser's course PDF (already extracted to work/audit_C/x/<key>.json, in PDF
points), mapped with the same grid transform as the layout (work/research_B/cfg/jdl_*.json).
usage: ref_lines.py jdl"""
import json, math, os, sys, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESEARCH = os.path.join(ROOT, 'research', 'tracks')


def resample(line, step):
    out = [line[0]]
    acc = 0.0
    for a, b in zip(line, line[1:]):
        d = math.dist(a, b)
        while acc + d >= step:
            t = (step - acc) / d if d > 0 else 0.0
            a = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
            out.append(a)
            d = math.dist(a, b)
            acc = 0.0
        acc += d
    out.append(line[-1])
    return [[round(p[0], 3), round(p[1], 3)] for p in out]


def jdl():
    xdir = os.path.join(ROOT, 'work', 'audit_C', 'x')
    for cfgf in sorted(glob.glob(os.path.join(ROOT, 'work', 'research_B', 'cfg', 'jdl_*.json'))):
        cfg = json.load(open(cfgf, encoding='utf8'))
        tag = os.path.basename(cfgf)[4:-5]              # 2025_r5
        key = tag.upper().replace('_R', '_R')           # 2025_R5
        xf = os.path.join(xdir, key + '.json')
        slugs = [d for d in os.listdir(RESEARCH) if d.startswith('jdl_' + tag + '_') or d == 'jdl_' + tag]
        if not os.path.exists(xf) or len(slugs) != 1:
            print('skip', tag, slugs)
            continue
        X = json.load(open(xf))
        k = cfg['m_per_pt']; ox, oy = cfg['origin_pt']; rot = math.radians(cfg.get('rot_deg', 0))

        def tm(p):
            dx, dy = p[0] - ox, p[1] - oy
            return (k * (dx * math.cos(-rot) - dy * math.sin(-rot)), k * (dx * math.sin(-rot) + dy * math.cos(-rot)))
        line = [tm(p) for p in X['line']]
        out = {'kind': 'vector', 'source': 'blue racing line, vector path of the organiser course PDF (%s)' % key,
               'lines': [resample(line, 0.25)]}
        lay = json.load(open(os.path.join(RESEARCH, slugs[0], 'layout.json'), encoding='utf8'))
        # check: every flag of the layout should sit close to the drawn line
        ds = []
        for e in lay['elements']:
            if e.get('type') == 'flag' and e.get('x') is not None:
                ds.append(min(math.dist((e['x'], e['y']), p) for p in line))
        json.dump(out, open(os.path.join(RESEARCH, slugs[0], 'ref_line.json'), 'w'))
        print('%-28s %4d pts  flag->line mean %.2f max %.2f m' % (slugs[0], len(out['lines'][0]), sum(ds) / max(len(ds), 1), max(ds or [0])))


if __name__ == '__main__':
    {'jdl': jdl}[sys.argv[1]]()
