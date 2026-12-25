"""Godot imports a glTF again only when the .gltf itself changed, not when its .bin did (new UVs, moved points): the game then keeps the old
mesh with the new sheets. This drops the imported scene of every model whose .bin or .gltf is younger, so the next editor import makes it anew.

  python tools/stale_scenes.py [--check]      (--check: only says which; exit code 1 when there are any. build_pck.py asks too)
"""
import glob, os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')


def stale():
    out = []
    for g in glob.glob(ROOT + '/godot/racemod/**/*.gltf', recursive=True):
        m = re.search(r'path="res://([^"]+\.scn)"', open(g + '.import', encoding='utf8').read()) if os.path.exists(g + '.import') else None
        scn = ROOT + '/godot/' + m.group(1) if m else ''
        src = max(os.path.getmtime(f) for f in (g, g[:-5] + '.bin') if os.path.exists(f))
        if not scn or not os.path.exists(scn) or os.path.getmtime(scn) < src:
            out.append((g.replace('\\', '/'), scn))
    return out


if __name__ == '__main__':
    s = stale()
    print(len(s), 'models to import again', [os.path.basename(a) for a, _ in s[:8]])
    if '--check' in sys.argv:
        sys.exit(1 if s else 0)
    for _, scn in s:
        for f in (scn, scn[:-4] + '.md5'):
            if f and os.path.exists(f):
                os.remove(f)
