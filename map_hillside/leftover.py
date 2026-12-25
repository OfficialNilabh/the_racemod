"""anything left standing where the removed nets were?"""
import objects, numpy as np; objects.TURNED = False
from make_map import gone, turn
from glb import Glb
import re, collections
B = collections.defaultdict(list)
for n, T in gone(): B[re.sub(r' · .*', '', n), tuple(np.round(T.mean((0, 1)) / 12))].append(turn(T).reshape(-1, 3))
B = {k: (np.concatenate(v).min(0), np.concatenate(v).max(0)) for k, v in B.items()}; C = collections.Counter(); g = Glb('out/the_racemod/the_racemod.glb')
for _, n, m, T in g.nodes():
    if n.endswith('-collider'): continue
    for k, (a, b) in B.items():
        q = ((T.min(1) >= a - .05) & (T.max(1) <= b + .05)).all(1) & (T.max((1, 2)) > 0) & (T[..., 1].max(1) > a[1] + .15)
        if q.any(): C[(k[0], n, tuple(T[q].mean((0, 1)).round(1)))] += int(q.sum())
print(C)
