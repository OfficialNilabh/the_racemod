"""Reads the race map park: every mesh node as world triangles, with its name, material and collision switches."""
import json, struct, os
import numpy as np
SRC = r'D:\ClaudeProjects\drone-gates\sports_map\hillpark\game\map\kowloon_tsai_park\kowloon_tsai_park.glb'
CT = {5120: 'i1', 5121: 'u1', 5122: '<i2', 5123: '<u2', 5125: '<u4', 5126: '<f4'}; W = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}

class Glb:
    def __init__(s, path=SRC):
        s.path = path; f = open(path, 'rb'); h = f.read(20); s.jlen, = struct.unpack_from('<I', h, 12); s.g = json.loads(f.read(s.jlen)); s.base = 20 + s.jlen + 8
        s.b = np.memmap(path, np.uint8, 'r')
    def acc(s, i):
        a = s.g['accessors'][i]; v = s.g['bufferViews'][a['bufferView']]; t = np.dtype(CT[a['componentType']]); w = W[a['type']]
        o = s.base + v.get('byteOffset', 0) + a.get('byteOffset', 0); st = v.get('byteStride', t.itemsize * w)
        return np.array(np.ndarray((a['count'], w), t, s.b, o, (st, t.itemsize)))
    def mat(s, nd):
        if 'matrix' in nd: return np.array(nd['matrix']).reshape(4, 4).T
        x, y, z, w = nd.get('rotation', [0, 0, 0, 1]); R = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])
        m = np.eye(4); m[:3, :3] = R * np.array(nd.get('scale', [1, 1, 1])); m[:3, 3] = nd.get('translation', [0, 0, 0]); return m
    def nodes(s):
        """(node index, name, material names, triangles (n,3,3) world)"""
        for i, nd in enumerate(s.g['nodes']):
            if 'mesh' not in nd: continue
            M = s.mat(nd); T = []; N = []
            for p in s.g['meshes'][nd['mesh']]['primitives']:
                v = s.acc(p['attributes']['POSITION']).astype(float) @ M[:3, :3].T + M[:3, 3]
                T.append(v[s.acc(p['indices'])[:, 0].astype(int)].reshape(-1, 3, 3)); N.append(s.g['materials'][p['material']]['name'])
            yield i, nd.get('name'), N, np.concatenate(T)
