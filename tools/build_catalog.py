"""Second stage of the gate pack (plain Python, PIL + numpy).

  python tools/build_catalog.py [--notex] [--noicons]

Reads   work/raw/<ID>.json                (from tools/export_gates.py)
        drone-gates/report/gates.json     (names, classes, catalogue order)
        drone-gates/textures/<ID>/*.png   (baked maps, only resized here)
        drone-gates/renders/g_<ID>_0.png  (review renders -> icons, unless work/icons_src/<ID>.png exists)
Writes  godot/racemod/gates/<ID>_BaseColor|Normal|ORM|Emission.png (+ .import), patches <ID>.gltf materials,
        godot/racemod/icons/<ID>.png (+ .import), godot/racemod/gates/catalog.json
"""
import json, os, sys, math, glob, re, hashlib
import numpy as np
from PIL import Image

ROOT = 'D:/ClaudeProjects/zone-racemod'
SRC = 'D:/ClaudeProjects/drone-gates'
OUT = ROOT + '/godot/racemod/gates'
ICONS = ROOT + '/godot/racemod/icons'
RAW = ROOT + '/work/raw'
NOTEX = '--notex' in sys.argv
NOICONS = '--noicons' in sys.argv
os.makedirs(ICONS, exist_ok=True)

report = json.load(open(SRC + '/report/gates.json'))['gates']

TEX_IMPORT = '''[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=%d
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=1
roughness/src_normal=""
process/fix_alpha_border=false
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
'''
ICON_IMPORT = '''[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=0
compress/normal_map=2
mipmaps/generate=false
roughness/mode=1
process/fix_alpha_border=true
process/size_limit=0
detect_3d/compress_to=0
'''


def write_if_missing(path, text):
    """An .import file the editor has already completed (it has a uid) is left alone."""
    if os.path.exists(path) and 'uid=' in open(path).read():
        return
    open(path, 'w', newline='\n').write(text)


def half(n):
    return max(4, (n // 2) // 4 * 4)


# The colours of one piece share their relief (build/cloth/cloth_bake.py recolour copies the maps of the first): the pack
# holds such a map once and every colour points at it.
FIRST = {}


def shared(gid, kind):
    """The gate whose map of this kind is the same file."""
    h = hashlib.md5(open('%s/textures/%s/%s_%s.png' % (SRC, gid, gid, kind), 'rb').read()).hexdigest()
    return FIRST.setdefault((kind, h), gid)


def fine_format(dst, im):
    """Lime next to navy breaks up into blocks in DXT1 (two colours per 4 x 4 pixels, far apart in every channel): seen as a dark
    box around the lettering of C13f and the ZL pieces. Those colour maps go into BC7, the rest stays in DXT1 (half the size)."""
    a = np.asarray(im.resize((256, 256), Image.BOX)).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    lime = ((g > 200) & (b < 60) & (r > 110) & (r < 200)).mean()
    navy = ((b > 70) & (r < 50) & (g < 60)).mean()
    want = 'compress/high_quality=' + ('true' if lime > 0.01 and navy > 0.005 else 'false')
    text = open(dst + '.import', encoding='utf8').read()
    new = re.sub(r'compress/high_quality=\w+', want, text)
    if new != text:
        open(dst + '.import', 'w', encoding='utf8', newline='\n').write(new)


def textures(gid):
    """Resize the baked maps to half size. Returns {map: file name} (Emission only when the gate has a real one)."""
    src = '%s/textures/%s/%s_' % (SRC, gid, gid)
    names = {}
    em = Image.open(src + 'Emission.png').convert('RGB')
    small = np.asarray(em.reduce(4) if em.size[0] >= 1024 else em)
    emissive = bool(small.max() > 24)
    kinds = ['BaseColor', 'Normal', 'ORM'] + (['Emission'] if emissive else [])
    for kind in kinds:
        own = shared(gid, kind) if kind in ('Normal', 'ORM') else gid
        names[kind] = '%s_%s.png' % (own, kind)
        dst = '%s/%s_%s.png' % (OUT, gid, kind)
        if own != gid:
            for f in (dst, dst + '.import'):
                if os.path.exists(f):
                    os.remove(f)
            continue
        if os.path.exists(dst + '.import') and 'compress/mode=2' not in open(dst + '.import', encoding='utf8').read():
            os.remove(dst + '.import')                 # Godot wrote its defaults here (import pass that failed): no mipmaps, no compression
        write_if_missing(dst + '.import', TEX_IMPORT % (1 if kind == 'Normal' else 2))
        if NOTEX and os.path.exists(dst):
            continue
        im = Image.open(src + kind + '.png').convert('RGB')
        size = (half(im.size[0]), half(im.size[1]))
        im = im.resize(size, Image.LANCZOS)
        if kind == 'Normal':
            a = np.asarray(im).astype(np.float32) / 127.5 - 1.0
            a /= np.maximum(np.linalg.norm(a, axis=2, keepdims=True), 1e-6)
            im = Image.fromarray(np.clip((a + 1.0) * 127.5 + 0.5, 0, 255).astype(np.uint8), 'RGB')
        im.save(dst, optimize=True)
        if kind == 'BaseColor':
            fine_format(dst, im)
    stale = '%s/%s_Emission.png' % (OUT, gid)
    if not emissive:
        for f in (stale, stale + '.import'):
            if os.path.exists(f):
                os.remove(f)
    return names


def patch_gltf(gid, names, strength, double_sided):
    emissive = 'Emission' in names
    p = '%s/%s.gltf' % (OUT, gid)
    d = json.load(open(p))
    kinds = ['BaseColor', 'Normal', 'ORM'] + (['Emission'] if emissive else [])
    d['images'] = [{'uri': names[k], 'name': names[k][:-4]} for k in kinds]
    d['samplers'] = [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}]
    d['textures'] = [{'sampler': 0, 'source': i} for i in range(len(kinds))]
    mat = {'name': 'PBR_' + gid, 'doubleSided': bool(double_sided),
           'pbrMetallicRoughness': {'baseColorTexture': {'index': 0}, 'metallicRoughnessTexture': {'index': 2},
                                    'metallicFactor': 1.0, 'roughnessFactor': 1.0},
           'normalTexture': {'index': 1}}
    d.pop('extensionsUsed', None)
    if emissive:
        mat['emissiveTexture'] = {'index': 3}
        mat['emissiveFactor'] = [1.0, 1.0, 1.0]
        if abs(strength - 1.0) > 1e-3:
            mat['extensions'] = {'KHR_materials_emissive_strength': {'emissiveStrength': strength}}
            d['extensionsUsed'] = ['KHR_materials_emissive_strength']
    d['materials'] = [mat]
    for node in d['nodes']:                      # scene root is named after the file (<ID>); keep the mesh node distinct
        if 'mesh' in node:
            node['name'] = 'Mesh'
    for m in d['meshes']:
        for prim in m['primitives']:
            prim['material'] = 0
            assert 'TEXCOORD_0' in prim['attributes'] and 'TANGENT' in prim['attributes'] and 'TEXCOORD_1' not in prim['attributes'], gid
    json.dump(d, open(p, 'w'), indent=1)


def icon(gid):
    dst = '%s/%s.png' % (ICONS, gid)
    write_if_missing(dst + '.import', ICON_IMPORT)
    if NOICONS and os.path.exists(dst):
        return
    own = '%s/work/icons_src/%s.png' % (ROOT, gid)
    if os.path.exists(own):                       # transparent render made for the palette
        im = Image.open(own).convert('RGBA')
        bb = im.getchannel('A').point(lambda v: 255 if v > 8 else 0).getbbox()
        if bb:
            im = im.crop(bb)
        side = int(max(im.size) * 1.08)
        can = Image.new('RGBA', (side, side), (0, 0, 0, 0))
        can.paste(im, ((side - im.size[0]) // 2, (side - im.size[1]) // 2))
    else:                                         # review render, letterboxed
        im = Image.open('%s/renders/g_%s_0.png' % (SRC, gid)).convert('RGBA')
        side = max(im.size)
        can = Image.new('RGBA', (side, side), (14, 16, 22, 255))
        can.paste(im, ((side - im.size[0]) // 2, (side - im.size[1]) // 2))
    can.resize((256, 256), Image.LANCZOS).save(dst, optimize=True)


# ---------------------------------------------------------------------------------------------------- catalog
CLASS = {'A_whoop': 'whoop', 'B_micro': 'micro', 'C_5inch': '5inch', 'D_makeshift': 'diy'}
MIN_OPEN = {'whoop': 0.25, 'micro': 0.35, '5inch': 0.6, 'diy': 0.5}
HURDLES = ('C09', 'C10', 'C11') + tuple('Z%sH' % k for k in 'PCWRNKYOL')
VERTICAL = {'C07': -1.0, 'C08': 1.0}              # flown downwards / upwards
VERTICAL['C22i'] = -1.0                          # box-frame dive gate
VERTICAL.update({'Z%sD' % k: -1.0 for k in 'PCWRNKYOL'})   # the race sets' own dive gates, flown down like C07
VERTICAL.update({'Z%sL' % k: 1.0 for k in 'PCWRNKYOL'})   # the race sets' own launch gates, flown up like C08


# Families whose open edges sit inside another part (truss braces in their chords): never drawn from the back.
CLOSED = ('Box-frame show gates', 'Hub-corner light gates', 'Neon and LED frame gates', 'Truss gates', 'Panel gates', 'Padded steel gates', 'Inflatable gates')
# Cube gates flown through any of their four sides.
FOUR_SIDES = ('C27h', 'C27i', 'C27j', 'C27k', 'C27g', 'C31e', 'C31f', 'C32e', 'C33c')

# Names of the race-set pieces in the list: colour + piece (+ ", steps" for the second print style).
SET_COLOUR = dict(P='Pink', C='Cyan', W='White', R='Red', N='Violet', K='Black', Y='Yellow', O='Orange', L='Lime')
SET_PIECE = dict(G='7x6 gate', S='7x6 start gate', M='7x6 stack module', T='7x6 tower gate', TM='7x6 tower module', Q='5x5 gate', QS='5x5 start gate',
                 QM='5x5 stack module', B='48x40 in gate', BS='48x40 in start gate', W='25 in gate', WS='25 in start gate', WE='25 in double gate',
                 P='pop-up square 30 in', D='7x6 dive gate', A='arch 7x5 ft', H='hurdle 10x5 ft', L='7x6 launch gate',
                 X='feather flag 2.5 m', XT='tall feather flag', XI='feather flag 2.5 m, swapped', XTI='tall feather flag, swapped',
                 F='flag 8 ft', FT='tall flag', FI='flag 8 ft, swapped', FTI='tall flag, swapped', N='mini flag 1.35 m', NI='mini flag 1.35 m, swapped')


def set_name(gid):
    if gid in ('C02', 'C02S'):                    # the pink set's gate and stack module are the kit's
        return 'Pink ' + SET_PIECE['G' if gid == 'C02' else 'M']
    m = re.match(r'Z([PCWRNKYOL])([A-Z]+)(2?)$', gid)
    if not m or m.group(2) not in SET_PIECE:
        return None
    return SET_COLOUR[m.group(1)] + ' ' + SET_PIECE[m.group(2)] + (', steps' if m.group(3) else '')


def g(v):                                         # Blender (x, y, z) -> Godot (x, z, -y)
    return [round(v[0], 4), round(v[2], 4), round(-v[1] + 0.0, 4)]


# ---------------------------------------------------------------------------------------------------- lattice
# Shared cube frames (owner 2026-12-17: RaceGOW "parts that stack and the joints are dynamic", MCK cubes "stackable on
# all sides and no doubling", and "keep future portability in mind as the game is being ported"): plain data any
# engine can use. A lattice piece lists its edges in its own frame (Godot axes: x right, y up, -z front; origin = the
# cell centre on the floor). The game merges every piece's edges (each edge drawn once, the first piece's foam),
# and gives every node the joint class whose arms, turned by one of the 24 cube turns, are exactly the edges meeting
# there (plus four floor arms under a RaceGOW post on the ground). Parts are authored along +y from one node to the
# next (members) or centred on the node (joints). See docs/PORTING.md.
JOINT_CLASSES = ['end', 'coupling', 'elbow', 'corner3', 'tee', 'cross', 'way4', 'way5', 'way6']
JOINT_ARMS = [
    [[0, 1, 0]], [[0, 1, 0], [0, -1, 0]], [[1, 0, 0], [0, -1, 0]], [[1, 0, 0], [0, 0, -1], [0, -1, 0]],
    [[0, 1, 0], [0, -1, 0], [1, 0, 0]], [[0, 1, 0], [0, -1, 0], [1, 0, 0], [-1, 0, 0]],
    [[0, 1, 0], [0, -1, 0], [1, 0, 0], [0, 0, -1]], [[1, 0, 0], [-1, 0, 0], [0, 0, -1], [0, 0, 1], [0, -1, 0]],
    [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]],
]
LATTICE_KITS = {
    'mck': dict(hx=1.1244, h=1.944, z0=0.034925, post='KMP', rail='KMR', joint='KMJ', feet=False,
                note='MCK cube cell: 2 in PVC under taped pool-noodle padding; foam W white, O orange, P pink'),
    'rg': dict(hx=0.3048, h=0.6096, z0=0.0138, post='KRP', rail='KRP', joint='KRJ', feet=True,
               note='RaceGOW 24 in cell: 1/2 in PVC, slip fittings; a post on the floor stands in a four-way foot'),
}


def _cell_segs(kit, levels, bottom, foam):
    k_ = LATTICE_KITS[kit]
    hx, h, z0 = k_['hx'], k_['h'], k_['z0']
    out = []
    for k in range(levels + 1):
        y = z0 + k * h
        if k > 0:
            for sx in (-1, 1):
                for sz in (-1, 1):
                    f = 'P' if foam == 'O' and sx > 0 and sz < 0 and k == levels else foam    # orange cube: pink right rear post
                    out.append([[sx * hx, y - h, sz * hx], [sx * hx, y, sz * hx], f])
        if k == 0 and not bottom:
            continue
        for s_ in (-1, 1):
            out.append([[-hx, y, s_ * hx], [hx, y, s_ * hx], foam])
            f2 = 'P' if foam == 'O' and s_ < 0 and k == levels else foam                    # ... and pink left top rail
            out.append([[s_ * hx, y, -hx], [s_ * hx, y, hx], f2])
    return [[[round(v, 5) for v in a], [round(v, 5) for v in b], f] for a, b, f in out]


def lattice_data():
    rg = LATTICE_KITS['rg']
    hx, z0, z1 = rg['hx'], rg['z0'], rg['z0'] + rg['h']
    pieces = {
        'C27h': dict(kit='mck', segs=_cell_segs('mck', 1, True, 'W')),
        'C27i': dict(kit='mck', segs=_cell_segs('mck', 1, False, 'W')),
        'C27j': dict(kit='mck', segs=_cell_segs('mck', 1, True, 'O')),
        'C27k': dict(kit='mck', segs=_cell_segs('mck', 1, False, 'O')),
        'C27g': dict(kit='mck', segs=_cell_segs('mck', 3, True, 'W')),
        'RGC': dict(kit='rg', segs=_cell_segs('rg', 1, True, '')),
        'RGCT': dict(kit='rg', segs=_cell_segs('rg', 1, False, '')),
        'RGG': dict(kit='rg', segs=[[[-hx, z0, -hx], [hx, z0, -hx], ''], [[-hx, z1, -hx], [hx, z1, -hx], ''],
                                    [[-hx, z0, -hx], [-hx, z1, -hx], ''], [[hx, z0, -hx], [hx, z1, -hx], '']]),
        'RGV': dict(kit='rg', segs=[[[-hx, z0, -hx], [-hx, z1, -hx], '']]),
    }
    for p in pieces.values():
        p['segs'] = [[[round(v, 5) for v in a], [round(v, 5) for v in b], f] for a, b, f in p['segs']]
    return dict(version=1, kits=LATTICE_KITS, joint_classes=JOINT_CLASSES, joint_arms=JOINT_ARMS, pieces=pieces)


def kind_of(gid, rep):
    t = rep['type'].lower()
    if gid in HURDLES:
        return 'hurdle'
    if gid == 'C12':
        return 'tunnel'
    if gid == 'C27d':
        return 'pole'
    if re.match(r'K[MR](P|R|J)\w*$', gid):            # lattice kit parts: drawn by the game, never placed
        return 'part'
    if gid == 'ZTB':                                 # the lift tower gate's ground stand: never in the race order
        return 'structure'
    if gid in ('C23b', 'C33d'):
        return 'pylon'
    if rep['family'] == 'Flags, poles and cones' or re.match(r'Z[A-Z][FX](T?I?)$', gid):      # race-set flags
        return 'cone' if 'cone' in t else 'flag'
    return 'gate'


def shape_of(r, w, h):
    if r['fill'] > 0.93:
        return 'rect'
    if r.get('ground'):
        return 'arch'
    return 'round' if r['fill'] >= 0.62 else 'arch'


def openings(gid, raw, rep, cls, kind, notes):
    cell = raw['cell']
    nom = rep.get('nominal')
    out = []
    if kind == 'hurdle':
        top = raw['top_profile']['z_med_mid']
        wall_w = float(raw['props'].get('wall_w', raw['mx'][0] - raw['mn'][0]))
        yc = 0.0
        out.append(dict(center=g([0.0, yc, top + 1.25]), normal=[0.0, 0.0, -1.0], up=[0.0, 1.0, 0.0],
                        size=[round(wall_w, 3), 2.5], shape='rect', depth=0.1, over=True))
        return out
    if kind in ('flag', 'cone', 'pole', 'pylon'):
        return out
    if gid == 'C22h':                                 # hook pillar: under the arm, beside the post (no closed opening to measure)
        arm, w, h = 1.75, 0.33, 4.40
        lo = 1.30
        out.append(dict(center=g([-w / 2, 0.0, (lo + h - w) / 2]), normal=[0.0, 0.0, -1.0], up=[0.0, 1.0, 0.0],
                        size=[round(arm - w, 3), round(h - w - lo, 3)], shape='rect', depth=0.33))
        return out
    if gid in VERTICAL:
        for r in raw['topview']:
            a = r['slope']                                    # frame plane z = a*y + b
            cosb = 1.0 / math.sqrt(1.0 + a * a)
            w = r['w'] + cell
            h = (r['d'] + cell) / cosb
            if nom and (abs(w - nom[0]) > 0.12 * nom[0] or abs(h - nom[1]) > 0.12 * nom[1]):
                continue
            yc = (r['y0'] + r['y1']) / 2
            c = [(r['x0'] + r['x1']) / 2, yc, a * yc + r['z_at0']]
            up_b = [0.0, cosb, a * cosb]                      # in the frame plane, towards the front bar... (+Y Blender)
            n_b = [0.0, -a * cosb, cosb]                      # frame normal, upwards
            s = VERTICAL[gid]
            n_b = [n_b[0] * s, n_b[1] * s, n_b[2] * s]
            out.append(dict(center=g(c), normal=g(n_b), up=g(up_b), size=[round(w, 3), round(h, 3)],
                            shape='rect' if r['fill'] > 0.9 else 'round', depth=0.1))
        return out
    cand = []
    for r in raw['front']:
        w = r['w'] + cell
        h = r['h'] + cell
        if min(w, h) < MIN_OPEN[cls]:
            continue
        cand.append((r, w, h))
    if nom:
        keep = [c for c in cand if abs(c[1] - nom[0]) <= 0.12 * nom[0] and abs(c[2] - nom[1]) <= 0.12 * nom[1]]
        if not keep:
            notes.append('%s: no region matches nominal %s; kept %s' % (gid, nom, [(round(c[1], 2), round(c[2], 2)) for c in cand]))
            keep = cand
    else:
        up = [c for c in cand if not c[0]['ground']]
        keep = cand
        if up:
            hmax = max(c[2] for c in up)
            keep = [c for c in cand if not (c[0]['ground'] and c[2] < 0.5 * hmax)]
        if len(keep) > 1:                                    # an arch has one opening: keep the big one
            big = max(c[1] * c[2] for c in keep)
            keep = [c for c in keep if c[1] * c[2] > 0.5 * big]
    for r, w, h in keep:
        c = [(r['x0'] + r['x1']) / 2, (r['y_lo'] + r['y_hi']) / 2, (r['z0'] + r['z1']) / 2]
        out.append(dict(center=g(c), normal=[0.0, 0.0, -1.0], up=[0.0, 1.0, 0.0], size=[round(w, 3), round(h, 3)],
                        shape=shape_of(r, w, h), depth=round(r['y_hi'] - r['y_lo'], 3)))
        if gid in ('C23c', 'C23g'):                          # the legs draw in where they are welded to the feet: the opening is the straight part
            out[-1].update(size=[round(nom[0], 3), round(h, 3)], shape='rect')
    for r in raw.get('side', []):                            # second gate at 90 degrees (C17)
        w = r['w'] + cell
        h = r['h'] + cell
        if nom and (abs(w - nom[0]) > 0.12 * nom[0] or abs(h - nom[1]) > 0.12 * nom[1]):
            continue
        if not nom and min(w, h) < MIN_OPEN[cls]:
            continue
        c = [(r['x_lo'] + r['x_hi']) / 2, (r['y0'] + r['y1']) / 2, (r['z0'] + r['z1']) / 2]
        out.append(dict(center=g(c), normal=[1.0, 0.0, 0.0], up=[0.0, 1.0, 0.0], size=[round(w, 3), round(h, 3)],
                        shape=shape_of(r, w, h), depth=round(r['x_hi'] - r['x_lo'], 3)))
    out.sort(key=lambda o: (round(o['center'][1], 1), o['normal'][0], o['center'][0]))
    return out


FLAG_MOUNT_IDS = {'C01', 'C01g', 'C01h', 'C01S', 'C02', 'C02S', 'C03', 'C26', 'B01', 'A01d', 'A01e', 'C04a', 'C04b', 'C05a', 'C05b',
                  'C06a', 'C06b', 'C06c', 'C15', 'C16', 'D02a', 'D02b', 'D02c', 'C25a', 'C25b'}
FLAG_MOUNT_IDS |= {'Z%s%s' % (k, p) for k in 'PCWRNKYOL' for p in ('G', 'S', 'M', 'T', 'TM')}   # race sets: gate, start gate, stack module
FLAG_MOUNT_IDS |= {'Z%s%s' % (k, p) for k in 'PCWRNKYOL' for p in ('Q', 'QS', 'QM', 'B', 'BS', 'W', 'WS', 'WE')}

# MCK pieces take a flag or the slalom pole on their top corners (owner 2026-12-17: "the pole is like a flag so it should
# also stack on corners"); cubes and the cube tower on the four open top sockets.
FLAG_MOUNT_IDS |= {'C27a', 'C27b', 'C27f', 'C27g', 'C27h', 'C27i', 'C27j', 'C27k'}
FLAG_MOUNT_IDS |= {'Z%sT' % k for k in 'PCWRNKYOL'}                      # lift tower gates: the gate's own top corners
FLAG_MOUNT_IDS |= {i + '2' for i in FLAG_MOUNT_IDS if re.match(r'Z[PCWRNKYOL][A-Z]+$', i)}      # the second print style
FLAG_MOUNT_IDS |= {'ZPG2', 'ZPM2'}


def flag_mounts(gid, raw):
    if gid not in FLAG_MOUNT_IDS:
        return []
    snaps = {n: p for n, p in raw['snaps']}
    sockets = [p for n, p in raw['snaps'] if n.startswith('Snap_Top_') and len(n) == len('Snap_Top_LF')]
    if len(sockets) == 4:
        return [g(p) for p in sockets]
    if 'Snap_Top_L' in snaps and 'Snap_Top_R' in snaps:
        return [g(snaps['Snap_Top_L']), g(snaps['Snap_Top_R'])]
    return [g(c) for c in raw['corners']]


def main():
    raws = {}
    for rep in report:
        raws[rep['id']] = json.load(open('%s/%s.json' % (RAW, rep['id'])))
    H = {gid: r['mx'][2] for gid, r in raws.items()}
    P = {rep['id']: rep.get('stack_pitch') for rep in report}
    # stacking: `top` = Y of the next module's origin; None = nothing can be put on it
    stack = {}
    stack['C01S'] = dict(group='pipe5x5', top=P['C01S'], can_sit=True, can_carry=True)
    stack['C01'] = dict(group='pipe5x5', top=None, can_sit=True, can_carry=False)
    stack['C02S'] = dict(group='pipe7x6', top=P['C02S'], can_sit=True, can_carry=True)
    for k in ('C02', 'C26'):
        stack[k] = dict(group='pipe7x6', top=None, can_sit=True, can_carry=False)
    for k in ('A01a', 'A01b', 'A03a', 'A03b', 'A02', 'A03c', 'B03', 'D02c'):
        stack[k] = dict(group=k, top=P[k], can_sit=True, can_carry=True)
    stack['D02a'] = dict(group='D02', top=P['D02a'], can_sit=True, can_carry=True)
    stack['D02b'] = dict(group='D02', top=2 * P['D02a'], can_sit=True, can_carry=True)
    stack['C25a'] = dict(group='C25', top=P['C25a'], can_sit=True, can_carry=True)
    stack['C25b'] = dict(group='C25', top=2 * P['C25a'], can_sit=True, can_carry=True)
    stack['C29a'] = dict(group='C29a', top=round(H['C29c'] - H['C29a'], 4), can_sit=True, can_carry=True)
    # Race gate sets (Z<scheme><piece>): the gate and start gate stack like C02, the stack module like C02S.
    for scheme in 'PCWRNKYOL':
        for piece in ('G', 'S', 'G2', 'S2'):
            stack['Z%s%s' % (scheme, piece)] = dict(group='pipe7x6', top=None, can_sit=True, can_carry=False)
        for m_ in ('M', 'M2'):
            stack['Z%s%s' % (scheme, m_)] = dict(group='pipe7x6', top=P.get('Z%s%s' % (scheme, m_)) or P['C02S'], can_sit=True, can_carry=True)
        for piece in ('Q', 'QS', 'Q2', 'QS2'):
            stack['Z%s%s' % (scheme, piece)] = dict(group='pipe5x5', top=None, can_sit=True, can_carry=False)
        for qm in ('Z%sQM' % scheme, 'Z%sQM2' % scheme):
            stack[qm] = dict(group='pipe5x5', top=P.get(qm) or P['C01S'], can_sit=True, can_carry=True)
        # the pop-up square stacks on itself like A01b (Drones in School double stacks)
        stack['Z%sP' % scheme] = dict(group='A01b', top=P.get('Z%sP' % scheme) or P['A01b'], can_sit=True, can_carry=True)
    # Lift tower gates: the tower gate stacks like the set's gate (anything of the 7x6 group goes on it once it turns
    # into its tower module Z?TM, which carries at its own pitch).
    for k in 'PCWRNKYOL':
        for st_ in ('', '2'):
            stack['Z%sT%s' % (k, st_)] = dict(group='pipe7x6', top=None, can_sit=True, can_carry=False)
            tm = 'Z%sTM%s' % (k, st_)
            stack[tm] = dict(group='pipe7x6', top=P.get(tm) or P.get('Z%sM' % k) or P['C02S'], can_sit=True, can_carry=True)
    # MCK practice frames (owner 2026-12-17: "stack the single gate onto the other towers with support"): the practice
    # gate, its tower and the ladder carry the practice gate's top piece C27l on their top bar; C27l carries the next.
    for g_, sit in (('C27a', True), ('C27b', False), ('C27f', False), ('C27l', True)):
        if P.get(g_):
            stack[g_] = dict(group='mck_frame', top=P[g_], can_sit=sit, can_carry=True)
    if P.get('C27d'):                                # slalom poles stack pole on pole (owner 2026-12-17)
        stack['C27d'] = dict(group='mck_pole', top=P['C27d'], can_sit=True, can_carry=True)
    # RaceGOW single lattice cells stack on the matching open-bottom cell at one 24 in pitch.
    stack['RGC'] = dict(group='racegow24', top=0.6096, can_sit=True, can_carry=True)
    stack['RGCT'] = dict(group='racegow24', top=0.6096, can_sit=True, can_carry=True)
    # MCK cubes (owner 2026-12-17: every MCK piece wrapped, "the size should be consistent so they can be stacked"):
    # the white cube C27h, its top piece C27i, the orange / pink C27j / C27k and the cube tower C27g share one padded
    # 5 ft cell, so any top piece stacks on any of them (the tower carries at its top level).
    cubes = [g for g in ('C27h', 'C27i', 'C27j', 'C27k') if g in P and P[g]]
    if cubes:
        pitch = P[cubes[0]]
        for g in ('C27h', 'C27i', 'C27j', 'C27k'):
            stack[g] = dict(group='mck_cube', top=P.get(g) or pitch, can_sit=True, can_carry=True)
        stack['C27g'] = dict(group='mck_cube', top=3 * (P.get('C27g') or pitch), can_sit=False, can_carry=True)
    checks = [('C01S', 'C01', 'C05a'), ('C02S', 'C02', 'C05b'), ('D02a', 'D02a', 'D02b'), ('C25a', 'C25a', 'C25b'), ('C29a', 'C29a', 'C29c')]
    for lower, upper, double in checks:
        err = stack[lower]['top'] + H[upper] - H[double]
        print('stack check %s + %s vs %s: %+.4f m %s' % (lower, upper, double, err, 'OK' if abs(err) < 0.01 else 'MISMATCH'))
    err = 2 * stack['C01S']['top'] + H['C01'] - H['C06a']
    print('stack check 2 x C01S + C01 vs C06a: %+.4f m %s' % (err, 'OK' if abs(err) < 0.01 else 'MISMATCH'))

    notes, gates, mism = [], [], []
    for rep in report:
        gid = rep['id']
        raw = raws[gid]
        cls = CLASS[rep['group']]
        kind = kind_of(gid, rep)
        maps = textures(gid)
        emissive = 'Emission' in maps
        dbl = raw['boundary_len'] > 1.0 and rep['family'] not in CLOSED
        patch_gltf(gid, maps, raw['emission_strength'], dbl)
        icon(gid)
        ops = openings(gid, raw, rep, cls, kind, notes)
        nom = rep.get('nominal')
        if nom and kind == 'gate':
            for o in ops:
                if abs(o['size'][0] - nom[0]) > 0.05 or abs(o['size'][1] - nom[1]) > 0.05:
                    mism.append('%s opening %s vs nominal %s' % (gid, o['size'], [round(n, 3) for n in nom]))
        full = rep['name']
        name = full.split('_', 1)[1]
        if name.startswith('Zone_'):
            name = name[5:]
        name = set_name(gid) or name.replace('_', ' ')
        st = stack.get(gid)
        if st:
            st = dict(st)
            if st['top'] is not None:
                st['top'] = round(st['top'], 4)
        mn, mx = raw['mn'], raw['mx']
        gates.append(dict(
            id=gid, name=name, full_name=full, **{'class': cls}, drone_class=rep['drone_class'], family=rep['family'], type=rep['type'],
            standard=rep.get('standard', ''), size_line=rep.get('size_line', ''), kind=kind,
            scene='res://racemod/gates/%s.gltf' % gid, icon='res://racemod/icons/%s.png' % gid, tris=raw['tris'],
            aabb=[round(mn[0], 4), round(mn[2], 4), round(-mx[1], 4), round(mx[0], 4), round(mx[2], 4), round(-mn[1], 4)],
            openings=ops, stack=st, flag_mounts=flag_mounts(gid, raw), emissive=emissive, double_sided=dbl))
    # The MCK cube's top piece has no bottom square of its own: its opening closes on the cube below it, and sits
    # where the cube's does (same pitch as the cube's height less one pipe), so it is raced like a stacked level.
    by_id = {x['id']: x for x in gates}
    if 'C27i' in by_id and 'C27h' in by_id and not by_id['C27i']['openings']:
        by_id['C27i']['openings'] = [dict(o) for o in by_id['C27h']['openings']]
        by_id['C27i']['kind'] = 'gate'
    # Lift tower gates (owner 2026-12-17): above the ground line they are the set's 7x6 gate, so they take its opening
    # (the silhouette would run on down the 5.2 m shaft). The stand has none.
    for k in 'PCWRNKYOL':
        for st_ in ('', '2'):
            for own, src in (('Z%sT' % k + st_, 'C02' if k == 'P' and not st_ else 'Z%sG' % k + st_),
                             ('Z%sTM' % k + st_, 'C02S' if k == 'P' and not st_ else 'Z%sM' % k + st_)):
                if own in by_id and src in by_id:
                    by_id[own]['openings'] = [dict(o) for o in by_id[src]['openings']]
                    by_id[own]['kind'] = 'gate'
    if 'ZTB' in by_id:
        by_id['ZTB']['openings'] = []
    if 'C27k' in by_id and 'C27j' in by_id and not by_id['C27k']['openings']:
        by_id['C27k']['openings'] = [dict(o) for o in by_id['C27j']['openings']]
        by_id['C27k']['kind'] = 'gate'
    # A 24 in RaceGOW cube has a clear square through each of its six faces.
    face = 0.6096 - 2 * 0.01067
    rgc_openings = [
        dict(center=[0.0, 0.6096 / 2 + 0.01067, 0.6096 / 2], normal=[0.0, 0.0, 1.0], up=[0.0, 1.0, 0.0], size=[round(face, 4), round(face, 4)], shape='rect', depth=0.02134),
        dict(center=[0.0, 0.6096 / 2 + 0.01067, -0.6096 / 2], normal=[0.0, 0.0, -1.0], up=[0.0, 1.0, 0.0], size=[round(face, 4), round(face, 4)], shape='rect', depth=0.02134),
        dict(center=[0.6096 / 2, 0.6096 / 2 + 0.01067, 0.0], normal=[1.0, 0.0, 0.0], up=[0.0, 1.0, 0.0], size=[round(face, 4), round(face, 4)], shape='rect', depth=0.02134),
        dict(center=[-0.6096 / 2, 0.6096 / 2 + 0.01067, 0.0], normal=[-1.0, 0.0, 0.0], up=[0.0, 1.0, 0.0], size=[round(face, 4), round(face, 4)], shape='rect', depth=0.02134),
        dict(center=[0.0, 0.6096 + 0.01067, 0.0], normal=[0.0, 1.0, 0.0], up=[0.0, 0.0, 1.0], size=[round(face, 4), round(face, 4)], shape='rect', depth=0.02134),
        dict(center=[0.0, 0.01067, 0.0], normal=[0.0, -1.0, 0.0], up=[0.0, 0.0, -1.0], size=[round(face, 4), round(face, 4)], shape='rect', depth=0.02134),
    ]
    for entry in gates:
        if entry['id'] in ('RGC', 'RGCT'):
            entry['openings'] = [dict(o) for o in rgc_openings]
            entry['stack'] = dict(stack[entry['id']])
            entry['kind'] = 'structure'
    # MCK cubes are flown through any of their four sides (owner 2026-12-17: "for cubes mark them as 4 gates so the
    # maker just sets in the order and the line does its thing"): the front square turned a quarter round the cube's
    # middle three times. The cube tower does this per level.
    import math
    for entry in gates:
        if entry['id'] not in FOUR_SIDES or not entry['openings']:
            continue
        mn, mx = entry['aabb'][:3], entry['aabb'][3:]
        cx, cz = (mn[0] + mx[0]) / 2, (mn[2] + mx[2]) / 2
        fronts = [o for o in entry['openings'] if abs(o['normal'][1]) < 0.5 and o['normal'][2] < -0.5]
        out = [dict(o) for o in fronts]                  # the fronts keep their indices (tracks already use them)
        for o in fronts:
            for q in range(1, 4):
                c, sn = round(math.cos(q * math.pi / 2)), round(math.sin(q * math.pi / 2))
                r = dict(o)
                x, y, z = o['center']
                r['center'] = [round(cx + (x - cx) * c + (z - cz) * sn, 4), y, round(cz - (x - cx) * sn + (z - cz) * c, 4)]
                nx, ny, nz = o['normal']
                r['normal'] = [round(nx * c + nz * sn, 4), ny, round(-nx * sn + nz * c, 4)]
                out.append(r)
        entry['openings'] = out
    # RaceGOW structures are added by tools/rg_catalog.py, not from the gate export: keep them.
    try:
        for x in json.load(open(OUT + '/catalog.json'))['gates']:
            if x.get('kind') == 'structure' and x['id'] not in by_id:
                gates.append(x)
    except (OSError, ValueError, KeyError):
        pass
    for entry in gates:                              # RaceGOW gate / pole pieces (rg_pieces_add.py)
        if entry['id'] == 'RGG':
            entry['openings'] = [dict(o) for o in rgc_openings if o['normal'] == [0.0, 0.0, -1.0]]
            entry['kind'] = 'gate'
        if entry['id'] == 'RGV':
            entry['openings'] = []
            entry['kind'] = 'structure'
        if entry['id'] in ('RGG', 'RGV'):
            entry['stack'] = dict(group='racegow24', top=0.6096, can_sit=True, can_carry=True)
    import more_openings                             # every way through a gate: cube faces and tops, under dive and raised gates
    print('more openings', more_openings.extend(gates))
    json.dump(dict(version=1, gates=gates, lattice=lattice_data()), open(OUT + '/catalog.json', 'w'), indent=1)
    print('gates', len(gates))
    by = {}
    for x in gates:
        if not x['openings']:
            by.setdefault(x['kind'], []).append(x['id'])
    print('0 openings by kind', by)
    print('>1 opening', [(x['id'], len(x['openings'])) for x in gates if len(x['openings']) > 1])
    print('emissive', [x['id'] for x in gates if x['emissive']])
    print('double sided', [x['id'] for x in gates if x['double_sided']])
    print('NOMINAL MISMATCH > 5 cm:', mism or 'none')
    for n in notes:
        print('NOTE', n)


main()
