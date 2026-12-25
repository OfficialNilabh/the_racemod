"""Builds the PVC structure of one RaceGOW track as a game model (Blender, headless).

  blender -b --factory-startup --python tools/rg_build_asset.py -- <ID> <pipes.json> <out_dir> <icon.png>

pipes.json: {"pipes": ["abc-def", ...]} on the RaceGOW lattice (a across, b up, c along; one step = one 24 in cell).
Real sizes: 24 in (0.6096 m) between pipe centres, 1/2 in PVC pipe (21.3 mm outside), slip fittings 27.6 mm
outside with a rim at each socket mouth, and a four-way fitting as the foot under every post that stands on the
floor. Pipe size is an estimate (the RaceGOW rules give the gate size and the part count, not the pipe gauge).
Writes <ID>.gltf + <ID>.bin (geometry and one material slot, textures are attached by tools/rg_catalog.py), a
256 px icon with a transparent background, and prints the bounding box.
"""
import bpy, bmesh, sys, json, math, os
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:]
GID, PIPES, OUT, ICON = argv[0], argv[1], argv[2], argv[3]
CELL = 0.6096
R_PIPE = 0.01067
R_FIT = 0.0138
R_RIM = 0.0150
SOCKET = 0.032          # node centre to socket mouth
RIM = 0.005
SIDES = 16
TILE = 0.25             # metres of surface per texture repeat

pipes = json.load(open(PIPES))['pipes']


def node(s):
    return (int(s[0]), int(s[1]), int(s[2]))


def world(n):
    """Lattice node -> Blender coordinates (x across, y = -along, z up), centred on the footprint, feet on z = 0."""
    return Vector(((n[0] - 1.0) * CELL, -(n[2] - 1.5) * CELL, n[1] * CELL + R_FIT))


bm = bmesh.new()
uv = bm.loops.layers.uv.new('UVMap')


def tube(a, b, radius, cap_a=True, cap_b=True):
    axis = (b - a)
    length = axis.length
    z = axis.normalized()
    x = z.orthogonal().normalized()
    y = z.cross(x)
    ring_a, ring_b = [], []
    for i in range(SIDES):
        ang = 2 * math.pi * i / SIDES
        off = (x * math.cos(ang) + y * math.sin(ang)) * radius
        ring_a.append(bm.verts.new(a + off))
        ring_b.append(bm.verts.new(b + off))
    around = 2 * math.pi * radius / TILE
    for i in range(SIDES):
        j = (i + 1) % SIDES
        f = bm.faces.new((ring_a[i], ring_a[j], ring_b[j], ring_b[i]))
        f.smooth = True
        u0, u1 = around * i / SIDES, around * (i + 1) / SIDES
        for loop, (u, v) in zip(f.loops, ((u0, 0), (u1, 0), (u1, length / TILE), (u0, length / TILE))):
            loop[uv].uv = (u, v)
    for ring, flip, on in ((ring_a, True, cap_a), (ring_b, False, cap_b)):
        if on:
            f = bm.faces.new(ring[::-1] if flip else ring)
            for loop in f.loops:
                co = loop.vert.co
                loop[uv].uv = (co.dot(x) / TILE, co.dot(y) / TILE)


def ball(c, radius):
    """Rounded body of a fitting where its sockets meet."""
    seg, rings = SIDES, 8
    rows = []
    for r in range(rings + 1):
        phi = math.pi * r / rings
        row = []
        for s in range(seg):
            th = 2 * math.pi * s / seg
            row.append(bm.verts.new(c + Vector((math.sin(phi) * math.cos(th), math.sin(phi) * math.sin(th), math.cos(phi))) * radius))
        rows.append(row)
    for r in range(rings):
        for s in range(seg):
            t = (s + 1) % seg
            quad = (rows[r][s], rows[r + 1][s], rows[r + 1][t], rows[r][t])
            if r == 0:
                quad = (rows[0][0], rows[1][s], rows[1][t]) if False else quad
            try:
                f = bm.faces.new(quad)
            except ValueError:
                continue
            f.smooth = True
            for loop, (u, v) in zip(f.loops, ((s, r), (s, r + 1), (s + 1, r + 1), (s + 1, r))):
                loop[uv].uv = (u * 2 * math.pi * radius / seg / TILE, v * math.pi * radius / rings / TILE)


links = {}
for p in pipes:
    a, b = node(p[:3]), node(p[4:7])
    links.setdefault(a, []).append(b)
    links.setdefault(b, []).append(a)
    tube(world(a), world(b), R_PIPE)

for n, others in links.items():
    c = world(n)
    dirs = [(world(o) - c).normalized() for o in others]
    if n[1] == 0:
        # Foot: a four-way fitting lying on the floor: the post's socket up, three open stubs level.
        dirs += [Vector((1, 0, 0)), Vector((-1, 0, 0)), Vector((0, 1, 0))]
    elif len(others) == 1:
        continue        # a bare pipe end, no fitting
    ball(c, R_FIT)
    for d in dirs:
        tube(c, c + d * SOCKET, R_FIT, cap_a=False)
        tube(c + d * (SOCKET - RIM), c + d * SOCKET, R_RIM)

bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
bm.normal_update()
mesh = bpy.data.meshes.new(GID)
bm.to_mesh(mesh)
bm.free()
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
obj = bpy.data.objects.new(GID, mesh)
bpy.context.scene.collection.objects.link(obj)
mat = bpy.data.materials.new('RG_PVC')
mat.use_nodes = True
bsdf = mat.node_tree.nodes.get('Principled BSDF')
bsdf.inputs['Base Color'].default_value = (0.86, 0.86, 0.84, 1.0)
bsdf.inputs['Roughness'].default_value = 0.45
mesh.materials.append(mat)

lo = [min(v.co[i] for v in mesh.vertices) for i in range(3)]
hi = [max(v.co[i] for v in mesh.vertices) for i in range(3)]
# Godot: (x, z, -y)
aabb = [round(lo[0], 4), round(lo[2], 4), round(-hi[1], 4), round(hi[0], 4), round(hi[2], 4), round(-lo[1], 4)]
tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
os.makedirs(OUT, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT')
obj.select_set(True)
bpy.context.view_layer.objects.active = obj
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, GID + '.gltf'), export_format='GLTF_SEPARATE', use_selection=True,
                          export_yup=True, export_apply=True, export_tangents=True, export_materials='EXPORT', export_image_format='NONE')

# Icon: the structure alone on a transparent background, lit plainly.
scene = bpy.context.scene
scene.render.engine = 'BLENDER_WORKBENCH'
scene.display.shading.light = 'STUDIO'
scene.display.shading.color_type = 'SINGLE'
scene.display.shading.single_color = (0.9, 0.9, 0.88)
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = 256
cam_data = bpy.data.cameras.new('Cam')
cam = bpy.data.objects.new('Cam', cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
centre = Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2))
span = max(hi[i] - lo[i] for i in range(3))
cam.location = centre + Vector((1.6, -2.2, 1.5)).normalized() * span * 2.3
cam.rotation_euler = (centre - cam.location).to_track_quat('-Z', 'Y').to_euler()
cam_data.lens = 60
scene.render.filepath = ICON
bpy.ops.render.render(write_still=True)
print('RG_RESULT ' + json.dumps({'id': GID, 'aabb': aabb, 'tris': tris, 'pipes': len(pipes)}))
