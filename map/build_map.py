"""build_map - first-draft custom map `the_racemod` for The Zone FPV (race mod map: large field, court block, whoop room).
   blender.exe -b --factory-startup --python build_map.py [-- noexport]
writes   map/the_racemod.blend
         dist/custom_maps/the_racemod/the_racemod.glb
         dist/custom_maps/the_racemod/racemod_zones.json   (Godot coordinates: Blender (x, y, z) -> (x, z, -y))
         dist/custom_maps/the_racemod/manifest.json        (spawn point only)
Real sizes follow drone-gates/sports_map/build_layout_kit.py (square field 182.91 x 98.52 m, ITF / FIBA courts,
whoop room 6 x 6 x 3 m with a 5 x 2.4 m roller door, stand 15 rows 0.85 / 0.42 m).
Textures: map/textures/RM_*.png from make_map_textures.py (real CC0 scans only). Lines are geometry, 3 mm proud.
Game rules built in: closed solids or doubled faces (single-sided drawing), one UV layer, box-projected UVs at real
scale, textured materials have no colour factor, everything above the small zone is in objects named RMCUT_small_*."""
import bpy, bmesh, math, json, os, sys
from mathutils import Vector

ROOT = 'D:/ClaudeProjects/zone-racemod'
TEX = ROOT + '/map/textures'
OUT_BLEND = ROOT + '/map/the_racemod.blend'
DIST = ROOT + '/dist/custom_maps/the_racemod'
os.makedirs(DIST, exist_ok=True)

for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
for blk in (bpy.data.meshes, bpy.data.materials, bpy.data.cameras, bpy.data.lights, bpy.data.images):
    for m in list(blk):
        blk.remove(m)

# ------------------------------------------------------------------------------------------------ materials
# key: (texture set or None, tile size in metres, shared normal/ORM set or None)
TEXTURED = {
    'Lawn': ('Lawn', 2.0, None), 'Turf': ('Turf', 4.0, None),
    'CourtBlue': ('CourtBlue', 2.0, 'CourtAcrylic'), 'CourtGreen': ('CourtGreen', 2.0, 'CourtAcrylic'),
    'CourtRed': ('CourtRed', 2.0, 'CourtAcrylic'),
    'Concrete': ('Concrete', 3.0, None), 'Blockwork': ('Blockwork', 1.6, None),
    'Paving': ('Paving', 2.5, None), 'Hedge': ('Hedge', 1.5, None), 'Steel': ('Steel', 1.0, None),
    'WireMesh': ('WireMesh', 1.0, None),
}
FLAT = {   # sRGB 0-255, roughness, emission strength
    'PaintWhite': ((232, 232, 226), 0.7, 0.0), 'SeatCyan': ((76, 210, 245), 0.45, 0.0), 'SeatNavy': ((41, 45, 99), 0.45, 0.0),
    'LightEmissive': ((255, 244, 225), 0.5, 6.0),
}
MAT = {}
IMG = {}


def lin(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def image(name, data=False):
    if name not in IMG:
        im = bpy.data.images.load(f"{TEX}/RM_{name}.png")
        im.name = 'RM_' + name
        if data:
            im.colorspace_settings.name = 'Non-Color'
        IMG[name] = im
    return IMG[name]


def gltf_output_group():
    g = bpy.data.node_groups.get('glTF Material Output')
    if g is None:
        g = bpy.data.node_groups.new('glTF Material Output', 'ShaderNodeTree')
        g.interface.new_socket('Occlusion', in_out='INPUT', socket_type='NodeSocketFloat')
        g.nodes.new('NodeGroupInput')
    return g


def mat(key):
    if key in MAT:
        return MAT[key]
    m = bpy.data.materials.new('RM_' + key)
    m.use_nodes = True
    m.use_backface_culling = True                       # the game draws single-sided; export it that way too
    nt = m.node_tree
    bsdf = nt.nodes.get('Principled BSDF')
    if key in FLAT:
        rgb, rough, emit = FLAT[key]
        c = (lin(rgb[0]), lin(rgb[1]), lin(rgb[2]), 1.0)
        bsdf.inputs['Base Color'].default_value = c
        bsdf.inputs['Roughness'].default_value = rough
        m.diffuse_color = c
        if emit:
            bsdf.inputs['Emission Color'].default_value = c
            bsdf.inputs['Emission Strength'].default_value = emit
    else:
        base, tile, shared = TEXTURED[key]
        tb = nt.nodes.new('ShaderNodeTexImage')
        tb.image = image(base + '_BaseColor')
        nt.links.new(tb.outputs['Color'], bsdf.inputs['Base Color'])
        tn = nt.nodes.new('ShaderNodeTexImage')
        tn.image = image((shared or base) + '_Normal', True)
        nm = nt.nodes.new('ShaderNodeNormalMap')
        nt.links.new(tn.outputs['Color'], nm.inputs['Color'])
        nt.links.new(nm.outputs['Normal'], bsdf.inputs['Normal'])
        to = nt.nodes.new('ShaderNodeTexImage')
        to.image = image((shared or base) + '_ORM', True)
        sep = nt.nodes.new('ShaderNodeSeparateColor')
        nt.links.new(to.outputs['Color'], sep.inputs['Color'])
        nt.links.new(sep.outputs['Green'], bsdf.inputs['Roughness'])
        nt.links.new(sep.outputs['Blue'], bsdf.inputs['Metallic'])
        go = nt.nodes.new('ShaderNodeGroup')
        go.node_tree = gltf_output_group()
        nt.links.new(sep.outputs['Red'], go.inputs['Occlusion'])
        if key == 'WireMesh':
            nt.links.new(tb.outputs['Alpha'], bsdf.inputs['Alpha'])
            try:
                m.surface_render_method = 'DITHERED'
            except Exception:
                pass
            m.blend_method = 'CLIP'
            m.alpha_threshold = 0.5
        m.diffuse_color = (0.5, 0.5, 0.5, 1.0)
    MAT[key] = m
    return m


def tile_of(key):
    return TEXTURED[key][1] if key in TEXTURED else 1.0


class MB:
    """Mesh builder: every face gets a material key and box-projected UVs at the material's real tile size."""
    def __init__(self):
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new('UVMap')
        self.keys = []

    def _face(self, verts, key):
        if key not in self.keys:
            self.keys.append(key)
        f = self.bm.faces.new(verts)
        f.material_index = self.keys.index(key)
        f.normal_update()
        n = f.normal
        t = tile_of(key)
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for lp in f.loops:
            c = lp.vert.co
            if az >= ax and az >= ay:
                lp[self.uv].uv = (c.x / t, c.y / t)
            elif ax >= ay:
                lp[self.uv].uv = (c.y / t, c.z / t)
            else:
                lp[self.uv].uv = (c.x / t, c.z / t)
        return f

    def box(self, x0, y0, z0, x1, y1, z1, key, bottom=True):
        x0, x1 = min(x0, x1), max(x0, x1)
        y0, y1 = min(y0, y1), max(y0, y1)
        v = [self.bm.verts.new(p) for p in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                                            (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
        faces = [(4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        if bottom:
            faces.append((0, 3, 2, 1))
        for f in faces:
            self._face([v[i] for i in f], key)

    def top(self, x0, y0, x1, y1, z, key):
        x0, x1 = min(x0, x1), max(x0, x1)
        y0, y1 = min(y0, y1), max(y0, y1)
        self._face([self.bm.verts.new(p) for p in ((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z))], key)

    def prism_x(self, prof, x0, x1, key):
        """Extrude a (y, z) profile polygon (counter-clockwise seen from +x) along x."""
        a = [self.bm.verts.new((x0, y, z)) for y, z in prof]
        b = [self.bm.verts.new((x1, y, z)) for y, z in prof]
        n = len(prof)
        self._face(a[::-1], key)
        self._face(b, key)
        for i in range(n):
            j = (i + 1) % n
            self._face((a[i], a[j], b[j], b[i]), key)

    def cyl(self, x, y, z0, z1, r, key, n=8):
        a = [self.bm.verts.new((x + r * math.cos(2 * math.pi * i / n), y + r * math.sin(2 * math.pi * i / n), z0)) for i in range(n)]
        b = [self.bm.verts.new((x + r * math.cos(2 * math.pi * i / n), y + r * math.sin(2 * math.pi * i / n), z1)) for i in range(n)]
        self._face(b, key)
        for i in range(n):
            j = (i + 1) % n
            self._face((a[i], a[j], b[j], b[i]), key)

    def strip(self, p0, p1, w, z, key):
        d = Vector((p1[0] - p0[0], p1[1] - p0[1], 0))
        if d.length < 1e-6:
            return
        n = Vector((-d.y, d.x, 0)).normalized() * (w / 2)
        q = [Vector((p0[0], p0[1], z)) - n, Vector((p1[0], p1[1], z)) - n, Vector((p1[0], p1[1], z)) + n, Vector((p0[0], p0[1], z)) + n]
        self._face([self.bm.verts.new(c) for c in q], key)

    def poly(self, pts, w, z, key, closed=False):
        P = list(pts) + ([pts[0]] if closed else [])
        for i in range(len(P) - 1):
            self.strip(P[i], P[i + 1], w, z, key)

    def panel(self, p0, p1, z0, z1, key):
        """Vertical sheet seen from both sides (two opposite faces)."""
        a = [(p0[0], p0[1], z0), (p1[0], p1[1], z0), (p1[0], p1[1], z1), (p0[0], p0[1], z1)]
        self._face([self.bm.verts.new(c) for c in a], key)
        self._face([self.bm.verts.new(c) for c in a[::-1]], key)

    def obj(self, name):
        me = bpy.data.meshes.new(name)
        for k in self.keys:
            me.materials.append(mat(k))
        bmesh.ops.triangulate(self.bm, faces=[f for f in self.bm.faces if len(f.verts) > 4])    # n-gons break the tangent export
        self.bm.to_mesh(me)
        self.bm.free()
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        return o


def arc(cx, cy, r, a0, a1, n=24):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)), cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


def frame(b, outer, inner, z0, z1, key):
    """Slab `outer` (x0, y0, x1, y1) with the rectangle `inner` left out (four boxes)."""
    ox0, oy0, ox1, oy1 = outer
    ix0, iy0, ix1, iy1 = inner
    b.box(ox0, oy0, z0, ox1, iy0, z1, key)
    b.box(ox0, iy1, z0, ox1, oy1, z1, key)
    b.box(ox0, iy0, z0, ix0, iy1, z1, key)
    b.box(ix1, iy0, z0, ox1, iy1, z1, key)


LINE_UP = 0.003                                         # paint sits 3 mm proud of its surface

# ================================================================================================= layout (Blender, metres)
FW, FH = 84.39 + 2 * 49.26, 2 * 49.26                   # square field 182.91 x 98.52
Z_TURF, Z_PAVE, Z_COURT, Z_ROOM = 0.04, 0.03, 0.05, 0.05
LAWN = (-135.0, -115.0, 185.0, 105.0)                   # 320 x 220 m
SITE = (-131.0, -111.0, 181.0, 101.0)                   # site fence line
RING = 3.0                                              # paved strip round the field (4 m on the stand side)
STAND_GAP = 4.0
ROWS, TREAD, RISE, FRONT, SLAB = 15, 0.85, 0.42, 0.8, 0.3
STAND_Y = -FH / 2 - STAND_GAP                           # front edge of the stand, rows rise towards -y
STAND_X0, MOD, NMOD = -42.0, 6.0, 14
STAND_D = ROWS * TREAD                                  # 12.75 m deep
STAND_BACK = STAND_Y - STAND_D
CUT_MODS = (4, 5, 6)                                    # stand modules above / beside whoop room 1 (x -18 .. 0)
WALL = 0.2
ROOM_H = 3.0
RD0, RD1 = STAND_D - WALL - 6.0, STAND_D - WALL         # room interior, distance behind the stand front: 6.55 .. 12.55
RY_N, RY_S = STAND_Y - RD0, STAND_Y - RD1               # interior north / south (door side) y
ROOMS = [(-12.0, -6.0), (-5.8, 0.2), (3.6, 9.6), (9.8, 15.8)]      # interior x ranges; room 1 = race zone
CORE = (0.4, 3.4)
ROW_X0, ROW_X1 = -12.2, 16.0
DOOR_W, DOOR_H = 5.0, 2.4
TEN_X0, TEN_Y0 = 100.0, 4.0                             # tennis pair, south-west corner
TEN_W, TEN_L = 18.29, 36.58                             # one court with run-off: 18.29 across (x) x 36.58 long (y)
TEN = (TEN_X0, TEN_Y0, TEN_X0 + 2 * TEN_W, TEN_Y0 + TEN_L)
BB_C = (TEN_X0 + TEN_W, -13.0)                          # basketball centre; 32 (x) x 19 (y) with run-off
BB = (BB_C[0] - 16, BB_C[1] - 9.5, BB_C[0] + 16, BB_C[1] + 9.5)
FENCE_H = 3.05
GATE_W = 4.0


def stand_top(d):
    """Tread level at distance d behind the stand front."""
    return FRONT + min(int(d / TREAD + 1e-6), ROWS - 1) * RISE


def stand_profile():
    top = [(0.0, FRONT)]
    for i in range(ROWS):
        z = FRONT + i * RISE
        top += [(i * TREAD, z), ((i + 1) * TREAD, z)]
        top += [((i + 1) * TREAD, z + RISE)] if i < ROWS - 1 else []
    bot = [(d, z - SLAB) for d, z in top[::-1]]
    return [(STAND_Y - d, z) for d, z in top + bot]     # (y, z)


# ------------------------------------------------------------------------------------------------ ground
b = MB()
b.top(LAWN[0], LAWN[1], LAWN[2], LAWN[3], 0.0, 'Lawn')
b.obj('Ground_Lawn')

# Plain grass out to the horizon, so a high camera or a high flight never sees the dark underside of the sky
# beyond the site fence. Four big quads round the lawn, same level, same material.
FAR = 2000.0
b = MB()
b.top(-FAR, -FAR, LAWN[0], FAR, 0.0, 'Lawn')
b.top(LAWN[2], -FAR, FAR, FAR, 0.0, 'Lawn')
b.top(LAWN[0], -FAR, LAWN[2], LAWN[1], 0.0, 'Lawn')
b.top(LAWN[0], LAWN[3], LAWN[2], FAR, 0.0, 'Lawn')
b.obj('Ground_Far')

b = MB()
fx, fy = FW / 2, FH / 2
frame(b, (-fx - RING, -fy - STAND_GAP, fx + RING, fy + RING), (-fx, -fy, fx, fy), 0.0, Z_PAVE, 'Paving')      # ring round the field
b.box(-46, STAND_BACK - 8.0, 0.0, 46, STAND_BACK, Z_PAVE, 'Paving')                                            # apron behind the stand / room doors
b.box(-46, STAND_BACK, 0.0, 46, STAND_Y, Z_PAVE, 'Paving')                                                      # under and beside the stand
b.box(-2.0, SITE[1], 0.0, 2.0, STAND_BACK - 8.0, Z_PAVE, 'Paving')                                             # main gate path
b.box(fx + RING, -3.5, 0.0, TEN[2], TEN_Y0, Z_PAVE, 'Paving')                                                   # between tennis and basketball
b.box(fx + RING, TEN_Y0, 0.0, TEN_X0, TEN_Y0 + TEN_L, Z_PAVE, 'Paving')                                         # field ring to the tennis west side
b.box(46, STAND_BACK - 6.0, 0.0, BB_C[0] + 2.0, STAND_BACK - 2.0, Z_PAVE, 'Paving')                             # apron east to the courts
b.box(BB_C[0] - 2.0, STAND_BACK - 2.0, 0.0, BB_C[0] + 2.0, BB[1], Z_PAVE, 'Paving')
b.obj('Ground_Paving')

# ------------------------------------------------------------------------------------------------ LARGE: field
b = MB()
b.box(-fx, -fy, 0.0, fx, fy, Z_TURF, 'Turf', bottom=False)
b.obj('Field_Turf')
b = MB()
z = Z_TURF + LINE_UP
P = 'PaintWhite'
b.poly([(-52.5, -34), (52.5, -34), (52.5, 34), (-52.5, 34)], 0.12, z, P, True)      # full pitch 105 x 68
b.strip((0, -34), (0, 34), 0.12, z, P)
b.poly(arc(0, 0, 9.15, 0, 360, 48), 0.12, z, P)
for s in (-1, 1):
    for L, W in ((16.5, 40.32), (5.5, 18.32)):
        x_in = s * (52.5 - L)
        b.poly([(s * 52.5, -W / 2), (x_in, -W / 2), (x_in, W / 2), (s * 52.5, W / 2)], 0.12, z, P)
    cx = s * 71.0                                                                   # small-sided pitch at each end, 33 x 55
    b.poly([(cx - 16.5, -27.5), (cx + 16.5, -27.5), (cx + 16.5, 27.5), (cx - 16.5, 27.5)], 0.10, z, P, True)
    b.strip((cx - 16.5, 0), (cx + 16.5, 0), 0.10, z, P)
    b.poly(arc(cx, 0, 6, 0, 360, 32), 0.10, z, P)
b.obj('Field_Lines')

# ------------------------------------------------------------------------------------------------ stand + whoop rooms
prof = stand_profile()
seat_keys = ('SeatCyan', 'SeatNavy')


def stand_modules(mods, name_stand, name_seats):
    b, s = MB(), MB()
    for k in mods:
        x0 = STAND_X0 + k * MOD
        x1 = x0 + MOD
        b.prism_x(prof, x0, x1, 'Concrete')
        b.box(x0, STAND_Y - 0.2, 0.0, x1, STAND_Y, FRONT - SLAB, 'Concrete')                       # front wall to the ground
        zt = FRONT + (ROWS - 1) * RISE
        b.box(x0, STAND_BACK, zt, x1, STAND_BACK + 0.15, zt + 1.1, 'Concrete')                       # rear parapet
        for i in range(1, ROWS):                                                                    # bench planks on the front of each tread
            zi = FRONT + i * RISE
            y1 = STAND_Y - i * TREAD
            s.box(x0 + 0.15, y1 - 0.36, zi, x1 - 0.15, y1 - 0.02, zi + 0.045, seat_keys[k % 2])
    return b.obj(name_stand), s.obj(name_seats)


rest = [k for k in range(NMOD) if k not in CUT_MODS]
stand_modules(rest, 'Stand_Main', 'Stand_Seats')
stand_modules(CUT_MODS, 'RMCUT_small_stand', 'RMCUT_small_seats')

b = MB()                                                # columns under the stand where no room walls carry it
for k in range(NMOD + 1):
    x = STAND_X0 + k * MOD
    for d in (3.0, RD0 - WALL / 2, STAND_D - 0.35):
        if d > 5 and ROW_X0 - 0.3 < x < ROW_X1 + 0.3:
            continue
        b.box(x - 0.2, STAND_Y - d - 0.2, 0.0, x + 0.2, STAND_Y - d + 0.2, stand_top(d - 0.2) - SLAB, 'Concrete')
b.obj('Stand_Columns')

Z0, Z1 = Z_ROOM, Z_ROOM + ROOM_H                        # room floor / ceiling underside
b = MB()                                                # walls: blockwork; doors and frames: steel
S, B = 'Steel', 'Blockwork'
b.box(ROW_X0, RY_N, 0.0, ROW_X1, RY_N + WALL, Z1, B)                                                # north wall (under the stand)
for (x0, x1) in ((ROW_X0, ROOMS[0][0]), (ROOMS[0][1], ROOMS[1][0]), (ROOMS[1][1], CORE[0]), (CORE[1], ROOMS[2][0]),
                 (ROOMS[2][1], ROOMS[3][0]), (ROOMS[3][1], ROW_X1)):
    b.box(x0, RY_S - WALL, 0.0, x1, RY_N, Z1, B)                                                    # cross walls
for i, (x0, x1) in enumerate(ROOMS):                                                               # south wall with a roller door each
    cx = (x0 + x1) / 2
    d0, d1 = cx - DOOR_W / 2, cx + DOOR_W / 2
    b.box(x0, RY_S - WALL, 0.0, d0, RY_S, Z1, B)
    b.box(d1, RY_S - WALL, 0.0, x1, RY_S, Z1, B)
    b.box(d0, RY_S - WALL, Z0 + DOOR_H, d1, RY_S, Z1, B)                                           # lintel
    for xr in (d0, d1 - 0.06):                                                                      # guide rails
        b.box(xr, RY_S - 0.03, Z0, xr + 0.06, RY_S + 0.05, Z0 + DOOR_H, S)
    if i == 0:                                                                                      # room 1: door rolled up into its box
        b.box(d0 - 0.1, RY_S, Z0 + DOOR_H + 0.02, d1 + 0.1, RY_S + 0.34, Z0 + DOOR_H + 0.36, S)
    else:                                                                                           # closed slatted curtain
        b.box(d0 + 0.06, RY_S - 0.12, Z0, d1 - 0.06, RY_S - 0.09, Z0 + DOOR_H, S)
        zz = Z0 + 0.06
        while zz < Z0 + DOOR_H - 0.03:
            b.box(d0 + 0.06, RY_S - 0.135, zz, d1 - 0.06, RY_S - 0.12, zz + 0.035, S)
            zz += 0.11
b.box(CORE[0], RY_S - WALL, 0.0, CORE[1], RY_S, Z1, B)                                              # core: solid front with a steel door
b.box(1.45, RY_S - WALL - 0.02, Z0, 2.35, RY_S - WALL, Z0 + 2.1, S)
b.obj('WhoopRooms_Shell')

b = MB()
b.box(ROW_X0, RY_S - WALL, 0.0, ROW_X1, RY_N + WALL, Z_ROOM, 'Concrete')
b.obj('WhoopRooms_Floor')
b = MB()
b.box(ROOMS[0][1], RY_S - WALL, Z1, ROW_X1, RY_N + WALL, Z1 + 0.2, 'Concrete')
b.obj('WhoopRooms_Ceiling')
b = MB()
b.box(ROW_X0, RY_S - WALL, Z1, ROOMS[0][1], RY_N + WALL, Z1 + 0.2, 'Concrete')
b.obj('RMCUT_small_ceiling')
b = MB()
LIGHTS = []
r1x0, r1x1 = ROOMS[0]
for lx in (r1x0 + 1.5, r1x1 - 1.5):
    for ly in (RY_S + 1.5, RY_N - 1.5):
        b.box(lx - 0.6, ly - 0.07, Z1 - 0.07, lx + 0.6, ly + 0.07, Z1, 'Steel')                     # batten body
        b.box(lx - 0.58, ly - 0.05, Z1 - 0.10, lx + 0.58, ly + 0.05, Z1 - 0.07, 'LightEmissive')    # diffuser
        LIGHTS.append((lx, ly, Z1 - 0.25))
b.obj('RMCUT_small_lights')

# ------------------------------------------------------------------------------------------------ MEDIUM: courts
b, ln, posts = MB(), MB(), MB()
z = Z_COURT + LINE_UP
blue = []
for i in range(2):
    cx = TEN_X0 + TEN_W * (i + 0.5)
    cy = TEN_Y0 + TEN_L / 2
    blue.append((cx - 10.97 / 2, cy - 23.77 / 2, cx + 10.97 / 2, cy + 23.77 / 2))
    W = lambda u, v, cx=cx, cy=cy: (cx + v, cy + u)                                                 # u along the court, v across
    ln.poly([W(-23.77 / 2, -10.97 / 2), W(23.77 / 2, -10.97 / 2), W(23.77 / 2, 10.97 / 2), W(-23.77 / 2, 10.97 / 2)], 0.05, z, P, True)
    for s in (-1, 1):
        ln.strip(W(-23.77 / 2, s * 8.23 / 2), W(23.77 / 2, s * 8.23 / 2), 0.05, z, P)             # singles side lines
        ln.strip(W(s * 6.40, -8.23 / 2), W(s * 6.40, 8.23 / 2), 0.05, z, P)                       # service lines
        ln.strip(W(s * 23.77 / 2, 0), W(s * (23.77 / 2 - 0.10), 0), 0.05, z, P)                   # centre marks
        posts.cyl(cx + s * (10.97 / 2 + 0.914), cy, Z_COURT, Z_COURT + 1.07, 0.05, 'Steel', 10)   # net posts, no net
    ln.strip(W(-6.40, 0), W(6.40, 0), 0.05, z, P)                                                  # centre service line
# green surround with the two blue playing areas let in level
b.box(TEN[0], TEN[1], 0.0, TEN[2], blue[0][1], Z_COURT, 'CourtGreen')
b.box(TEN[0], blue[0][3], 0.0, TEN[2], TEN[3], Z_COURT, 'CourtGreen')
b.box(TEN[0], blue[0][1], 0.0, blue[0][0], blue[0][3], Z_COURT, 'CourtGreen')
b.box(blue[0][2], blue[0][1], 0.0, blue[1][0], blue[0][3], Z_COURT, 'CourtGreen')
b.box(blue[1][2], blue[0][1], 0.0, TEN[2], blue[0][3], Z_COURT, 'CourtGreen')
for r in blue:
    b.box(r[0], r[1], 0.0, r[2], r[3], Z_COURT, 'CourtBlue')
b.obj('Courts_Tennis_Surface')
ln.obj('Courts_Tennis_Lines')
posts.obj('Courts_Tennis_NetPosts')

# chain-link fence 3.05 m round the tennis pair, gate gaps west (to the field) and south (to the basketball court)
fr, fm = MB(), MB()
cyT = TEN_Y0 + TEN_L / 2
cxT = TEN_X0 + TEN_W


def fence_run(p0, p1, h, pitch, post_r, gaps=(), top_rail=True, square=False):
    """Posts + mesh panels from p0 to p1; gaps = [(t0, t1)] distances along the run left open."""
    d = Vector((p1[0] - p0[0], p1[1] - p0[1], 0))
    L = d.length
    u = d / L
    n = max(1, round(L / pitch))
    ts = sorted(set([round(i * L / n, 4) for i in range(n + 1)] + [t for g in gaps for t in g]))
    for t in ts:
        x, y = p0[0] + u.x * t, p0[1] + u.y * t
        if any(g0 < t < g1 for g0, g1 in gaps):
            continue
        if square:
            fr.box(x - post_r, y - post_r, 0.0, x + post_r, y + post_r, h + 0.05, 'Steel')
        else:
            fr.cyl(x, y, 0.0, h + 0.05, post_r, 'Steel', 8)
    for a, c in zip(ts[:-1], ts[1:]):
        if any(g0 <= a and c <= g1 for g0, g1 in gaps):
            continue
        q0 = (p0[0] + u.x * a, p0[1] + u.y * a)
        q1 = (p0[0] + u.x * c, p0[1] + u.y * c)
        fm.panel(q0, q1, 0.03, h, 'WireMesh')
        if top_rail:
            mx0, mx1 = min(q0[0], q1[0]), max(q0[0], q1[0])
            my0, my1 = min(q0[1], q1[1]), max(q0[1], q1[1])
            fr.box(mx0 - 0.02, my0 - 0.02, h - 0.02, mx1 + 0.02, my1 + 0.02, h + 0.02, 'Steel')


gw = ((TEN_L / 2 - GATE_W / 2, TEN_L / 2 + GATE_W / 2),)
gs = ((TEN_W - GATE_W / 2, TEN_W + GATE_W / 2),)
fence_run((TEN[0], TEN[1]), (TEN[0], TEN[3]), FENCE_H, 3.05, 0.03, gw)          # west, gate to the field
fence_run((TEN[2], TEN[1]), (TEN[2], TEN[3]), FENCE_H, 3.05, 0.03)              # east
fence_run((TEN[0], TEN[1]), (TEN[2], TEN[1]), FENCE_H, 3.05, 0.03, gs)          # south, gate to the basketball court
fence_run((TEN[0], TEN[3]), (TEN[2], TEN[3]), FENCE_H, 3.05, 0.03)              # north
fr.obj('Courts_Tennis_FenceFrame')
fm.obj('Courts_Tennis_FenceMesh')

b, ln, hp = MB(), MB(), MB()
bx, by = BB_C
frame(b, BB, (bx - 14, by - 7.5, bx + 14, by + 7.5), 0.0, Z_COURT, 'CourtRed')
b.box(bx - 14, by - 7.5, 0.0, bx + 14, by + 7.5, Z_COURT, 'CourtBlue')
b.obj('Courts_Basketball_Surface')
ln.poly([(bx - 14, by - 7.5), (bx + 14, by - 7.5), (bx + 14, by + 7.5), (bx - 14, by + 7.5)], 0.05, z, P, True)
ln.strip((bx, by - 7.5), (bx, by + 7.5), 0.05, z, P)
ln.poly(arc(bx, by, 1.8, 0, 360, 32), 0.05, z, P)
for s in (-1, 1):
    hx = bx + s * (14 - 1.575)                                                   # ring centre
    kx = bx + s * (14 - 5.8)
    ln.poly([(bx + s * 14, by - 2.45), (kx, by - 2.45), (kx, by + 2.45), (bx + s * 14, by + 2.45)], 0.05, z, P)   # key 5.8 x 4.9
    ln.poly(arc(kx, by, 1.8, -90, 90, 16) if s < 0 else arc(kx, by, 1.8, 90, 270, 16), 0.05, z, P)             # free-throw half circle
    t = math.degrees(math.asin(6.6 / 6.75))                                      # 3-point arc meets straights 0.9 m in from the sidelines
    a0, a1 = (-t, t) if s < 0 else (180 - t, 180 + t)
    ln.poly(arc(hx, by, 6.75, a0, a1, 24), 0.05, z, P)
    xm = hx - s * math.sqrt(6.75 ** 2 - 6.6 ** 2)
    for sy in (-1, 1):
        ln.strip((bx + s * 14, by + sy * 6.6), (xm, by + sy * 6.6), 0.05, z, P)
    # hoop: post 1 m behind the baseline, arm, backboard 1.2 m in from the baseline, ring at 3.05 m
    px = bx + s * 15.0
    board = bx + s * (14 - 1.2)
    hp.box(px - 0.1, by - 0.1, Z_COURT, px + 0.1, by + 0.1, 3.55, 'Steel')
    hp.box(min(px, board), by - 0.07, 3.30, max(px, board), by + 0.07, 3.45, 'Steel')
    hp.box(board - 0.025, by - 0.9, 2.90, board + 0.025, by + 0.9, 3.95, 'PaintWhite')
    for i in range(12):                                                          # ring, 0.45 m inside diameter
        a = 2 * math.pi * i / 12
        rx, ry = hx + 0.235 * math.cos(a), by + 0.235 * math.sin(a)
        hp.cyl(rx, ry, 3.035, 3.055, 0.035, 'Steel', 6)
    hp.box(min(board, hx - s * 0.235), by - 0.03, 3.03, max(board, hx - s * 0.235), by + 0.03, 3.06, 'Steel')
ln.obj('Courts_Basketball_Lines')
hp.obj('Courts_Basketball_Hoops')

# ------------------------------------------------------------------------------------------------ site fence + hedges
fr, fm = MB(), MB()
gate = ((0 - SITE[0] - 3.0, 0 - SITE[0] + 3.0),)                                  # 6 m main gate gap on the south side at x = 0
fence_run((SITE[0], SITE[1]), (SITE[2], SITE[1]), 2.4, 2.6, 0.03, gate, top_rail=False, square=True)
fence_run((SITE[0], SITE[3]), (SITE[2], SITE[3]), 2.4, 2.6, 0.03, top_rail=False, square=True)
fence_run((SITE[0], SITE[1]), (SITE[0], SITE[3]), 2.4, 2.6, 0.03, top_rail=False, square=True)
fence_run((SITE[2], SITE[1]), (SITE[2], SITE[3]), 2.4, 2.6, 0.03, top_rail=False, square=True)
fr.obj('Site_FencePosts')
fm.obj('Site_FenceMesh')

b = MB()
H = 'Hedge'
b.box(TEN[0], TEN[3] + 1.5, 0.0, TEN[2], TEN[3] + 2.5, 1.5, H)                    # north of the tennis courts
b.box(TEN[2] + 1.5, BB[1], 0.0, TEN[2] + 2.5, TEN[3] + 2.5, 1.5, H)               # east of the court block
b.box(-fx - RING - 2.0, -fy - STAND_GAP, 0.0, -fx - RING - 1.0, fy + RING, 1.2, H)      # west end of the field
b.box(-fx - RING - 2.0, fy + RING + 1.0, 0.0, fx + RING, fy + RING + 2.0, 1.2, H)       # north side of the field
for s in (-1, 1):                                                                 # either side of the gate path
    b.box(s * 3.0 - 0.5, SITE[1] + 2.0, 0.0, s * 3.0 + 0.5, STAND_BACK - 10.0, 1.2, H)
b.obj('Hedges')

# ================================================================================================= zones json (Godot coordinates)
def G(p):
    return [round(p[0], 3), round(p[2], 3), round(-p[1], 3)]


def bounds(x0, y0, x1, y1, z0, z1):
    return {'min': [round(x0, 3), round(z0, 3), round(-y1, 3)], 'max': [round(x1, 3), round(z1, 3), round(-y0, 3)]}


r1cx = (r1x0 + r1x1) / 2
zones = {
    'version': 1, 'map': 'the_racemod',
    'zones': {
        'large': {
            'label': 'Large', 'title': 'Field', 'drone_class': '5inch', 'grid': 3.048, 'fine_grid': 1.524,
            'bounds': bounds(-fx, -fy, fx, fy, Z_TURF, Z_TURF + 30.0), 'ground_y': Z_TURF,
            'camera': {'pos': G((-30.0, 175.0, 95.0)), 'look_at': G((-3.0, -5.0, 0.0)), 'fov': 55},
            'spawn': {'pos': G((-80.0, 0.0, Z_TURF)), 'yaw': -90.0},
            'cutaway': 'RMCUT_large', 'lights': []},
        'medium': {
            'label': 'Medium', 'title': 'Courts', 'drone_class': 'micro', 'grid': 1.524, 'fine_grid': 0.762,
            'bounds': bounds(TEN[0], BB[1], TEN[2], TEN[3], Z_COURT, Z_COURT + 12.0), 'ground_y': Z_COURT,
            'camera': {'pos': G((152.0, -52.0, 34.0)), 'look_at': G((116.0, 6.0, 0.0)), 'fov': 55},
            'spawn': {'pos': G((bx, by - 6.0, Z_COURT)), 'yaw': 0.0},
            'cutaway': 'RMCUT_medium', 'lights': []},
        'small': {
            'label': 'Small', 'title': 'Whoop room', 'drone_class': 'whoop', 'grid': 0.3048, 'fine_grid': 0.1524,
            'bounds': bounds(r1x0, RY_S, r1x1, RY_N, Z0, Z1), 'ground_y': Z0,
            'camera': {'pos': G((r1x1 - 0.3, RY_N - 0.3, Z1 - 0.25)), 'look_at': G((r1cx - 0.6, RY_S + 2.2, Z0 + 0.9)), 'fov': 95},
            'spawn': {'pos': G((r1cx, RY_S + 0.8, Z0)), 'yaw': 0.0},
            'cutaway': 'RMCUT_small',
            'lights': [{'pos': G(p), 'energy': 1.6, 'range': 7.0, 'color': [1.0, 0.93, 0.82]} for p in LIGHTS]},
    },
    'notes': {
        'coords': 'Godot: x = Blender x, y = Blender z, z = -Blender y; metres',
        'yaw': 'degrees about +Y as Node3D.rotation_degrees.y; 0 looks along -Z (Blender +Y, north); -90 looks along +X (east)',
        'fov': 'vertical field of view in degrees (Camera3D.fov, keep height)',
        'cutaway': 'hide every node whose name begins with this prefix for the top-down editor / overview of the zone',
    },
}
with open(DIST + '/racemod_zones.json', 'w') as f:
    json.dump(zones, f, indent=1)
sp = zones['zones']['large']['spawn']
manifest = {'spawn_point': [sp['pos'][0], round(sp['pos'][1] + 0.3, 3), sp['pos'][2], 0.0, round(math.radians(sp['yaw']), 6), 0.0, 1.0, 1.0, 1.0]}
with open(DIST + '/manifest.json', 'w') as f:
    json.dump(manifest, f, indent=1)

# ================================================================================================= finish, save, export
for o in bpy.data.objects:
    if o.type == 'MESH':
        o.data.name = o.name
        o['racemod'] = 'the_racemod first draft'
sc = bpy.context.scene
sc.unit_settings.system = 'METRIC'
tris = sum(len(p.vertices) - 2 for o in bpy.data.objects if o.type == 'MESH' for p in o.data.polygons)
print('BUILD objects', len(bpy.data.objects), 'tris', tris, 'materials', len(bpy.data.materials), 'images', len(bpy.data.images))
for o in sorted(bpy.data.objects, key=lambda o: o.name):
    print('  ', o.name, len(o.data.polygons), [m.name for m in o.data.materials])
bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)

if 'noexport' not in sys.argv:
    for o in bpy.data.objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=DIST + '/the_racemod.glb', export_format='GLB', export_apply=True, export_tangents=True,
                              export_yup=True, export_cameras=False, export_lights=False, export_extras=False,
                              export_image_format='AUTO', export_materials='EXPORT', export_texcoords=True, export_normals=True)
    print('EXPORTED', os.path.getsize(DIST + '/the_racemod.glb'))
print('DONE')
