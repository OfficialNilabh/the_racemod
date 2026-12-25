"""The tracks that are too long for a court: the largest size they keep, looked for finely, and with up to a quarter more room in one direction than in the other."""
import json, numpy as np, time, concurrent.futures as cf
import place
def go(a):
    i, k, small = a; T0 = [r for r in F if r[0] == i][0][3][k]; s0 = T0['s'] if T0 else .4; best = None
    sc = [round(x, 3) for x in np.arange(min(1, s0 + .1), s0 - .03, -.02)]
    if s0 >= .95: sc = [1.0] + sc
    r = place.run(i, [k], sc, 1, range(0, 360, 5), small=small)[3][k]
    if r and r['s'] < .82:
        b = r['s']
        for ratio in (1.12, 1.25):
            for ax in (0, 1):
                C = [[c * ratio ** .5, c / ratio ** .5] if ax == 0 else [c / ratio ** .5, c * ratio ** .5] for c in np.arange(b + .12, b + .015, -.02)]; q = place.run(i, [k], [c for c in C if max(c) <= 1], 1, range(0, 360, 5), small=small)[3][k]
                if q and np.sqrt(np.prod(q['s'])) > np.sqrt(np.prod(np.atleast_1d(r['s']) * np.ones(2))) + .012: r = q
    return i, k, small, r
F = json.load(open('fits.json'))
if __name__ == '__main__':
    t0 = time.time(); J = []
    for i, c, z, o in F:
        if z != 'large': continue
        for k in ('field', 'basketball', 'volley'):
            if o[k] and o[k]['s'] < 1 and o[k]['s'] >= max(v['s'] for v in o.values() if v) - .1: J.append((i, k, False)); J += [(i, k, True)] if 'fai' in i else []
    with cf.ProcessPoolExecutor(20) as ex: R = list(ex.map(go, J))
    json.dump(R, open('refine.json', 'w')); print(round(time.time() - t0), 's')
    for r in sorted(R, key=lambda r: np.sqrt(np.prod(np.atleast_1d(r[3]['s']) * np.ones(2))) if r[3] else 0): print(r[0][8:], r[1], 'small gates' if r[2] else '', r[3])
