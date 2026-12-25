"""Takes the basketball hoop out of the exported house (read only) into hoop/src.npz and its textures."""
import sys, os, json, numpy as np
sys.path.insert(0, 'D:/ClaudeProjects/zone-racemod/map_kowloon')
from glb import Glb
SRC = 'D:/SteamLibrary/steamapps/common/The Zone FPV/custom_maps/BaldwellsHouse/BaldwellsHouse.glb'; H = os.path.dirname(os.path.abspath(__file__)) + '/'
g = Glb(SRC); J = g.g; nd = next(n for n in J['nodes'] if n.get('name') == 'BasketballHoop'); print(nd, J['meshes'][nd['mesh']])
p = J['meshes'][nd['mesh']]['primitives'][0]; out = {k: g.acc(v) for k, v in p['attributes'].items()}; out['I'] = g.acc(p['indices'])[:, 0]
np.savez(H + 'src.npz', **out); m = J['materials'][p['material']]; print(json.dumps(m, indent=1))
def tex(i):
    t = J['textures'][i]; s = t.get('source', (t.get('extensions') or {}).get('EXT_texture_webp', {}).get('source')); im = J['images'][s]; v = J['bufferViews'][im['bufferView']]; o = g.base + v.get('byteOffset', 0)
    return im.get('name'), im['mimeType'], bytes(g.b[o:o + v['byteLength']])
pb = m['pbrMetallicRoughness']
for role, t in (('base', pb.get('baseColorTexture')), ('orm', pb.get('metallicRoughnessTexture')), ('normal', m.get('normalTexture')), ('occ', m.get('occlusionTexture')), ('emit', m.get('emissiveTexture'))):
    if t: n, mt, b = tex(t['index']); f = H + 'src_' + role + {'image/png': '.png', 'image/jpeg': '.jpg', 'image/webp': '.webp'}[mt]; open(f, 'wb').write(b); print(role, n, mt, len(b), t)
P = out['POSITION']; print('bbox', P.min(0), P.max(0), {k: v.shape for k, v in out.items()})
