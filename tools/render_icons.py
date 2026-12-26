"""Palette icons: one transparent render per gate from the baked file (never saved).

  blender.exe -b D:/ClaudeProjects/drone-gates/zone_gates_baked.blend --python tools/render_icons.py -- [ID ...]

Writes work/icons_src/<ID>.png (384 px, RGBA); tools/build_catalog.py crops and scales them to godot/racemod/icons.

  ... --python tools/render_icons.py -- --game ID ...
The same picture of the model the game has (godot/racemod/gates/<ID>.gltf), for the ones changed after the bake
(tools/smooth_pipes.py, tools/tower_cloth.py).

  ... --python tools/render_icons.py -- --combos work/combo_icons.json [KEY ...]

Picker combos (owner 2026-12-18: "make it an actual stack image. no cheats"): side by side and stacked entries are
rendered as the real pieces at the positions the editor puts them (test/icons/combo_dump.gd), into
work/icons_src/combo/<KEY>.png.
"""
import bpy, sys, os, math
from mathutils import Vector, Matrix

OUT = 'D:/ClaudeProjects/zone-racemod/work/icons_src'
HDRI = 'E:/3D Assets/HDRI/golden_gate_hills_2k.exr'
os.makedirs(OUT, exist_ok=True)
ONLY = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
GPU = '--gpu' in ONLY                           # the graphics card instead of the processor (same picture, game closed)
SKIP = '--new' in ONLY                          # only pictures older than the baked file
GAME = '--game' in ONLY
ONLY = [a for a in ONLY if a not in ('--gpu', '--new', '--game')]
COMBOS = None
if '--combos' in ONLY:
    import json
    i = ONLY.index('--combos')
    COMBOS = json.load(open(ONLY[i + 1]))
    ONLY = ONLY[:i] + ONLY[i + 2:]
sc = bpy.context.scene
# Cycles on the CPU (owner 2026-12-17: "light them all in the same way"): same light on every icon, and no GPU use, so
# it can run while the game is open.
sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
if GPU:
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for t in ('HIPRT', 'HIP', 'OPTIX', 'CUDA'):
        try:
            prefs.compute_device_type = t
            break
        except Exception:
            continue
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type != 'CPU' and d.name != 'AMD Radeon(TM) Graphics'
    sc.cycles.device = 'GPU'
sc.cycles.samples = 48
sc.cycles.use_denoising = True
sc.cycles.max_bounces = 4
sc.render.film_transparent = True
sc.render.resolution_x = sc.render.resolution_y = 384
sc.render.resolution_percentage = 100
sc.render.image_settings.file_format = 'PNG'
sc.render.image_settings.color_mode = 'RGBA'
sc.view_settings.view_transform = 'Standard'
sc.view_settings.look = 'None'
w = bpy.data.worlds.new('IconWorld')
sc.world = w
w.use_nodes = True
nt = w.node_tree
nt.nodes.clear()
out = nt.nodes.new('ShaderNodeOutputWorld')
bg = nt.nodes.new('ShaderNodeBackground')
# Studio light that turns with the camera: an even grey sky for fill, plus a key light from over the camera's left
# shoulder. Every icon is lit the same way from where it is seen, whichever way its model faces (the fixed HDRI lit
# some gates from the front and left others in their own shade).
bg.inputs['Color'].default_value = (0.82, 0.85, 0.9, 1)
bg.inputs['Strength'].default_value = 0.9
nt.links.new(bg.outputs['Background'], out.inputs['Surface'])

DIVE = {'C07', 'C22i'} | {'Z%sD' % k for k in 'PCWRNKYOL'}
gates = []
for c in bpy.data.collections:
    roots = [o for o in c.objects if o.type == 'EMPTY' and o.parent is None]
    vis = [o for o in c.objects if o.type == 'MESH' and not o.hide_viewport and not o.hide_render]
    if roots and len(vis) == 1:
        gates.append((c.name.split('_')[0], c, vis[0]))
if GAME:
    for i, (gid, c, o) in enumerate(gates):
        if gid in ONLY:
            had = set(bpy.data.objects)
            bpy.ops.import_scene.gltf(filepath='D:/ClaudeProjects/zone-racemod/godot/racemod/gates/%s.gltf' % gid)
            new = [x for x in bpy.data.objects if x not in had and x.type == 'MESH']
            assert len(new) == 1, (gid, len(new))
            gates[i] = (gid, c, new[0])
keep = set(g[2].name for g in gates)
for o in bpy.data.objects:                      # ground, labels, lights, anything else
    if o.name not in keep:
        o.hide_render = True
for gid, c, o in gates:
    o.hide_render = True
cam = bpy.data.objects.new('IconCam', bpy.data.cameras.new('IconCam'))
sc.collection.objects.link(cam)
sc.camera = cam
cam.data.lens = 70
cam.data.clip_end = 2000
cam.data.clip_start = 0.01
key = bpy.data.objects.new('IconKey', bpy.data.lights.new('IconKey', 'SUN'))
key.data.energy = 3.2
key.data.angle = math.radians(12)
sc.collection.objects.link(key)
def shoot(gid, objs, path):
    if SKIP and os.path.exists(path) and os.path.getmtime(path) > os.path.getmtime(bpy.data.filepath):
        return
    pts = [o.matrix_world @ Vector(b) for o in objs for b in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts) if GAME else max(0.0, min(p.z for p in pts))))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    ctr = (lo + hi) / 2
    flat = (hi.z - lo.z) < 0.25 * max(hi.x - lo.x, hi.y - lo.y)
    d = Vector((0.45, -1.0, 0.55 if flat else 0.16)).normalized()
    if gid in DIVE:                             # dive gates: from high up, so the print on the flat frame shows
        d = Vector((0.45, -1.0, 1.25)).normalized()
    q = (-d).to_track_quat('-Z', 'Y')
    Rm = q.to_matrix()
    rx, ry, rz = Rm.col[0], Rm.col[1], Rm.col[2]
    half = math.atan(18 / cam.data.lens)
    dist = 0.0
    for x in (lo.x, hi.x):
        for y in (lo.y, hi.y):
            for z in (lo.z, hi.z):
                p = Vector((x, y, z)) - ctr
                dist = max(dist, abs(p.dot(rx)) / math.tan(half) + p.dot(rz), abs(p.dot(ry)) / math.tan(half) + p.dot(rz))
    cam.location = ctr + d * dist * 1.04
    cam.rotation_euler = q.to_euler()
    # Key light: from the camera's side of the model, 35 degrees to its left and 40 degrees up.
    flat_d = Vector((d.x, d.y, 0)).normalized()
    to_light = Matrix.Rotation(math.radians(35), 3, 'Z') @ flat_d
    to_light = (to_light * math.cos(math.radians(40)) + Vector((0, 0, math.sin(math.radians(40))))).normalized()
    key.rotation_euler = (-to_light).to_track_quat('-Z', 'Y').to_euler()
    for o in objs:
        o.hide_render = False
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for o in objs:
        o.hide_render = True
    print('ICON', gid, flush=True)


if COMBOS is None:
    for gid, c, o in gates:
        if ONLY and gid not in ONLY:
            continue
        shoot(gid, [o], '%s/%s.png' % (OUT, gid))
else:
    os.makedirs(OUT + '/combo', exist_ok=True)
    by_id = {gid: (c, o) for gid, c, o in gates}
    def root_of(c):
        return [r for r in c.objects if r.type == 'EMPTY' and r.parent is None][0]
    for ckey, pieces in COMBOS.items():
        if ONLY and ckey not in ONLY:
            continue
        first = by_id[pieces[0]['id']]
        frame = root_of(first[0]).matrix_world.copy()
        made = []
        for pc in pieces:
            c, o = by_id[pc['id']]
            gx, gy, gz = pc['pos']
            # Godot (x, y up, z) in the gate's own frame -> Blender (x, -z, y up); yaw about the up axis.
            place = Matrix.Translation(Vector((gx, -gz, gy))) @ Matrix.Rotation(math.radians(pc.get('yaw', 0.0)), 4, 'Z')
            dup = o.copy()                       # shares the mesh: the real model, not a picture of it
            sc.collection.objects.link(dup)
            dup.parent = None
            dup.matrix_world = frame @ place @ root_of(c).matrix_world.inverted() @ o.matrix_world
            made.append(dup)
        shoot(ckey.split("__")[0], made, "%s/combo/%s.png" % (OUT, ckey))
        for dup in made:
            bpy.data.objects.remove(dup)
        print("COMBO", ckey, flush=True)
print('ICONS DONE')
