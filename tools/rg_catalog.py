"""Puts RaceGOW structure models into the mod's gate set.

  python tools/rg_catalog.py <ID> "<name>" <aabb json> <tris>     (after tools/rg_build_asset.py)

- copies work/racegow/asset/<ID>.gltf/.bin into godot/racemod/gates and attaches the shared PVC material
  (textures RG_PVC_*.png, made once from the ambientCG scan Plastic013B: real scan, no generated texture),
- writes texture .import files with the same settings as the gate textures (VRAM compressed, mipmaps),
- copies the icon and adds / replaces the catalogue entry (kind "structure": a prop with no openings of its own;
  the planes to fly through are stored in the track file).
Run the Godot editor import, tools/relink_scenes.py and tools/build_pck.py afterwards.
NOTE: tools/build_catalog.py rewrites catalog.json from the gate export, so run this again after it.
"""
import sys, os, json, shutil, re
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace(os.sep, '/')
GATES = ROOT + '/godot/racemod/gates'
ICONS = ROOT + '/godot/racemod/icons'
SCAN = 'D:/ClaudeProjects/cc0-library/ambientcg/gate_materials/Plastic013B/Plastic013B_2K-JPG'
SIZE = 512
gid, name, aabb, tris = sys.argv[1], sys.argv[2], json.loads(sys.argv[3]), int(sys.argv[4])

# --- shared PVC textures
if not os.path.exists(GATES + '/RG_PVC_BaseColor.png'):
    Image.open(SCAN + '_Color.jpg').convert('RGB').resize((SIZE, SIZE), Image.LANCZOS).save(GATES + '/RG_PVC_BaseColor.png')
    Image.open(SCAN + '_NormalGL.jpg').convert('RGB').resize((SIZE, SIZE), Image.LANCZOS).save(GATES + '/RG_PVC_Normal.png')
    rough = Image.open(SCAN + '_Roughness.jpg').convert('L').resize((SIZE, SIZE), Image.LANCZOS)
    white = Image.new('L', (SIZE, SIZE), 255)
    black = Image.new('L', (SIZE, SIZE), 0)
    Image.merge('RGB', (white, rough, black)).save(GATES + '/RG_PVC_ORM.png')      # occlusion, roughness, metallic
for kind in ('BaseColor', 'Normal', 'ORM'):
    dst = '%s/RG_PVC_%s.png.import' % (GATES, kind)
    if not os.path.exists(dst):
        text = open('%s/C01_%s.png.import' % (GATES, kind), encoding='utf8').read()
        text = text.replace('C01_%s.png' % kind, 'RG_PVC_%s.png' % kind)
        # the editor fills in its own uid and output paths on import
        text = re.sub(r'^uid=.*\n', '', text, flags=re.M)
        text = re.sub(r'^path(\.\w+)?=.*\n', '', text, flags=re.M)
        text = re.sub(r'^dest_files=.*\n', '', text, flags=re.M)
        open(dst, 'w', encoding='utf8', newline='\n').write(text)

# --- model + material
src = ROOT + '/work/racegow/asset'
shutil.copyfile('%s/%s.bin' % (src, gid), '%s/%s.bin' % (GATES, gid))
g = json.load(open('%s/%s.gltf' % (src, gid), encoding='utf8'))
g['images'] = [{'uri': 'RG_PVC_BaseColor.png'}, {'uri': 'RG_PVC_Normal.png'}, {'uri': 'RG_PVC_ORM.png'}]
g['samplers'] = [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}]
g['textures'] = [{'sampler': 0, 'source': 0}, {'sampler': 0, 'source': 1}, {'sampler': 0, 'source': 2}]
g['materials'] = [{
    'name': 'RG_PVC', 'doubleSided': False,
    'pbrMetallicRoughness': {'baseColorTexture': {'index': 0}, 'metallicRoughnessTexture': {'index': 2}, 'metallicFactor': 1.0, 'roughnessFactor': 1.0},
    'normalTexture': {'index': 1}, 'occlusionTexture': {'index': 2},
}]
for mesh in g['meshes']:
    for prim in mesh['primitives']:
        prim['material'] = 0
json.dump(g, open('%s/%s.gltf' % (GATES, gid), 'w', encoding='utf8'))
shutil.copyfile('%s/%s_icon.png' % (src, gid), '%s/%s.png' % (ICONS, gid))
icon_import = '%s/%s.png.import' % (ICONS, gid)
if not os.path.exists(icon_import):
    text = open(ICONS + '/C01.png.import', encoding='utf8').read().replace('C01.png', gid + '.png')
    text = re.sub(r'^uid=.*\n', '', text, flags=re.M)
    text = re.sub(r'^path(\.\w+)?=.*\n', '', text, flags=re.M)
    text = re.sub(r'^dest_files=.*\n', '', text, flags=re.M)
    open(icon_import, 'w', encoding='utf8', newline='\n').write(text)

# --- catalogue
path = GATES + '/catalog.json'
cat = json.load(open(path, encoding='utf8'))
cat['gates'] = [e for e in cat['gates'] if e['id'] != gid]
w, d, h = aabb[3] - aabb[0], aabb[5] - aabb[2], aabb[4] - aabb[1]
cat['gates'].append({
    'id': gid, 'name': name, 'full_name': gid + '_' + name.replace(' ', '_'), 'class': 'whoop', 'drone_class': 'Tiny Whoop (65-75 mm)',
    'family': 'RaceGOW structures', 'type': 'PVC lattice', 'standard': 'RaceGOW: 24 in cells, 20 pipe sections',
    'size_line': '%.2f x %.2f m, %.2f m tall' % (w, d, h), 'kind': 'structure',
    'scene': 'res://racemod/gates/%s.gltf' % gid, 'icon': 'res://racemod/icons/%s.png' % gid, 'tris': tris, 'aabb': aabb,
    'openings': [], 'stack': None, 'flag_mounts': [], 'emissive': False, 'double_sided': False,
})
json.dump(cat, open(path, 'w', encoding='utf8'), indent=1)
print('catalogue: %d entries, added %s (%s)' % (len(cat['gates']), gid, name))
