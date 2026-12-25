"""The park's own objects (names, places, triangles) in game coordinates, from the export's working file."""
import pickle, math, re
import numpy as np
D = 'D:/ClaudeProjects/drone-gates/sports_map/hillpark/game/work/kowloon_tsai_park/'
_a = math.radians(97.5); R = np.array([[math.cos(_a), -math.sin(_a), 0], [math.sin(_a), math.cos(_a), 0], [0, 0, 1]])
_d = pickle.load(open(D + 'geo.pkl', 'rb'))
_t = math.radians(5.6); _C, _S = math.cos(_t), math.sin(_t)   # the race map is turned by this much (make_map.TURN)
TURNED = True
def game(P):
    P = np.asarray(P, float) @ R.T; P = np.stack([P[..., 0], P[..., 2], -P[..., 1]], -1)
    return np.stack([P[..., 0] * _C + P[..., 2] * _S, P[..., 1], -P[..., 0] * _S + P[..., 2] * _C], -1) if TURNED else P
def all_(rx=None):
    for i in _d['inst']:
        if rx is None or re.search(rx, i['name'] + ' | ' + i['unit'] + ' | ' + i['coll'], re.I):
            m = _d['meshes'][i['mesh']]; yield i, m, game(m['V'] @ i['M'][:3, :3].T + i['M'][:3, 3])[m['T']]
