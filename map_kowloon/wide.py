"""wide.npz: the whole park in half-metre cells (1 solid, 2 leaves), for the plan and for the menu camera; plan.png with the courts"""
import numpy as np, cv2, json, math
from glb import Glb
from field import raster
from make_map import turn, SRC
import os
H = .5; LO = np.array([-420., -20., -480.]); HI = np.array([300., 100., 240.])
def courts():
    L = json.load(open(os.path.dirname(os.path.dirname(os.path.dirname(SRC))) + '/courts.json', encoding='utf8'))['maps']['kowloon_tsai_park']['courts']; from make_map import TURN
    return [dict(no=q['no'], name=q['name'], c=turn(np.array(q['centre'])), l=q['length'], w=q['width'], a=q['long_side_against_x_deg'] + TURN) for q in L]
if __name__ == '__main__':
    N = np.round((HI - LO) / H).astype(int); occ = np.zeros(N, np.uint8); g = Glb('out/the_racemod/the_racemod.glb'); L = list(g.nodes()); soft = {n[:-9] for _, n, _, _ in L if n.endswith('-collider')}; ext = []
    for _, n, m, T in L:
        if n.endswith('-collider'): continue
        if '_far' not in n: ext.append((T.min((0, 1)), T.max((0, 1))))
        k = (T.max(1) > LO).all(1) & (T.min(1) < HI).all(1); T = T[k]
        if len(T): raster(T.astype(np.float64), occ, 2 if n in soft and '_far' not in n else 1, LO, H)
    print('near parts reach', np.min([e[0] for e in ext], 0).round(), np.max([e[1] for e in ext], 0).round()); np.savez_compressed('wide.npz', occ=occ, lo=LO, h=H)
    s = (occ > 0); topy = N[1] - 1 - np.argmax(s[:, ::-1], 1); hgt = np.where(s.any(1), LO[1] + (topy + 1) * H, np.nan); I, K = np.indices(hgt.shape); kind = occ[I, topy, K]
    c = cv2.applyColorMap(np.clip((np.nan_to_num(hgt) + 10) / 60 * 255, 0, 255).astype(np.uint8), cv2.COLORMAP_TURBO).astype(float) * .6 + 90; gx, gz = np.gradient(np.nan_to_num(hgt), H); c *= np.clip(1 - (gx + gz) * .25, .4, 1.4)[..., None]; c[kind == 2] = c[kind == 2] * .4 + np.array([30, 90, 30])
    img = np.clip(c, 0, 255).astype(np.uint8).transpose(1, 0, 2).copy(); P = lambda x, z: (int((x - LO[0]) / H), int((z - LO[2]) / H))
    for k in range(-400, 300, 50): cv2.line(img, P(k, LO[2]), P(k, HI[2]), (255,) * 3, 1); cv2.putText(img, str(k), (P(k, 0)[0] + 2, 12), 0, .45, (0, 0, 0), 1); cv2.line(img, P(LO[0], k), P(HI[0], k), (255,) * 3, 1); cv2.putText(img, str(k), (2, P(0, k)[1] - 2), 0, .45, (0, 0, 0), 1)
    for q in courts():
        a = math.radians(q['a']); u = np.array([math.cos(a), -math.sin(a)]) * q['l'] / 2; v = np.array([math.sin(a), math.cos(a)]) * q['w'] / 2; b = q['c'][[0, 2]]
        cv2.polylines(img, [np.array([P(*(b + i * u + j * v)) for i, j in ((1, 1), (1, -1), (-1, -1), (-1, 1))])], True, (0, 0, 255), 2); cv2.putText(img, '%d' % q['no'], P(*(b - [6, -4])), 0, .7, (0, 0, 0), 2); print(q['no'], q['name'], q['c'].round(1), q['l'], q['w'], round((q['a'] + 90) % 180 - 90, 1))
    cv2.imwrite('plan.png', img)
