"""Every gate of the baked set vs what the game has (owner 2026-12-17: "check every icon and every mesh they should be
the same"): triangle count and bounds of each baked gate, compared with godot/racemod/gates/catalog.json (made from
the glTF exports). Writes work/audit_baked.json; prints MISMATCH lines.

  blender -b D:/ClaudeProjects/drone-gates/zone_gates_baked.blend --python tools/audit_baked_vs_export.py"""
import bpy, json
from mathutils import Vector
CAT = 'D:/ClaudeProjects/zone-racemod/godot/racemod/gates/catalog.json'
OUT = 'D:/ClaudeProjects/zone-racemod/work/audit_baked.json'
cat = {e['id']: e for e in json.load(open(CAT, encoding='utf8'))['gates']}
res = {}
for c in bpy.data.collections:
    roots = [o for o in c.objects if o.type == 'EMPTY' and o.parent is None]
    vis = [o for o in c.objects if o.type == 'MESH' and not o.hide_viewport and not o.hide_render]
    if not roots or len(vis) != 1:
        continue
    gid = c.name.split('_')[0]
    o, root = vis[0], roots[0]
    inv = root.matrix_world.inverted()
    pts = [inv @ (o.matrix_world @ Vector(b)) for b in o.bound_box]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    g = [lo[0], lo[2], -hi[1], hi[0], hi[2], -lo[1]]          # Blender -> Godot (x, z, -y)
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
    res[gid] = dict(tris=tris, aabb=[round(v, 3) for v in g])
    e = cat.get(gid)
    if e is None:
        print('NOT_IN_GAME', gid, flush=True)
        continue
    da = max(abs(a - b) for a, b in zip(g, e['aabb']))
    dt = abs(tris - int(e.get('tris', 0))) / max(1, tris)
    if da > 0.02 or dt > 0.02:
        print('MISMATCH %s aabb_diff %.3f tris baked %d game %s' % (gid, da, tris, e.get('tris')), flush=True)
for gid in cat:
    if gid not in res and cat[gid].get('kind') != 'structure':
        print('NOT_BAKED', gid, flush=True)
json.dump(res, open(OUT, 'w'), indent=0)
print('AUDIT_DONE', len(res), flush=True)
