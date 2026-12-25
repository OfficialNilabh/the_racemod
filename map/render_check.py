"""render_check - check renders of the_racemod.blend from the cameras in racemod_zones.json.
   blender.exe -b map/the_racemod.blend --python map/render_check.py [-- names...]
writes map/renders/<name>.jpg (overview, large, medium, small, small_cutaway, room, stand_back, courts_low)"""
import bpy, json, math, sys
from mathutils import Vector

ROOT = 'D:/ClaudeProjects/zone-racemod'
Z = json.load(open(ROOT + '/dist/custom_maps/the_racemod/racemod_zones.json'))['zones']
want = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []


def B(g):
    return Vector((g[0], -g[2], g[1]))


sc = bpy.context.scene
sc.render.engine = 'BLENDER_EEVEE'
sc.render.resolution_x, sc.render.resolution_y = 1280, 720
sc.render.image_settings.file_format = 'JPEG'
sc.render.image_settings.quality = 90
try:
    sc.eevee.taa_render_samples = 24
except Exception:
    pass
sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('W')
w.use_nodes = True
bg = w.node_tree.nodes['Background']
bg.inputs[0].default_value = (0.55, 0.70, 0.95, 1.0)
bg.inputs[1].default_value = 0.9
sc.world = w
sun = bpy.data.objects.new('Sun', bpy.data.lights.new('Sun', 'SUN'))
sun.data.energy = 3.0
sun.rotation_euler = (math.radians(42), 0, math.radians(150))
sc.collection.objects.link(sun)
lamps = []
for L in Z['small']['lights']:
    d = bpy.data.lights.new('P', 'POINT')
    d.energy = 45
    d.color = L['color']
    o = bpy.data.objects.new('RoomLight', d)
    o.location = B(L['pos'])
    sc.collection.objects.link(o)
cam = bpy.data.objects.new('Cam', bpy.data.cameras.new('Cam'))
sc.collection.objects.link(cam)
sc.camera = cam
cam.data.sensor_fit = 'VERTICAL'
cam.data.clip_start, cam.data.clip_end = 0.05, 2000


def shot(name, pos, at, fov, hide_prefix=None):
    if want and name not in want:
        return
    cam.location = pos
    cam.rotation_euler = (Vector(at) - Vector(pos)).to_track_quat('-Z', 'Y').to_euler()
    cam.data.angle_y = math.radians(fov)
    for o in bpy.data.objects:
        if o.type == 'MESH':
            o.hide_render = bool(hide_prefix) and o.name.startswith(hide_prefix)
    sc.render.filepath = f"{ROOT}/map/renders/{name}.jpg"
    bpy.ops.render.render(write_still=True)
    print('RENDER', name)


shot('overview', (60, -230, 190), (25, -5, 0), 50)
for k in ('large', 'medium', 'small'):
    c = Z[k]['camera']
    shot(k, B(c['pos']), B(c['look_at']), c['fov'])
bn, bx = Z['small']['bounds']['min'], Z['small']['bounds']['max']
ctr = B([(bn[0] + bx[0]) / 2, bn[1], (bn[2] + bx[2]) / 2])
shot('small_cutaway', ctr + Vector((2.5, -3.0, 11.0)), ctr, 60, 'RMCUT_small')
sp = B(Z['small']['spawn']['pos'])
shot('room', sp + Vector((0, 0.3, 1.5)), sp + Vector((0.5, 6.0, 1.2)), 85)
shot('room_out', sp + Vector((0, 4.8, 1.5)), sp + Vector((0.0, -6.0, 1.0)), 85)
shot('stand_back', (-30, -92, 9), (-6, -62, 2), 50)
shot('stand_front', (-30, -25, 6), (-8, -58, 3), 55)
shot('courts_low', (93, -30, 7), (120, 12, 1), 60)
shot('field_low', (-95, -45, 3), (0, 0, 1), 60)
