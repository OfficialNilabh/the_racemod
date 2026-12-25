"""Puts the remade basketball hoops into the race map, last step after make_map.py and cells.py:
  .venv/Scripts/python.exe hoop/put.py      changes out/the_racemod/the_racemod.glb
 one mesh per court (few draw calls), the board's glass in the park's own
clear material, a plain collision shape, and the baked pictures as KTX2 blocks like every other picture of the park."""
import sys, os, re, math
import numpy as np
from PIL import Image
H = os.path.dirname(os.path.abspath(__file__)).replace('\\', '/') + '/'
GAME = 'D:/ClaudeProjects/drone-gates/sports_map/hillpark/blender/game'
_a = math.radians(97.5)


def pictures():
    """name -> KTX2 bytes"""
    sys.path[:0] = [GAME]; import pics
    p = pics.Pics(H + 'ktx'); B = H + 'bake/HP/HP_'; orm = np.asarray(Image.open(B + 'ORM.png').convert('RGB'))
    p.put('hoop_c', lambda: Image.open(B + 'BaseColor.png').convert('RGB')); p.put('hoop_n', lambda: Image.open(B + 'Normal.png').convert('RGB'), 'normal'); p.put('hoop_r', lambda: Image.fromarray(orm), 'rough')
    out = {k: open(f, 'rb').read() for k, (f, _) in p.finish(['hoop_c', 'hoop_n', 'hoop_r']).items()}; sys.path.remove(GAME); return out


def places(all_, game, turn):
    """[(4x4 hoop axes (game order) -> turned map)] of the park's hoops, straight from their old stands"""
    S = []
    for i, m, T in all_(r'^Basketball hoop'):
        if not i['name'].endswith('stand'): continue
        M = np.asarray(i['M'], float); o, x, y = (game((M @ np.array([*p, 1.]))[:3]) for p in ((0, 0, 0), (1, 0, 0), (0, 0, 1))); o, x, y = turn(o), turn(x), turn(y); X, Y = x - o, y - o; Z = np.cross(X, Y); S.append(np.block([[np.stack([X, Y, Z], 1), o[:, None]], [np.zeros((1, 3)), 1]]))
    return S


def add(J, buf, all_, game, turn, reach=60.):
    """appends to the glTF J and its binary buf; returns the new buf"""
    parts, size = [buf], [len(buf)]; d = np.load(H + 'hoop.npz')
    def view(b, target=None):
        pad = -size[0] % 16; parts.append(np.zeros(pad, np.uint8)); size[0] += pad; v = dict(buffer=0, byteOffset=size[0], byteLength=len(b)); target and v.update(target=target); parts.append(np.frombuffer(b, np.uint8)); size[0] += len(b); J['bufferViews'].append(v); return len(J['bufferViews']) - 1
    def acc(a, kind, box=False):
        ix = kind == 'SCALAR'; a = np.ascontiguousarray(a, ('<u4' if a.max() > 65535 else '<u2') if ix else '<f4'); q = dict(bufferView=view(a.tobytes(), 34963 if ix else 34962), componentType={'<u4': 5125, '<u2': 5123, '<f4': 5126}[a.dtype.newbyteorder('<').str], count=len(a), type=kind)
        if box: q.update(min=[float(v) for v in a.min(0)], max=[float(v) for v in a.max(0)])
        J['accessors'].append(q); return len(J['accessors']) - 1
    T = {}
    for k, b in pictures().items(): J['images'].append(dict(bufferView=view(b), mimeType='image/ktx2', name='hp1_' + k)); J['textures'].append(dict(sampler=0, extensions=dict(KHR_texture_basisu=dict(source=len(J['images']) - 1)))); T[k] = dict(index=len(J['textures']) - 1)
    J['materials'].append(dict(name='hp1_hoop', pbrMetallicRoughness=dict(metallicFactor=1., roughnessFactor=1., baseColorTexture=T['hoop_c'], metallicRoughnessTexture=T['hoop_r']), normalTexture=T['hoop_n'])); mat = len(J['materials']) - 1; clear = next(i for i, m in enumerate(J['materials']) if m['name'] == 'hp1_clear_padel_indoor')
    def node(name, ms, pre, mat_):
        P, N, U, I, n = [], [], [], [], 0
        for M in ms: P.append(d[pre + 'P'] @ M[:3, :3].T + M[:3, 3]); N.append(d[pre + 'N'] @ M[:3, :3].T); U.append(d[pre + 'UV']); I.append(d[pre + 'I'].astype(np.int64) + n); n += len(P[-1])
        P = np.concatenate(P); at = np.round((P.min(0) + P.max(0)) / 2, 2); J['meshes'].append(dict(name=name, primitives=[dict(attributes=dict(POSITION=acc(P - at, 'VEC3', True), NORMAL=acc(np.concatenate(N), 'VEC3'), TEXCOORD_0=acc(np.concatenate(U), 'VEC2')), indices=acc(np.concatenate(I), 'SCALAR'), material=mat_)])); J['nodes'].append(dict(name=name, mesh=len(J['meshes']) - 1, translation=[float(v) for v in at]))
    S = places(all_, game, turn); left, G = list(range(len(S))), []
    while left:                                                  # hoops of one court go together
        g = [left.pop(0)]
        for i in g: q = [j for j in left if np.linalg.norm(S[i][:3, 3] - S[j][:3, 3]) < 34.]; g += q; left = [j for j in left if j not in q]
        G.append(g)
    nothing = next(i for i, m in enumerate(J['meshes']) if m['name'] == 'hp1_nothing'); print('hoops', len(S), 'in groups', [len(g) for g in G])
    for k, g in enumerate(G):
        ms = [S[i] for i in g]; node(f'hp1_hoop_n{k + 1}', ms, '', mat); node(f'hp1_hoop_n{k + 1}-collider', ms, 'c', mat)
        node(f'hp1_clear_hoop_n{k + 1}', ms, 'g', clear); J['nodes'].append(dict(name=f'hp1_clear_hoop_n{k + 1}-collider', mesh=nothing, translation=[52., -60., 0.]))      # the board is in the collision shape above
    J['scenes'][0]['nodes'] = list(range(len(J['nodes']))); parts.append(np.zeros(-size[0] % 4, np.uint8)); return np.concatenate(parts)


if __name__ == '__main__':
    import json, struct
    sys.path[:0] = [os.path.dirname(H[:-1])]
    import objects; objects.TURNED = True; from glb import Glb
    F = os.path.dirname(H[:-1]) + '/out/the_racemod/the_racemod.glb'; g = Glb(F); J = g.g; assert not any(n['name'].startswith('hp1_hoop') for n in J['nodes']), 'already in'
    buf = np.array(g.b[g.base:g.base + J['buffers'][0]['byteLength']]); buf = add(J, buf, objects.all_, objects.game, lambda p: np.asarray(p)); J['buffers'][0]['byteLength'] = len(buf); g.b._mmap.close()
    js = json.dumps(J, separators=(',', ':'), ensure_ascii=False).encode(); js += b' ' * (-len(js) % 4)
    with open(F + '.part', 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(buf))); f.write(struct.pack('<I4s', len(js), b'JSON')); f.write(js); f.write(struct.pack('<I4s', len(buf), b'BIN\0')); f.write(buf.tobytes()); f.flush(); os.fsync(f.fileno())
    os.replace(F + '.part', F); print(len(J['nodes']), 'nodes', os.path.getsize(F) >> 20, 'MB')
