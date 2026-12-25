"""racemod_zones.json of the race map: the courts of Kowloon Tsai Park that carry tracks.    zones.py -> out/the_racemod/racemod_zones.json, zones.txt
Every place: middle, size and turn of the court ("half" metres along and across, "yaw" degrees about +Y), its floor, a roof if it has one, how a
track is mirrored in it, where the menu camera looks from, where the scoreboard stands."""
import json, math, pickle, numpy as np
from wide import courts; from areas import Z, lay, unlay; from place import IN, MID; import nav
B = np.load('nav.npz')['B']; F = B.astype(np.float32) * nav.S; W = np.load('wide.npz'); OCC, WLO = W['occ'], W['lo']; AR = pickle.load(open('areas.pkl', 'rb')); Q = {q['no']: q for q in courts()}
G = {'5inch': (3.048, 1.524), 'micro': (1.524, .762), 'whoop': (.3048, .1524)}
# LIFT: boards behind a fence stand higher, so the list is read over it (metres).
# id in the file, court, drone, name. large, medium and small are the homes of the three drone sizes (tracks people made stand there).
L = [('large', 'field2', '5inch', 'Football pitch'), ('medium', 'futsal', 'micro', 'Futsal court'), ('small', 'hall', 'whoop', 'Pearl Hall'), ('track', 'track', '5inch', 'Running track'), ('field3', 'field3', '5inch', 'South pitch'),
     ('tennis1', 'tennis1', '5inch', 'Tennis courts'), ('tennis2', 'tennis2', '5inch', 'Upper tennis courts'), ('basket', 'basket', 'micro', 'Basketball courts'), ('rink', 'rink', 'micro', 'Roller rink'), ('volley', 'volley', 'micro', 'Volleyball courts'),
     ('three', 'three', 'micro', '3x3 courts'), ('pickle', 'pickle', 'micro', 'Pickleball courts'), ('takraw', 'takraw', 'micro', 'Sepak takraw courts'), ('bowls', 'bowls', 'micro', 'Skate bowls'), ('climb', 'climb', 'micro', 'Climbing arena'),
     ('padel', 'padel', 'whoop', 'Padel courts'), ('tables', 'tables', 'whoop', 'Table tennis pavilion')]
ID = {n: i for i, n, _, _ in L}; ROOF = {'hall': 9., 'tables': 3.4}; LIFT = {'futsal': 2.1, 'padel': 1.}; PALE = ('rink', 'climb', 'bowls', 'pickle', 'three'); r3 = lambda v: [round(float(x), 3) for x in v]
def free(c, u, hw, hh, d):
    """nothing in the box round c (half width hw along u, half height hh, half depth d)?"""
    n = np.array([-u[2], 0, u[0]]); a, b, e = np.meshgrid(np.arange(-hw, hw + .1, .25), np.arange(-hh, hh + .1, .25), np.arange(-d, d + .1, .25), indexing='ij'); p = c + a[..., None] * u + b[..., None] * np.array([0, 1, 0]) + e[..., None] * n
    i = ((p - WLO) / .5).astype(int); return not OCC[tuple(np.moveaxis(i, -1, 0))].any()
def ground(p, top):
    i, k = ((p[[0, 2]] - WLO[[0, 2]]) / .5).astype(int); j = int((top - WLO[1]) / .5); c = np.flatnonzero(OCC[i, :j, k]); return WLO[1] + (c[-1] + 1) * .5 if len(c) else None
def board(k, c, q, fl):
    """beside the court, looking at it, clear of everything; the middle of a side first"""
    big = max(q[1] - q[0], q[3] - q[2]); w = float(np.clip(big * .11, 4.5, 11)); best = None
    if k == 'hall':
        for y in (6.6, 7.2, 5.8):
            for s, yaw in (((0, y, q[3] - .3), 0), ((0, y, q[2] + .3), 180), ((q[0] + .3, y, 0), 90), ((q[1] - .3, y, 0), -90)):
                p = unlay(np.array(s, float), c); p[1] = fl + y; u = np.array([math.cos(math.radians(yaw + c['a'])), 0, -math.sin(math.radians(yaw + c['a']))])
                n = np.array([math.sin(math.radians(yaw + 180 + c['a'])), 0, math.cos(math.radians(yaw + 180 + c['a']))])
                if best is None and free(p + n * .5, u, 4, 2.3, .1): best = dict(pos=r3(p), yaw=round((yaw + 180 + c['a'] + 180) % 360 - 180, 2), width=8., post=False)
        return best
    # yaw of the board: its picture faces +Z of itself
    for out in (1.2, 2., 3., 4.5, 6., 8., 11., 14.):
        for f in (0, .12, -.12, .25, -.25, .38, -.38):
            for side in ((0, q[2] - out, 0), (0, q[3] + out, 180), (q[0] - out, 0, 90), (q[1] + out, 0, -90)):
                x, z, yaw = side; x += f * (q[1] - q[0]) if yaw in (0, 180) else 0; z += f * (q[3] - q[2]) if yaw in (90, -90) else 0; p = unlay(np.array([x, 0, z], float), c); g = ground(p, fl + 3)
                if g is None or abs(g - fl) > (.6 if k == 'bowls' else 2.5): continue        # not on the ramp round the skate bowls
                hh = w * .29; t = math.radians(yaw + c['a']); u = np.array([math.cos(t), 0, -math.sin(t)]); p[1] = max(g, fl) + 2.2 + hh
                if not free(p, u, w / 2 + .4, hh + .3, .6) or not free(np.array([p[0], g + 1.5, p[2]]), u, w * .3, .7, .4): continue
                n = np.array([math.sin(t), 0, math.cos(t)]); see = 99.
                for d in np.arange(2, 16, 1.): see = min(see, nav.clear(F, *(p + n * d)))
                s = out + abs(f) * 8 + (3 if yaw in (90, -90) else 0) + (6 if see < .4 else 0)
                if best is None or s < best[0]: best = (s, dict(pos=r3(p), yaw=round((yaw + c['a'] + 180) % 360 - 180, 2), width=round(w, 1), post=True))
    if best and k in LIFT: best[1]['pos'][1] = round(best[1]['pos'][1] + LIFT[k], 3)
    return best and best[1]
def camera(k, c, q, fl, face):
    """the side the menu looks from: where the picture of the scoreboard (turned to `face`) can be seen behind the track"""
    l, w = q[1] - q[0], q[3] - q[2]; m = unlay(np.array([(q[0] + q[1]) / 2, 0, (q[2] + q[3]) / 2]), c); m[1] = fl; best = None
    if k in ROOF:
        y = 7. if k == 'hall' else 2.4; cand = [(unlay(np.array([sx * (l / 2 - (4 if k == 'hall' else -5)), 0, sz * (w / 2 - (4 if k == 'hall' else -5))]), c) + [0, fl - c['c'][1] + y, 0]) for sx in (1, -1) for sz in (1, -1)]; look = m + [0, 1., 0]
        for p in cand:
            s = nav.seg(F, p, look + (p - look) * .1, .3); e = p - m; s = min(s, 1.5) + 2 * (e[0] * math.sin(math.radians(face)) + e[2] * math.cos(math.radians(face))) / math.hypot(e[0], e[2])
            if best is None or s > best[0]: best = (s, p, look, 80. if k == 'hall' else 70.)
        return best
    R = math.hypot(l, w) / 2 / math.tan(math.radians(27.5)) * .82
    for i, yaw in enumerate((0, 20, -20, 40, -40, 65, -65, 90, -90, 180)):
        for pitch in (36, 45, 55):
            t = math.radians(yaw + face); b = np.array([math.sin(t) * math.cos(math.radians(pitch)), math.sin(math.radians(pitch)), math.cos(t) * math.cos(math.radians(pitch))]); s = nav.seg(F, m + b * 3, m + b * R, .8); s = min(s, 6) - i * .35 - (pitch - 36) * .08 - (9 if s <= 0 else 0)
            if best is None or s > best[0]: best = (s, m + b * R, m, 55.)
    return best
if __name__ == '__main__':
    Zs = {}; T = []
    for id_, k, cls, title in L:
        c = Q[Z[k][0]]; q = IN[k]; fl = AR[k]['h']; hx, hz = c['l'] / 2, c['w'] / 2
        if k == 'hall': hx = hz = 28.6
        t = math.radians(c['a']); ex, ez = abs(hx * math.cos(t)) + abs(hz * math.sin(t)), abs(hx * math.sin(t)) + abs(hz * math.cos(t)); m = c['c']; top = fl + ROOF.get(k, 30.)
        # the start pad place: at one end, looking down the court
        sp = unlay(np.array([q[0] + min(6., (q[1] - q[0]) * .15), 0, 0]), c); sp[1] = fl; b = board(k, c, q, fl); cam = camera(k, c, q, fl, b['yaw'])
        d = dict(label=title, title=title, drone_class=cls, grid=G[cls][0], fine_grid=G[cls][1], bounds=dict(min=r3([m[0] - ex, fl, m[2] - ez]), max=r3([m[0] + ex, top, m[2] + ez])), yaw=round((c['a'] + 90) % 180 - 90, 3), half=[round(hx, 2), round(hz, 2)], ground_y=round(fl, 4),
                 mirror='court' if k in MID else 'track', camera=dict(pos=r3(cam[1]), look_at=r3(cam[2]), fov=cam[3]), spawn=dict(pos=r3(sp), yaw=round((c['a'] - 90 + 180) % 360 - 180, 2)), lights=[])
        if k in ROOF: d['ceiling'] = round(top, 3)
        if k == 'climb': d['roof'] = round(fl + 7.5, 3)          # its canopy stands 9 to 13 m over the floor: left out of the builder's flat views
        if id_ in PALE: d['pale'] = True                         # light floor: the racing line gets a dark outline
        if b: d['board'] = b
        Zs[id_] = d; T.append('%-8s %-22s yaw %6.1f half %5.1f %5.1f floor %.3f camera clear %.1f board %s' % (id_, title, d['yaw'], hx, hz, fl, cam[0], b))
    J = dict(version=2, map='the_racemod', zones=Zs, map_bounds=None, notes=dict(coords='metres, x east, y up, z south; a place\'s bounds are the box round its turned court', yaw='degrees about +Y; the court\'s long side runs along its own x', mirror='court: a mirrored track is mirrored about the middle of the court; track: about its own middle',
             ceiling='height of the roof tracks stay under', source='Kowloon Tsai Park, laid out after OpenStreetMap, (c) OpenStreetMap contributors')); J.pop('map_bounds'); J['map'] = dict(min=[-300., -4., -205.], max=[245., 92., 155.])
    json.dump(J, open('out/the_racemod/racemod_zones.json', 'w', encoding='utf8'), indent=1); open('zones.txt', 'w', encoding='utf8').write('\n'.join(T)); print('\n'.join(T))
