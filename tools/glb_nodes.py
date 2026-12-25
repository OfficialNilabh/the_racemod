"""Lists the nodes of a GLB (name, position, scale): python glb_nodes.py <file.glb> [max_rows]"""
import struct, json, collections, sys, os
path = sys.argv[1]
rows = int(sys.argv[2]) if len(sys.argv) > 2 else 20
f = open(path, 'rb')
f.read(12)
n, t = struct.unpack('<I4s', f.read(8))
j = json.loads(f.read(n))
nodes = j.get('nodes', [])
print(os.path.basename(path), 'nodes', len(nodes), 'meshes', len(j.get('meshes', [])))
print('materials', [m.get('name') for m in j.get('materials', [])][:14])
c = collections.Counter(''.join(ch for ch in nd.get('name', '') if not ch.isdigit()).rstrip('._') for nd in nodes)
print(c.most_common(30))
for nd in nodes[:rows]:
    print('  ', nd.get('name'), [round(v, 2) for v in nd.get('translation', [0, 0, 0])], [round(v, 2) for v in nd.get('scale', [1, 1, 1])])
xs = [nd['translation'][0] for nd in nodes if 'translation' in nd]
zs = [nd['translation'][2] for nd in nodes if 'translation' in nd]
if xs:
    print('extent x', round(min(xs), 1), round(max(xs), 1), 'z', round(min(zs), 1), round(max(zs), 1))
