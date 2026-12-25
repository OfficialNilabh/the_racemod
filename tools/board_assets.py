"""Bring the leaderboards' textures into the project: from drone-gates/board (gk_board.py) and two scans, with their .import files.

  <venv python> tools/board_assets.py        then: editor import -> relink_scenes.py -> build_pck.py (as for the gates)
"""
import os, re, shutil
from PIL import Image
SRC, OUT = 'D:/ClaudeProjects/drone-gates/board', 'D:/ClaudeProjects/zone-racemod/godot/racemod/board'
LIB = 'D:/ClaudeProjects/cc0-library/ambientcg/gate_materials'
cat = open(os.path.dirname(os.path.abspath(__file__)) + '/build_catalog.py', encoding='utf8').read()
TEX_IMPORT = re.search(r"TEX_IMPORT = '''(.*?)'''", cat, re.S).group(1)
FLAT = TEX_IMPORT.replace('compress/mode=2', 'compress/mode=0').replace('mipmaps/generate=true', 'mipmaps/generate=false')


def rule(path, text):
    if not (os.path.exists(path + '.import') and 'uid=' in open(path + '.import').read()):
        open(path + '.import', 'w', newline='\n').write(text)


for g in ('LB1', 'LB2'):
    for k in ('BaseColor', 'Normal', 'ORM', 'PrintNormal', 'PrintShade'):
        dst = f'{OUT}/{g}_{k}.png'
        shutil.copyfile(f'{SRC}/{g}/{g}_{k}.png', dst)
        rule(dst, TEX_IMPORT % (1 if 'Normal' in k else 2))
    rule(f'{OUT}/{g}_Header.png', FLAT % 2)
for name, f in (('Weave', 'Fabric010'), ('Plastic', 'Plastic013B')):
    dst = f'{OUT}/{name}_Normal.png'
    Image.open(f'{LIB}/{f}/{f}_2K-JPG_NormalGL.jpg').convert('RGB').resize((512, 512), Image.LANCZOS).save(dst)
    rule(dst, TEX_IMPORT % 1)
print(sorted(os.listdir(OUT)))
