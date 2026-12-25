"""Picker combo icons (owner 2026-12-18: "make it an actual stack image. no cheats").

    python tools/build_combo_icons.py

Crops the real renders in work/icons_src/combo/<KEY>.png (tools/render_icons.py --combos, pieces placed by the editor's
own code: test/icons/combo_dump.gd) into godot/racemod/icons/combo/<KEY>.png and writes index.json there with each
combo's real height in metres, which the picker uses to keep every icon of a set at one scale.
"""
import json, os, sys
from PIL import Image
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

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'work', 'icons_src', 'combo')
DST = os.path.join(ROOT, 'godot', 'racemod', 'icons', 'combo')
os.makedirs(DST, exist_ok=True)
combos = json.load(open(os.path.join(ROOT, 'work', 'combo_icons.json')))
aabb = {g['id']: g['aabb'] for g in json.load(open(os.path.join(ROOT, 'godot', 'racemod', 'gates', 'catalog.json')))['gates']}
index = {}
for key, pieces in combos.items():
    src = os.path.join(SRC, key + '.png')
    if not os.path.exists(src):
        print('missing render', key)
        continue
    im = Image.open(src).convert('RGBA')
    bb = im.getchannel('A').point(lambda v: 255 if v > 8 else 0).getbbox()
    if bb:
        im = im.crop(bb)
    side = int(max(im.size) * 1.08)
    can = Image.new('RGBA', (side, side), (0, 0, 0, 0))
    can.paste(im, ((side - im.size[0]) // 2, (side - im.size[1]) // 2))
    dst = os.path.join(DST, key + '.png')
    can.resize((256, 256), Image.LANCZOS).save(dst, optimize=True)
    if not os.path.exists(dst + '.import'):
        open(dst + '.import', 'w', newline='\n').write(ICON_IMPORT)
    lo = min(p['pos'][1] + aabb[p['id']][1] for p in pieces)
    hi = max(p['pos'][1] + aabb[p['id']][4] for p in pieces)
    index[key] = round(hi - lo, 4)
json.dump(index, open(os.path.join(DST, 'index.json'), 'w'), indent=1)
print('combo icons', len(index))
