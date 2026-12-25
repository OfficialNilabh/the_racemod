"""Spreads the tracks over the courts and stands each one in its court.  assign.py -> placements.json {id: zone, turn (degrees in the court's frame), x, z (court's frame), clear}"""
import json, collections, math, numpy as np, time, concurrent.futures as cf
import place, warp
F = {r[0]: r for r in json.load(open('fits.json'))}
WANT = {'large': {'track': 21, 'field2': 20, 'field3': 17, 'tennis1': 8, 'tennis2': 7, 'hall': 8}, 'medium': {'futsal': 5, 'rink': 5, 'volley': 4, 'basket': 4, 'bowls': 4, 'three': 3, 'takraw': 3, 'pickle': 3, 'climb': 3, 'hall': 2, 'tennis1': 2, 'tennis2': 2},
        'small': {'hall': 6, 'padel': 4, 'tables': 2, 'pickle': 2, 'takraw': 2, 'three': 2, 'climb': 3, 'bowls': 2}}
# where small tracks may stand in a court (middle of the track, court's frame)
SPOTS = {'hall': [(-14, -13), (14, -13), (-14, 13), (14, 13), (0, -14), (0, 14), (0, 0)], 'padel': [(-5.5, -7), (5.5, 7), (5.5, -7), (-5.5, 7)], 'tables': [(-12, 0), (0, 0), (12, 0)], 'pickle': [(-6, 0), (6, 0)], 'takraw': [(-5, 4), (5, -4)], 'three': [(-6, 0), (6, 0)], 'climb': [(-8, 6), (8, 6)], 'bowls': [(-19, 19), (19, -19)]}
FIX = {'builtin_style_popup_4': 'rink', 'builtin_style_diy_1': 'tennis1', 'builtin_style_micro_5': 'futsal', 'builtin_style_whoop_4': 'climb', 'builtin_style_whoop_5': 'hall', 'builtin_racegow_2025_s5t3': 'tables', 'builtin_racegow_2025_s5t6': 'tables', 'builtin_style_led_3': 'bowls'}      # id: court, when it is chosen by hand
# the cell lattices (RGV pieces) keep to the world's axes, so the editor's cell grid fits them: they stand where the court does too
RGV = [i for i in place.T if sum(q['gate'] == 'RGV' for q in place.T[i]['items']) > 2]; FIX.update({i: 'padel' if i[-4:] in ('s5t2', 's5t4', 's6t2', 's6t6') else 'hall' for i in RGV})
from areas import CO, Z as ZN; A = {k: CO[ZN[k][0]]['a'] for k in place.AR}
def go(a):
    i, k, spot = a; r = None
    base = [round(90 * n - A[k], 3) for n in range(-3, 5)] if i in RGV else range(0, 360, 90)
    if spot is not None:
        for w in (2.5, 5, 9):
            r = place.run(i, [k], [1.0], 1, base, tidy=True, box=(spot[0] - w, spot[0] + w, spot[1] - w, spot[1] + w, *spot))[3][k]
            if r: break
    for t, m in ((range(0, 360, 15), True), (range(0, 360, 5), True), (range(0, 360, 5), False)):
        if not r or (spot is None and r['clear'] < 1. and place.T[i]['zone'] != 'small'):
            q = place.run(i, [k], [1.0], 1, t, tidy=True, mirror=m)[3][k]
            if q and (not r or q['clear'] > r['clear'] + .1): r = dict(q, mirror=m)
    return i, k, r
if __name__ == '__main__':
    t0 = time.time(); P = {}; N = collections.Counter(); S = collections.Counter()
    for z, W in WANT.items():
        ids = [i for i in F if F[i][2] == z]; need = {'large': 1.5, 'medium': 1.15, 'small': .6}[z]
        opt = {i: [k for k in W if F[i][3].get(k) and F[i][3][k]['s'] == 1 and F[i][3][k]['clear'] >= need] or [k for k in W if F[i][3].get(k) and F[i][3][k]['s'] == 1] for i in ids}; M = collections.Counter()
        fam = lambda i: ('_'.join(i.split('_')[1:3]) if 'style' in i else i.split('_')[1]); FM = collections.Counter()
        for i in sorted(ids, key=lambda i: (len(opt[i]), i)):
            k = FIX.get(i) or min(opt[i], key=lambda k: ((M[k] + .5) / W[k] + .25 * FM[fam(i), k], k)); M[k] += 1; FM[fam(i), k] += 1; P[i] = k
        print(z, dict(M))
    J = []
    for i, k in P.items():
        sp = None
        if F[i][2] == 'small': L = SPOTS[k]; sp = L[S[k] % len(L)]; S[k] += 1
        J.append((i, k, sp))
    with cf.ProcessPoolExecutor(14) as ex: R = list(ex.map(go, J))
    out = {}
    for i, k, r in R:
        if not r: print('NO PLACE', i, k); continue
        out[i] = dict(zone=k, **r)
    out['builtin_racegow_2026_s5t8'] = dict(zone='hall', s=1.0, clear=2.5, turn=0.0, x=.25, z=13.45)          # by hand: turned by 86 degrees on the pickleball court its line got a worse turn
    json.dump(out, open('placements.json', 'w'), indent=0, default=float); print(round(time.time() - t0), 's', len(out)); C = collections.Counter(round(min(v['clear'], 3), 0) for v in out.values()); print(C); print('without a free mirror image:', [i for i, v in out.items() if v.get('mirror') is False])
    for i, v in sorted(out.items(), key=lambda q: q[1]['clear'])[:25]: print(i, v)
