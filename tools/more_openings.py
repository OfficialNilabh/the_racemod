"""Every way through a gate belongs in the catalogue (owner 2026-12-25: "the 3 stack mck and cubes are treated as one gate i wanna add the other
gates to the race order too. also look for other discrepancies like that"). The measured openings keep their numbers (tracks use them); added after them:
  cubes            a square on each face, on the face itself (they all sat in the cube's middle, one on top of the other, so only one could be picked),
                   and the one on top; whoop, pop-up, tube and PVC cubes had only their front
  dive / launch    the four sides under the frame
  raised gates     the space under them
build_catalog.py calls extend(); by itself it brings the catalogue on disk up to date:  python tools/more_openings.py
tools/check_openings.py counts the openings of every model against the result."""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
CUBES = ('C27h', 'C27i', 'C27j', 'C27k', 'C27g', 'C31e', 'C31f', 'C32e', 'C33c', 'A03a', 'A03b', 'C21b', 'A03c', 'D02c')
DIVE = ('C07', 'C08', 'C22i') + tuple('Z%s%s' % (k, p) for k in 'PCWRNKYOL' for p in 'DL')
RAISED = ('C04a', 'C04b', 'C17', 'C29b', 'C24e')
# (where, size) is measured on the model by check_openings.holes()

def op(c, n, size, shape='rect', depth=.1):
    up = [0.0, 1.0, 0.0] if abs(n[1]) < .5 else [0.0, 0.0, 1.0]
    return dict(center=[round(float(v), 4) for v in c], normal=[float(v) for v in n], up=up, size=[round(float(v), 3) for v in size], shape=shape, depth=round(float(depth), 3), more=True)

def extend(gates):
    import check_openings as co
    changed = []
    for g in gates:
        i = g['id']
        if not g['openings'] or i not in CUBES + DIVE + RAISED or any(o.get('more') or o.get('face') for o in g['openings']): continue
        T = co.tris(i); lo, hi = g['aabb'][:3], g['aabb'][3:]; least = co.MIN.get(g['class'], .5) * .8; old = g['openings']
        front, side, top = co.holes(T, 2, least, True), co.holes(T, 0, least, True), co.holes(T, 1, least, False)
        cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
        if i in CUBES:
            level = sorted({round(o['center'][1], 2) for o in old}); o0 = old[0]; new = []; assert len(front) == len(side) == len(level) and len(top) == 1, i
            tx, tz = ((hi[0] - lo[0]) - top[0][2]) / 4, ((hi[2] - lo[2]) - top[0][3]) / 4          # half a bar: the face's own plane
            faces = {(0, -1): (cx, lo[2] + tz), (0, 1): (cx, hi[2] - tz), (-1, 0): (lo[0] + tx, cz), (1, 0): (hi[0] - tx, cz)}
            def at(o, n):
                q = dict(o); x, z = faces[n]; q.update(center=[round(x, 4), o['center'][1], round(z, 4)], normal=[float(n[0]), 0.0, float(n[1])], depth=round(2 * tz, 3), face=True)
                if n[0]:                                                                           # a side's own size, where it is not a square cube
                    s = min(side, key=lambda h: abs(h[1] - o['center'][1])); f = min(front, key=lambda h: abs(h[1] - o['center'][1]))
                    if abs(s[2] - f[2]) > .05 or abs(s[3] - f[3]) > .05: q['size'] = [s[2], s[3]]
                return q
            if len(old) == len(level):                                                             # only the front was known
                new = [at(o, (0, -1)) for o in old] + [at(o, n) for o in old for n in ((-1, 0), (0, 1), (1, 0))]
            else: new = [at(o, (round(o['normal'][0]), round(o['normal'][2]))) for o in old]
            b = max(o['center'][1] + o['size'][1] / 2 for o in new)
            new.append(op([cx, (b + min(hi[1], b + 4 * tz)) / 2, cz], [0, 1, 0], [top[0][2] + .01, top[0][3] + .01], depth=2 * tz)); g['openings'] = new
        elif i in DIVE:
            assert len(front) == 1 and len(side) == 1, i; h = min(front[0][3], side[0][3]); w = front[0][2] + .01; bar = .022 if hi[1] > 3 else .16
            sw = min(side[0][2], hi[2] - lo[2] - 2 * bar)
            g['openings'] = old + [op([cx, h / 2, lo[2] + bar], [0, 0, -1], [w, h]), op([lo[0] + bar, h / 2, cz], [-1, 0, 0], [sw, h]), op([cx, h / 2, hi[2] - bar], [0, 0, 1], [w, h]), op([hi[0] - bar, h / 2, cz], [1, 0, 0], [sw, h])]
        else:
            u = [f for f in front if all(abs(f[1] - o['center'][1]) > .3 for o in old if abs(o['normal'][2]) > .5)]; assert len(u) == 1, (i, front); u = u[0]
            z = min(old, key=lambda o: -abs(o['normal'][2]))['center'][2]; g['openings'] = old + [op([u[0], u[1], z], [0, 0, -1], [u[2] + .01, u[3] + .01])]
        changed.append((i, len(old), len(g['openings'])))
    return changed

if __name__ == '__main__':
    import check_openings as co
    p = os.path.join(co.G, 'catalog.json'); C = json.load(open(p, encoding='utf8')); r = extend(C['gates']); json.dump(C, open(p, 'w', encoding='utf8'), indent=1)
    print(len(r), 'pieces:', r)
    for g in C['gates']:
        if g['id'] in ('C27h', 'C27g', 'A03a', 'C21b', 'ZRD', 'C22i', 'C04b', 'C17', 'C29b', 'C24e', 'C33c', 'C31e'): print(g['id'], [round(v, 2) for v in g['aabb']]); [print('    ', k, o['center'], o['normal'], o['size'], o['shape']) for k, o in enumerate(g['openings'])]
