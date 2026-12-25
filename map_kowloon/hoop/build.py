"""The park's basketball hoop, remade (owner 2026-12-25: "improve the model quality of the Basketball hoops and dont include the net. you can
use the hoop from baldwells house").

Story: goose-neck hoop of a Hong Kong district court, about six years outdoors.  Hot-dip galvanised steel under porcelain-blue powder coat, bolted
down through a base plate; a vinyl-covered foam pad laced round the post; a toughened glass board in an aluminium frame, its edge padded; the
rim is the owner's own from Baldwell's house (wall plate, two gussets, two braces, 12 net hooks, no net).  Rust starts at the welds and round the
bolts, balls have dulled the white lines, shoes and mop water have greyed the foot of the pad.

Same place, height and reach as the old one: post at X -1.25, glass front X 1.175, ring centre X 1.56, ring top 3.05 m.  +X looks into the court.
  blender -b --factory-startup --python build.py -- [--nobake] [--view=a,b] [--samples=32]
Writes hoop.npz (mesh, game axes), HP_{BaseColor,Normal,ORM}.png, hoop.blend, look_*.png
"""
import bpy, bmesh, math, os, sys
import numpy as np
from mathutils import Vector, Matrix
H = os.path.dirname(os.path.abspath(__file__)).replace('\\', '/') + '/'
ROOT = 'D:/ClaudeProjects/drone-gates'
sys.path[:0] = [ROOT + '/build', ROOT + '/build/cloth']
import gk_core as K, gk_parts as P, gk_metal as M, gk_asm
from gk_asm import Asm
from gk_metal import part, rod, disc
LIB = 'D:/ClaudeProjects/cc0-library/'
A_ = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OPT = {x[2:].split('=')[0]: x.split('=')[-1] for x in A_ if x.startswith('--')}
TAU = math.tau
PX = -1.25                       # post
GX = 1.175                       # front of the glass
RIM = Vector((1.473, 0, 3.018))  # origin of Baldwell's rim in here
Y1, Z0, Z1 = .90, 2.90, 3.95     # glass


# ------------------------------------------------------------------------------------------------ materials: real scans only
def srgb(h): return tuple(((int(h[i:i + 2], 16) / 255 + .055) / 1.055) ** 2.4 if int(h[i:i + 2], 16) > 10 else int(h[i:i + 2], 16) / 255 / 12.92 for i in (1, 3, 5))


class N:
    """small helper round one node tree"""
    def __init__(s, m): s.nt = m.node_tree; s.b = s.nt.nodes['Principled BSDF']; s.tc = s.nt.nodes.new('ShaderNodeTexCoord')
    def new(s, t, **k):
        n = s.nt.nodes.new('ShaderNode' + t)
        for a, v in k.items(): setattr(n, a, v)
        return n
    def link(s, a, b): s.nt.links.new(a, b)
    def src(s, name):
        i = s.b.inputs[name]
        if i.is_linked: return i.links[0].from_socket
        v = s.new('RGB') if name == 'Base Color' else s.new('Value'); v.outputs[0].default_value = i.default_value; return v.outputs[0]
    def scan(s, path, size, cs='Non-Color', stretch=(1, 1, 1)):
        mp = s.new('Mapping'); mp.inputs['Scale'].default_value = tuple(v / size for v in stretch); s.link(s.tc.outputs['Object'], mp.inputs['Vector'])
        t = s.new('TexImage', projection='BOX', projection_blend=.25); t.image = bpy.data.images.load(LIB + path, check_existing=True); t.image.colorspace_settings.name = cs; s.link(mp.outputs['Vector'], t.inputs['Vector']); return t.outputs['Color']
    def grey(s, c): n = s.new('RGBToBW'); s.link(c, n.inputs[0]); return n.outputs[0]
    def rng(s, v, a, b, c=0., d=1.):
        n = s.new('MapRange'); s.link(v, n.inputs['Value']); [setattr(n.inputs[k], 'default_value', x) for k, x in zip(('From Min', 'From Max', 'To Min', 'To Max'), (a, b, c, d))]; return n.outputs['Result']
    def op(s, o, a, b):
        n = s.new('Math', operation=o)
        for i, v in enumerate((a, b)):
            if isinstance(v, (int, float)): n.inputs[i].default_value = v
            else: s.link(v, n.inputs[i])
        return n.outputs[0]
    def mix(s, f, a, b, mode='MIX'):
        n = s.new('Mix', data_type='RGBA', blend_type=mode)
        for i, v in ((0, f), (6, a), (7, b)):
            if isinstance(v, (int, float, tuple)): n.inputs[i].default_value = v if i == 0 else (*v, 1)
            else: s.link(v, n.inputs[i])
        return n.outputs[2]
    def crease(s, d=.03):
        """1 in the corners between parts, 0 on open faces"""
        n = s.new('AmbientOcclusion', samples=8); n.inputs['Distance'].default_value = d; return s.rng(n.outputs['AO'], .45, .92, 1., 0.)
    def height(s, a, b): g = s.new('NewGeometry'); q = s.new('SeparateXYZ'); s.link(g.outputs['Position'], q.inputs[0]); return s.rng(q.outputs['Z'], a, b)
    def set(s, name, v): s.link(v, s.b.inputs[name])


def base(name, col, scan=None, k=.35, rough=(.35, .55), metal=0.):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (*col, 1); b.inputs['Metallic'].default_value = metal; m.diffuse_color = (*col, 1)
    if scan: P._scan(m, scan, k); M._rough(m, *rough)
    return m, N(m)


def rust(n, amount, size=.55, spread=.03):
    """rust that creeps out of welds and corners: the crease mask broken up by a rust scan, coloured by another"""
    c = n.crease(spread); s = n.grey(n.scan('polyhaven/metals/rusty_metal_03/' + first('polyhaven/metals/rusty_metal_03', 'diff'), size, 'sRGB'))
    f = n.op('MULTIPLY', n.op('MULTIPLY', c, n.rng(s, .10, .22, 1., 0.)), amount); col = n.scan('polyhaven/metals/rusty_metal_03/' + first('polyhaven/metals/rusty_metal_03', 'diff'), .8, 'sRGB')
    n.set('Base Color', n.mix(f, n.src('Base Color'), n.mix(1., col, (1.35, 1.05, .85), 'MULTIPLY'))); r = n.src('Roughness'); n.set('Roughness', n.op('MAXIMUM', r, n.op('MULTIPLY', f, .85)))


def first(d, k): return sorted(f for f in os.listdir(LIB + d) if k.lower() in f.lower() and f.lower().endswith(('.jpg', '.png')))[0]
def imp(name, kind='Color'): d = 'ambientcg/imperfections/' + name; return d + '/' + (first(d, kind) if any(kind.lower() in f.lower() for f in os.listdir(LIB + d)) else first(d, 'Roughness'))


def weather(n, lo=.90, hi=1.05, size=1.7):
    """slow change of tone over the whole part (sun, rain): a smear scan as a multiplier"""
    s = n.grey(n.scan(imp('SurfaceImperfections004'), size)); n.set('Base Color', n.mix(1., n.src('Base Color'), n.tint(n.rng(s, .15, .75, hi, lo)), 'MULTIPLY'))
def _tint(s, v): c = s.new('CombineColor'); [s.link(v, c.inputs[i]) for i in range(3)]; return c.outputs[0]
N.tint = _tint


def runs(n, amount=.35):
    """water runs down the steel"""
    s = n.grey(n.scan(imp('Leaking003'), 1.1)); f = n.op('MULTIPLY', n.rng(s, .35, .8), amount); n.set('Base Color', n.mix(f, n.src('Base Color'), (.055, .058, .055)))


def mats():
    blue = srgb('#1b5796')
    m, n = base('Steel_HoopBlue', blue, 'painted', .30, (.34, .56)); weather(n); runs(n, .16); rust(n, .85); P._dirt(m, .5, .35)
    m, n = base('PVC_HoopPad', tuple(v * .92 for v in blue), 'plastic', .55, (.40, .62)); weather(n, .92, 1.04, .9)
    s = n.grey(n.scan(imp('Scratches003'), .7)); f = n.op('MULTIPLY', n.op('MULTIPLY', n.rng(s, .45, .8), n.height(2.1, .3)), .42); n.set('Base Color', n.mix(f, n.src('Base Color'), (.30, .34, .38)))   # scuffs of shoes and balls, more of them low down
    c = n.crease(.02); n.set('Base Color', n.mix(n.op('MULTIPLY', c, .45), n.src('Base Color'), (.03, .04, .05))); P._dirt(m, .55, .70)
    m, n = base('Aluminium_Hoop', (.66, .67, .69), 'metal', .35, (.30, .50), 1.); weather(n, .86, 1.03, .8); m['cheats'] = 1
    m, n = base('Steel_HoopZinc', (.52, .53, .54), 'metal', .5, (.42, .62), 1.); rust(n, .9, .3, .02)
    m, n = base('Rubber_HoopEdge', (.030, .032, .036), 'plastic', .7, (.55, .78)); weather(n, .8, 1.25, .5)
    m, n = base('Plastic_HoopInk', (.80, .80, .77), 'plastic', .25, (.36, .55)); s = n.grey(n.scan(imp('Smear002'), .8)); n.set('Base Color', n.mix(n.op('MULTIPLY', n.rng(s, .3, .8), .20), n.src('Base Color'), (.36, .28, .22))); m['cheats'] = 1   # the ball leaves brown smears on the white
    m, n = base('Plastic_HoopRim', (1, 1, 1), 'painted', .30, (.38, .58)); u = n.new('UVMap', uv_map='UVMap'); t = n.new('TexImage'); t.image = bpy.data.images.load(H + 'src_base.png', check_existing=True); n.link(u.outputs[0], t.inputs['Vector']); n.set('Base Color', t.outputs['Color']); m['cheats'] = 1


# ------------------------------------------------------------------------------------------------ geometry
def box(mb, x0, x1, y0, y1, z0, z1, mat=0): K.box(mb, (x1 - x0, y1 - y0, z1 - z0), ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), mat)


def slab(mb, poly, n, t, mat=0):
    """flat plate: outline poly (3D points), thickness t along the direction n, half to each side"""
    d = Vector(n).normalized() * t / 2; a, b = mb.add([Vector(p) - d for p in poly]), mb.add([Vector(p) + d for p in poly]); k = len(poly)
    for i in range(k): j = (i + 1) % k; mb.face((a[i], a[j], b[j], b[i]), mat)
    K.cap_strip(mb, a[::-1], mat); K.cap_strip(mb, b, mat)


def oct_(hy, hz, c, x, z, y=0.): return [(x, y + u, z + v) for u, v in ((-hy + c, -hz), (hy - c, -hz), (hy, -hz + c), (hy, hz - c), (hy - c, hz), (-hy + c, hz), (-hy, hz - c), (-hy, -hz + c))]


def frame(mb, prof, y1=Y1, z0=Z0, z1=Z1, mat=0):
    """mitred frame in the plane of the board; prof = closed section of (outwards, x)"""
    R = [mb.add([(x, sy * (y1 + o), (z1 + o) if sz > 0 else (z0 - o)) for o, x in prof]) for sy, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]; k = len(prof)
    for i in range(4):
        a, b = R[i], R[(i + 1) % 4]
        for j in range(k): q = (j + 1) % k; mb.face((a[j], b[j], b[q], a[q]), mat)


ARC, R0, ZA = 80., .92, 2.2637
def neck(n=13):
    """centre line of the goose neck"""
    a = [math.radians(ARC * i / (n - 1)) for i in range(n)]; L = [Vector((PX + R0 * (1 - math.cos(t)), 0, ZA + R0 * math.sin(t))) for t in a]; d = Vector((math.sin(a[-1]), 0, math.cos(a[-1]))); return [Vector((PX, 0, 2.20))] + L + [L[-1] + d * ((.940 - L[-1].x) / d.x)]


def strut(mb, p, q, r, n=12, tab=.075):
    """round strut whose ends are pressed flat and bolted to a lug"""
    p, q = Vector(p), Vector(q); d = (q - p).normalized(); L = (q - p).length; pr = K.circle(r, n, TAU / (2 * n)); K.sweep(mb, [p, p + d * tab * .75, p + d * tab * 1.6, q - d * tab * 1.6, q - d * tab * .75, q], pr, scales=[(.30, 1.25), (.30, 1.25), (1, 1), (1, 1), (.30, 1.25), (.30, 1.25)], s0=Vector((0, 1, 0)) if abs(d.y) < .9 else Vector((1, 0, 0)))


def thin(bm):
    """the ring is 48 x 16 faces of 5 mm: rebuilt as 48 x 8 from every second edge line, each corner keeps its own place in the paint"""
    c = RIM + Vector((.0874, 0, 0)); ix = {}; uv = bm.loops.layers.uv.active
    for v in bm.verts:
        d = v.co - c; rho = math.hypot(d.x, d.y); a, b = (rho - .24058) / .01203, (d.z - .01545) / .01615            # the section is an ellipse, 24 x 32 mm
        if abs(math.hypot(a, b) - 1) < .03: q, p = math.atan2(d.y, d.x) / TAU * 48, math.atan2(b, a) / TAU * 16; abs(q - round(q)) < .1 and abs(p - round(p)) < .1 and ix.__setitem__(v, (round(q) % 48, round(p) % 16))
    cell = {}
    for f in bm.faces:
        if all(v in ix for v in f.verts):
            I, J = [sorted({ix[v][k] for v in f.verts}) for k in (0, 1)]
            if len(I) == 2 and len(J) == 2: i = I[1] if I == [0, 47] else I[0]; j = J[1] if J == [0, 15] else J[0]; cell.setdefault((i, j), []).append(f)
    at = lambda i, j, v: next(l[uv].uv.copy() for f in cell[i % 48, j % 16] for l in f.loops if ix[l.vert] == (v[0] % 48, v[1] % 16)); V_ = {q: v for v, q in ix.items()}; assert len(cell) == 768 and len(V_) == 768, (len(cell), len(V_))
    cut = [sum((at(i, j - 1, (i, j)) - at(i, j, (i, j))).length > 1e-4 for i in range(48)) for j in range(16)]; par = min((0, 1), key=lambda p: sum(cut[p + 1::2] + ([cut[0]] if p else []))); new = []
    for i in range(48):
        for j in range(par, 16 + par, 2): new.append(([V_[(i + a) % 48, (j + b) % 16] for a, b in ((0, 0), (1, 0), (1, 2), (0, 2))], [at(i, j + (b > 0), (i + a, j + b)) for a, b in ((0, 0), (1, 0), (1, 2), (0, 2))]))
    side = [f.normal.dot(f.calc_center_median() - c - Vector((f.calc_center_median().x - c.x, f.calc_center_median().y - c.y, 0)).normalized() * .2406) for f in cell[0, 0]][0]; bmesh.ops.delete(bm, geom=[f for q in cell.values() for f in q], context='FACES_ONLY'); n = 0
    for vs, us in new:
        f = bm.faces.new(vs); f.smooth = True
        for l, u in zip(f.loops, us): l[uv].uv = u
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context='EDGES'); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS'); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); print('RING rebuilt', len(new), 'quads, seams', cut, 'start', par, flush=True)


def rim_mesh():
    """Baldwell's rim (read only copy in src.npz); its lower bolts and the foot of its plate go up 35 mm so that it clears the padded edge of the board"""
    z = np.load(H + 'src.npz'); V, I, U = z['POSITION'].astype(float), z['I'].reshape(-1, 3), z['TEXCOORD_0'].astype(float); u, inv = np.unique(V.round(5), axis=0, return_inverse=True); inv = inv.ravel(); par = np.arange(len(u))
    def f(i):
        while par[i] != i: par[i] = par[par[i]]; i = par[i]
        return i
    for t in inv[I]: a, b, c = map(f, t); par[b] = a; par[f(c)] = a
    isl = np.array([f(i) for i in range(len(u))])[inv]; hooks = np.zeros(len(V), bool); up = .035
    for k in np.unique(isl):
        w = np.flatnonzero(isl == k); lo, hi = V[w].min(0), V[w].max(0)
        if hi[0] < -.26 and hi[1] - lo[1] > .15: V[w[V[w, 1] < -.10], 1] += up                     # the plate
        elif hi[0] < -.26 and hi[1] < -.05: V[w, 1] += up                                          # lower washers, nuts, stud ends
        elif lo[1] < -.10 and hi[1] - lo[1] > .09: q = w[V[w, 1] < -.004]; V[q, 1] = -.004 + (V[q, 1] + .004) * (.105 - up) / .105     # gussets
        elif hi[0] - lo[0] < .03 and hi[1] < .010 and lo[0] > -.16: hooks[w] = True
    P3 = np.stack([V[:, 0], -V[:, 2], V[:, 1]], 1) + np.array(RIM); out = []
    for name, sel in (('Rim', ~hooks), ('RimHooks', hooks)):
        T = I[sel[I[:, 0]]]; id_, inv2 = np.unique(T, return_inverse=True); me = bpy.data.meshes.new('HP.' + name); me.from_pydata(P3[id_].tolist(), [], inv2.reshape(-1, 3).tolist()); uv = me.uv_layers.new(name='UVMap'); vi = np.empty(len(me.loops), int); me.loops.foreach_get('vertex_index', vi); q = U[id_][vi]; q[:, 1] = 1 - q[:, 1]; uv.data.foreach_set('uv', q.ravel()); bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); name == 'Rim' and thin(bm); bm.to_mesh(me); bm.free()
        me.polygons.foreach_set('use_smooth', [True] * len(me.polygons)); me.set_sharp_from_angle(angle=math.radians(50 if name == 'Rim' else 35)); me.materials.append(bpy.data.materials['Plastic_HoopRim']); out.append(me)
    ob = bpy.data.objects.new('tmp', out[1]); bpy.context.scene.collection.objects.link(ob); m = ob.modifiers.new('d', 'DECIMATE'); m.ratio = .11; me = bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get())); me.name = 'HP.RimHooks.low'; bpy.data.objects.remove(ob); return out[0], me


def build():
    a = Asm('HP', 'Basketball_Hoop', 'C_5inch'); BL, ZN, AL = 'Steel_HoopBlue', 'Steel_HoopZinc', 'Aluminium_Hoop'; NK_ = neck(); c45 = [(math.cos(TAU * i / 8), math.sin(TAU * i / 8)) for i in range(8)]
    # ---- foot: plate on the slab, post, eight gussets; bolts and welds go into the normal map
    part(a, 'Plate', lambda mb: slab(mb, [(PX + v, u, .012) for _, u, v in oct_(.25, .25, .05, 0, 0)], (0, 0, 1), .024), [BL], sharp=30)
    part(a, 'Post', lambda mb: K.sweep(mb, [(PX, 0, .020), (PX, 0, .26)], K.circle(.1095, 24)), [BL], sharp=40)
    def gus(mb):
        for u, v in c45[::2]:
            for s in (-1, 1):
                o = Vector((PX - v * s * .055, u * s * .055, 0)); d = Vector((u, v, 0)); r = math.sqrt(.1095 ** 2 - .055 ** 2) - .004
                slab(mb, [o + d * r + Vector((0, 0, .022)), o + d * .225 + Vector((0, 0, .022)), o + d * .225 + Vector((0, 0, .045)), o + d * (r + .02) + Vector((0, 0, .175)), o + d * r + Vector((0, 0, .175))], (-v, u, 0), .010)
    part(a, 'Gusset', gus, [BL], sharp=30)
    def fsk(mb):
        for i in (-1, 1):
            for j in (-1, 1): p = (PX + i * .19, j * .19); disc(mb, (*p, .024), (0, 0, 1), .032, .004, 20, 0); disc(mb, (*p, .028), (0, 0, 1), .021, .016, 6, 0); disc(mb, (*p, .044), (0, 0, 1), .011, .016, 12, 0)
    part(a, 'FootSkin', fsk, [ZN], sharp=30, relief=.040)
    # ---- collar above the pad, reducer, goose neck
    part(a, 'Neck', lambda mb: K.sweep(mb, [(PX, 0, 2.08), (PX, 0, 2.155), (PX, 0, 2.225)] + NK_[1:], K.circle(.084, 20), scales=[1.304, 1.304] + [1.] * (len(NK_)), up=(0, 1, 0)), [BL], sharp=50)
    def weld(mb):
        for z, r in ((2.155, .1095), (2.225, .084)): K.sweep(mb, [(PX + math.cos(t) * r, math.sin(t) * r, z) for t in np.arange(40) / 40 * TAU], K.circle(.0065, 8), closed=True, up=(0, 0, 1))
    part(a, 'NeckWeld', weld, [BL], sharp=80, relief=.010)
    # ---- head: flange pair, stub, uprights, cross member, plate behind the ring, sleeves through to the glass
    zh = 3.42
    def head(mb):
        slab(mb, oct_(.14, .13, .03, .941, zh), (1, 0, 0), .012); slab(mb, oct_(.14, .13, .03, .954, zh), (1, 0, 0), .012); box(mb, .958, 1.087, -.09, .09, zh - .055, zh + .055)
        for s in (1, -1): slab(mb, [(.937, 0, zh + s * .070), (.937, 0, zh + s * .125), (.915, 0, zh + s * .125), (.79, 0, zh + s * .082 - .024), (.79, 0, zh + s * .070 - .024)][::s], (0, 1, 0), .010)
        box(mb, 1.085, 1.135, -.237, .237, zh - .06, zh + .06); box(mb, 1.121, 1.135, -.237, .237, 2.918, 3.105)
        for s in (-1, 1): box(mb, 1.085, 1.135, s * .260 - .025, s * .260 + .025, 2.889, 3.961)
    part(a, 'Head', head, [BL], sharp=30)
    def slv(mb):
        for y in (-.055, .055):
            for z in (2.9325, 3.0575): K.sweep(mb, [(1.133, y, z), (1.164, y, z)], K.circle(.013, 10))
    part(a, 'Sleeves', slv, [ZN], sharp=40)
    def hsk(mb):
        for y in (-.105, .105):
            for z in (-.095, .095): disc(mb, (.935, y, zh + z), (-1, 0, 0), .020, .003, 16, 1); disc(mb, (.932, y, zh + z), (-1, 0, 0), .013, .012, 6, 1); disc(mb, (.960, y, zh + z), (1, 0, 0), .013, .012, 6, 1)
        for y in (-.055, .055):
            for z in (2.9325, 3.0575): disc(mb, (1.121, y, z), (-1, 0, 0), .018, .003, 16, 1); disc(mb, (1.118, y, z), (-1, 0, 0), .012, .011, 6, 1)
        for y in (-.26, .26):
            for z in (2.915, 3.10, 3.60, 3.935): disc(mb, (1.085, y, z), (-1, 0, 0), .010, .006, 12, 1)
        K.sweep(mb, [(.933, .086 * math.cos(t), zh - .001 + .0875 * math.sin(t)) for t in np.arange(40) / 40 * TAU], K.circle(.007, 8), closed=True, up=(1, 0, 0), mat=0)
    part(a, 'HeadSkin', hsk, [BL, ZN], sharp=30, relief=.022)
    # ---- struts: two from the neck to the foot of the uprights, two stays to the upper corners
    t = math.radians(38); ax = Vector((PX + R0 * (1 - math.cos(t)), 0, ZA + R0 * math.sin(t))); tn = Vector((math.sin(t), 0, math.cos(t))); up_ = Vector((-tn.z, 0, tn.x))
    s_ = [(ax + Vector((.055, s * .100, -.045)), Vector((1.078, s * .255, 2.985)), .021) for s in (-1, 1)]; k = .62; ar = NK_[-1] + (NK_[-2] - NK_[-1]) * k; st = [(ar + Vector((0, s * .098, .030)), Vector((1.120, s * .800, 3.880)), .0135) for s in (-1, 1)]
    LINES[:] = s_ + st
    def struts(mb):
        for p, q, r in s_ + st: strut(mb, p, q, r, 12 if r > .02 else 10, .075 if r > .02 else .055)
    part(a, 'Struts', struts, [BL], sharp=45)
    def lugs(mb):
        for (p, q, r), s in zip(s_, (-1, 1)):
            slab(mb, [Vector((p.x, 0, p.z)) + Vector((dx, s * y, dz)) for dx, dz, y in ((-.06, -.035, .070), (.05, -.035, .070), (.075, .0, .104), (.05, .045, .104), (-.06, .035, .070))], (0, 1, 0), .010) if False else box(mb, p.x - .055, p.x + .045, min(s * .060, s * .112), max(s * .060, s * .112), p.z - .035, p.z + .035)
            box(mb, q.x - .030, 1.087, q.y - .012, q.y + .012, q.z - .045, q.z + .040)
        for (p, q, r), s in zip(st, (-1, 1)): box(mb, p.x - .040, p.x + .050, min(s * .064, s * .108), max(s * .064, s * .108), p.z - .028, p.z + .024); box(mb, q.x - .012, 1.138, q.y - .035, q.y + .035, q.z - .030, q.z + .035)
    part(a, 'Lugs', lugs, [BL], sharp=30)
    def lsk(mb):
        for (p, q, r), s in zip(s_, (-1, 1)): disc(mb, (p.x, s * .112, p.z), (0, s, 0), .014, .010, 6, 0); [disc(mb, (q.x, q.y + e * .012, q.z), (0, e, 0), .013, .010, 6, 0) for e in (-1, 1)]
        for (p, q, r), s in zip(st, (-1, 1)): disc(mb, (p.x, s * .108, p.z), (0, s, 0), .011, .009, 6, 0); disc(mb, (q.x - .012, q.y, q.z), (-1, 0, 0), .011, .009, 6, 0)
    part(a, 'LugSkin', lsk, [ZN], sharp=30, relief=.020)
    # ---- board: aluminium frame with its lip on the glass, white lines printed on the glass, rubber on the lower edge
    part(a, 'Frame', lambda mb: frame(mb, [(-.020, GX + .0002), (-.020, GX + .006), (.012, GX + .006), (.015, GX + .003), (.015, 1.138), (.012, 1.135), (-.030, 1.135), (-.030, 1.1628)]), [AL], sharp=25)
    def isk(mb):
        for y in np.linspace(-.80, .80, 7):
            for z in (Z0 - .003, Z1 + .003): disc(mb, (GX + .006, y, z), (1, 0, 0), .0055, .0022, 12, 0)
        for z in np.linspace(3.10, 3.75, 3): [disc(mb, (GX + .006, s * (Y1 + .003), z), (1, 0, 0), .0055, .0022, 12, 0) for s in (-1, 1)]
    part(a, 'FrameSkin', isk, [ZN], sharp=30, relief=.006)
    def ink(mb):
        q = lambda o0, o1: [(o0, GX + .0004), (o0, GX + .0014), (o1, GX + .0014), (o1, GX + .0004)]; frame(mb, q(-.0205, -.070)); frame(mb, q(0, -.050), .295, 3.05, 3.50)
    part(a, 'Ink', ink, ['Plastic_HoopInk'], sharp=30)
    def edge(mb):
        pr = [(.013, GX + .0062), (-.004, GX + .0062), (-.004, GX + .014), (.004, GX + .020), (.036, GX + .020), (.044, GX + .012), (.044, 1.128), (.036, 1.120), (.013, 1.120)]
        S = [lambda o, s=s, z=z: (s * (Y1 + o), z) for s, z in ((-1, 3.26), (-1, Z0 + .035))] + [lambda o: (-(Y1 + o * .90), Z0 - o * .90 + .0), lambda o: (-(Y1 - .035), Z0 - o), lambda o: (-.30, Z0 - o), lambda o: (.30, Z0 - o), lambda o: (Y1 - .035, Z0 - o), lambda o: (Y1 + o * .90, Z0 - o * .90), lambda o: (Y1 + o, Z0 + .035), lambda o: (Y1 + o, 3.26)]
        R = [mb.add([(x, *f(o)) for o, x in pr]) for f in S]; n = len(pr)
        for u, v in zip(R, R[1:]): [mb.face((u[j], v[j], v[(j + 1) % n], u[(j + 1) % n]), 0) for j in range(n)]
        K.cap_strip(mb, R[0], 0); K.cap_strip(mb, R[-1][::-1], 0)
    part(a, 'EdgePad', edge, ['Rubber_HoopEdge'], sharp=50)
    # ---- post pad: foam in vinyl; the skin over it carries welts, the lapped seam at the back and the soft creases of the cover
    z0, z1, r = .16, 2.08, .200
    part(a, 'PostPad', lambda mb: K.sweep(mb, [(PX, 0, z) for z in (z0, z0 + .005, z0 + .030, z1 - .030, z1 - .005, z1)], K.circle(r, 28), scales=[.905, .962, 1., 1., .962, .905]), ['PVC_HoopPad'], sharp=60)
    def psk(mb):
        na, nz = 168, 190; rg = np.random.default_rng(4); Z = np.linspace(z0 + .012, z1 - .012, nz); A = np.arange(na) / na * TAU; zz, aa = np.meshgrid(Z, A, indexing='ij'); body = np.interp(zz, [z0, z0 + .005, z0 + .030, z1 - .030, z1 - .005, z1], np.array([.905, .962, 1., 1., .962, .905])) * r; h = np.zeros_like(zz)
        for _ in range(64):                                                                         # short creases that start at a welt or at the seam and run out
            e = rg.integers(3); a0 = rg.uniform(0, TAU) if e < 2 else math.pi + rg.choice((-1, 1)) * .16; zc = (z0 + .05, z1 - .05, rg.uniform(.3, 1.95))[e]; L = rg.uniform(.05, .16); w = rg.uniform(.005, .010); dirn = rg.uniform(-.5, .5) + (0 if e < 2 else math.pi / 2); da = (aa - a0 + math.pi) % TAU - math.pi; u = da * r; v = zz - zc; s = (v if e == 0 else -v) if e < 2 else u * (-1 if a0 < math.pi else 1); t_ = np.where(e < 2, u, v) - dirn * .25 * s * (1 if e < 2 else 0); h += -rg.uniform(.0012, .0030) * np.exp(-(t_ / w) ** 2) * np.clip(1 - np.abs(s - L / 2) / (L / 2), 0, 1) ** .7
        back = (aa - math.pi + math.pi) % TAU - math.pi; lap = np.clip((.085 - np.abs(np.where(back > 0, back * 1.0, back * 2.4))) / .02, 0, 1); h += .0022 * lap; h += .0036 * (np.exp(-((zz - z0 - .040) / .005) ** 2) + np.exp(-((zz - z1 + .040) / .005) ** 2)); h -= .0012 * (np.exp(-((zz - z0 - .053) / .004) ** 2) + np.exp(-((zz - z1 + .053) / .004) ** 2))
        R = body + .0030 + h; I = np.array(mb.add(np.stack([PX + R * np.cos(aa), R * np.sin(aa), zz], -1).reshape(-1, 3).tolist())).reshape(nz, na)
        for i in range(nz - 1):
            for j in range(na): q = (j + 1) % na; mb.face((int(I[i, j]), int(I[i, q]), int(I[i + 1, q]), int(I[i + 1, j])), 0)
    part(a, 'PadSkin', psk, ['PVC_HoopPad'], sharp=80, relief=.010)
    for nm, me in zip(('Rim', 'RimHooks'), rim_mesh()): a.add(nm, me)
    gl = bpy.data.meshes.new('Glass'); mb = K.MB(); box(mb, GX - .012, GX, -Y1, Y1, Z0, Z1); gl = K.to_mesh(mb, 'Glass', []); g = bpy.data.objects.new('Glass', gl); bpy.context.scene.collection.objects.link(g); return a, g


def collider():
    """what a drone can hit, plain: the ring stays a ring (drones fly through it)"""
    mb = K.MB(); NK_ = neck(6); zh = 3.42; box(mb, PX - .25, PX + .25, -.25, .25, 0, .024); K.sweep(mb, [(PX, 0, .02), (PX, 0, .17)], K.circle(.16, 8)); K.sweep(mb, [(PX, 0, .16), (PX, 0, 2.08)], K.circle(.203, 12)); K.sweep(mb, [(PX, 0, 2.08)] + NK_, K.circle(.086, 8), up=(0, 1, 0)); box(mb, .935, .960, -.14, .14, zh - .13, zh + .13); box(mb, .958, 1.087, -.09, .09, zh - .055, zh + .055)
    box(mb, 1.085, 1.135, -.237, .237, zh - .06, zh + .06); box(mb, 1.121, 1.135, -.237, .237, 2.918, 3.105); [box(mb, 1.085, 1.135, s * .260 - .025, s * .260 + .025, 2.889, 3.961) for s in (-1, 1)]; box(mb, 1.135, GX + .006, -Y1 - .015, Y1 + .015, Z0 - .015, Z1 + .015); box(mb, 1.120, GX + .020, -Y1 - .044, Y1 + .044, Z0 - .044, Z0 - .004); [box(mb, 1.120, GX + .020, min(s * (Y1 + .004), s * (Y1 + .044)), max(s * (Y1 + .004), s * (Y1 + .044)), Z0 - .044, 3.26) for s in (-1, 1)]
    for p, q, r in LINES: K.sweep(mb, [p, q], K.circle(r * 1.2, 4), s0=Vector((0, 1, 0)))
    box(mb, GX, GX + .022, -.08, .08, 2.908, 3.083); box(mb, GX, 1.355, -.05, .05, 2.975, 3.022); K.sweep(mb, [RIM + Vector((.087 + .2406 * math.cos(t), .2406 * math.sin(t), .0155)) for t in np.arange(24) / 24 * TAU], K.circle(.0140, 6), closed=True, up=(0, 0, 1)); me = K.to_mesh(mb, 'HoopCollider', []); o = bpy.data.objects.new('HoopCollider', me); bpy.context.scene.collection.objects.link(o); o.hide_render = True; return o


LINES = []


def arrays(ob):
    """mesh as the game wants it: corner points that share place, normal and UV are one"""
    me = ob.data; me.calc_loop_triangles(); n = len(me.loops); vi = np.empty(n, int); me.loops.foreach_get('vertex_index', vi); co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3); nr = np.empty(n * 3, np.float32); me.corner_normals.foreach_get('vector', nr); nr = nr.reshape(-1, 3)
    uv = np.zeros((n, 2), np.float32); me.uv_layers and me.uv_layers[0].data.foreach_get('uv', q := np.empty(n * 2, np.float32)) ; uv = q.reshape(-1, 2).copy() if me.uv_layers else uv; uv[:, 1] = 1 - uv[:, 1]; T = np.empty(len(me.loop_triangles) * 3, int); me.loop_triangles.foreach_get('loops', T)
    W = np.array(ob.matrix_world); X = co[vi] @ W[:3, :3].T + W[:3, 3]; nr = nr @ W[:3, :3].T; g = lambda v: np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1); key = np.c_[g(X).round(5), g(nr).round(3), uv.round(5)]; _, first_, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); return g(X)[first_].astype('f4'), g(nr)[first_].astype('f4'), uv[first_], inv.ravel()[T].astype('u4')


def main():
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    import gk_scene
    mats(); a, glass = build(); bpy.context.view_layer.update(); obs = [o for o in a.coll.objects if o.type == 'MESH']
    print('TURNED', M.orient_solids(obs), M.orient_skins(obs), flush=True)
    for o in obs: o['dirt'] = 1.
    rep, _ = gk_asm.check_all(); tri = {}; [tri.__setitem__(o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)) for o in obs if not o.get('relief')]; print('HOOP tris', sum(tri.values()), tri, 'bad', rep[a.name]['bad'][:6], flush=True)
    sc = bpy.context.scene; gm = bpy.data.materials.new('GlassLook'); gm.use_nodes = True; nt = gm.node_tree; tr, gs, mx = nt.nodes.new('ShaderNodeBsdfTransparent'), nt.nodes.new('ShaderNodeBsdfGlossy'), nt.nodes.new('ShaderNodeMixShader'); tr.inputs[0].default_value = (.90, .94, .92, 1); gs.inputs['Roughness'].default_value = .03; mx.inputs[0].default_value = .07; nt.links.new(tr.outputs[0], mx.inputs[1]); nt.links.new(gs.outputs[0], mx.inputs[2]); nt.links.new(mx.outputs[0], nt.nodes['Material Output'].inputs['Surface']); glass.data.materials.append(gm)
    cpu = lambda: (setattr(sc.cycles, 'device', 'CPU'), setattr(sc.render, 'threads_mode', 'FIXED'), setattr(sc.render, 'threads', 7))
    if 'nobake' not in OPT:
        src = open(ROOT + '/build/bake_pbr.py', encoding='utf8').read(); src = src[:src.index('\ndone = []')].replace("OUT = ROOT + '/textures'", f"OUT = '{H}bake'"); ns = {'__name__': 'bakelib'}; exec(compile(src, 'bake_pbr', 'exec'), ns); cpu(); glass.hide_render = True
        print('BAKED', ns['bake_gate'](a.coll), flush=True); glass.hide_render = False; J = next(o for o in a.coll.objects if o.name.endswith('_PBR')); q = arrays(J); g = arrays(glass); np.savez(H + 'hoop.npz', P=q[0], N=q[1], UV=q[2], I=q[3], gP=g[0], gN=g[1], gUV=g[2], gI=g[3], cP=(c := arrays(collider()))[0], cN=c[1], cUV=c[2], cI=c[3]); print('COLLIDER', len(c[3]) // 3); print('MESH', len(q[0]), 'verts', len(q[3]) // 3, 'tris', q[0].min(0), q[0].max(0), flush=True); bpy.ops.wm.save_as_mainfile(filepath=H + 'hoop.blend')
    V = dict(full=((.05, 0, 1.98), 7.6, (.55, -1., .10), 42), head=((1.1, 0, 3.3), 3.0, (1., -.8, -.12), 50), back=((.9, 0, 3.3), 3.2, (-1., -.75, .10), 45), foot=((-1.25, 0, .45), 1.7, (.7, -1., .35), 50), rim=((1.42, 0, 3.0), 1.25, (.75, -1., .35), 55), neck=((-.8, 0, 2.6), 2.4, (-.6, -1., .1), 50))
    if OPT.get('view') != 'none':
        gk_scene.setup(samples=int(OPT.get('samples', 40)), res=(1100, 820)); cpu(); gk_scene.ground(material=ground_mat())
        for k in OPT.get('view', ','.join(V)).split(','):
            c, d, v, f = V[k]; cam = bpy.data.objects.get('cam') or bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); cam.name = 'cam'; cam.name in sc.collection.objects or sc.collection.objects.link(cam); cam.data.lens = f; cam.location = Vector(c) + Vector(v).normalized() * d; cam.rotation_euler = (Vector(c) - cam.location).to_track_quat('-Z', 'Y').to_euler(); sc.camera = cam; sc.render.filepath = H + f'look_{k}.png'; bpy.ops.render.render(write_still=True); print('LOOK', k, flush=True)


def ground_mat():
    m = bpy.data.materials.new('court'); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (.20, .20, .19, 1); b.inputs['Roughness'].default_value = .8; return m


main()
