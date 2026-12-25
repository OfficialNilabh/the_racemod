"""Build dist/mods/thezone_racemod.pck from godot/racemod.

  python tools/build_pck.py [--list]

Ships, under the same res:// paths:
  - every file under godot/racemod that has no .import file next to it (.gd, .json, .gdshader, .txt, .cfg, ...), as it is
  - for imported assets: the .import file plus the .godot/imported artefacts it names (not the source png / gltf / bin)
Never ships project.binary, .godot/uid_cache.bin or .godot/global_script_class_cache.cfg: the pack is mounted on top of
the running game and must not replace the game's own tables.
"""
import os, re, sys, struct, json, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pck

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
PROJ = ROOT + '/godot'
OUT = ROOT + '/dist/mods/thezone_racemod.pck'
RELINKED = ROOT + '/work/relinked'            # scenes re-saved without resource UIDs (tools/relink_scenes.py)
MIPS = ROOT + '/work/mips'                    # the gates' sheets with smaller sizes made piece by piece (tools/gate_mips.py)
SKIP_EXT = ('.uid', '.tmp', '.TMP', '.bak', '.blend', '.blend1', '.md')
FORBIDDEN = ('project.binary', '.godot/uid_cache.bin', '.godot/global_script_class_cache.cfg')
IMG_FORMATS = {0: 'L8', 4: 'RGB8', 5: 'RGBA8', 17: 'DXT1', 18: 'DXT3', 19: 'DXT5', 20: 'RGTC_R', 21: 'RGTC_RG', 22: 'BPTC_RGBA'}


def ctex_info(data):
    """(width, height, mipmaps, format name, storage) of a CompressedTexture2D file."""
    if data[:4] != b'GST2':
        return None
    w, h = struct.unpack_from('<II', data, 8)
    data_format, iw, ih, mips, fmt = struct.unpack_from('<IHHII', data, 36)
    return w, h, mips, IMG_FORMATS.get(fmt, str(fmt)), ('image', 'png', 'webp', 'basis')[data_format] if data_format < 4 else str(data_format)


def collect(use_relinked=True):
    """Texture .import files are shipped without their uid line and the gate scenes are shipped as re-saved by
    tools/relink_scenes.py, so nothing in the pack refers to a resource UID: the game's uid cache does not know
    this pack, and every UID reference would cost a warning and a fallback to the path."""
    files = {}
    stats = {}
    index = {}
    if use_relinked and os.path.exists(RELINKED + '/index.json'):
        index = json.load(open(RELINKED + '/index.json'))
    stats['scenes relinked'] = 0
    mips = json.load(open(MIPS + '/index.json')) if use_relinked and os.path.exists(MIPS + '/index.json') else {}
    stats['sheets with sizes of their own'] = stats['sheets with plain sizes'] = 0
    stats['scenes with uid references'] = 0
    base = PROJ + '/racemod'
    for dp, dn, fn in os.walk(base):
        names = set(fn)
        for f in sorted(fn):
            full = (dp + '/' + f).replace('\\', '/')
            rel = full[len(PROJ) + 1:]
            if f.endswith(SKIP_EXT):
                continue
            if f.endswith('.import'):
                text = open(full, encoding='utf8').read()
                dests = set(re.findall(r'^path(?:\.\w+)?="res://([^"]+)"', text, re.M))
                m = re.search(r'^dest_files=\[(.*?)\]', text, re.M)
                if m:
                    dests |= set(re.findall(r'"res://([^"]+)"', m.group(1)))
                if not dests:
                    raise SystemExit('not imported yet (run the editor import first): ' + rel)
                if 'importer="texture"' in text:
                    text = re.sub(r'^uid="[^"]*"\r?\n', '', text, flags=re.M)
                files[rel] = text.encode('utf8')
                for d in sorted(dests):
                    data = open(PROJ + '/' + d, 'rb').read()
                    if d.endswith('.scn'):
                        name = d.rsplit('/', 1)[-1]
                        if index.get(name) == hashlib.md5(data).hexdigest() and os.path.exists(RELINKED + '/' + name):
                            data = open(RELINKED + '/' + name, 'rb').read()
                            stats['scenes relinked'] += 1
                        else:
                            stats['scenes with uid references'] += 1
                    files[d] = data
                    if d.endswith('.ctex'):
                        info = ctex_info(data)
                        name = d.rsplit('/', 1)[-1]
                        if '/gates/' in rel and info[2] > 0:                    # tools/gate_mips.py
                            if mips.get(name) == hashlib.md5(data).hexdigest() and os.path.exists(MIPS + '/' + name):
                                data = open(MIPS + '/' + name, 'rb').read()
                                files[d] = data
                                stats['sheets with sizes of their own'] += 1
                            else:
                                stats['sheets with plain sizes'] += 1
                        key = ('icon ' if '/icons/' in rel else 'tex ') + '%s %s mips=%s' % (info[3], info[4], 'yes' if info[2] > 0 else 'no')
                        stats[key] = stats.get(key, 0) + 1
                continue
            if f + '.import' in names:
                continue                                   # source of an imported asset
            if f.endswith('.bin') and f[:-4] + '.gltf.import' in names:
                continue                                   # glTF buffer, already inside the imported scene
            files[rel] = open(full, 'rb').read()
    return files, stats


def main():
    import stale_scenes
    old = stale_scenes.stale()
    if old:
        raise SystemExit('%d models are older than their .bin (%s ...): tools/stale_scenes.py, then the editor import' % (len(old), os.path.basename(old[0][0])))
    files, stats = collect()
    if stats.get('tex RGB8 webp mips=no', 0) > 1:
        print('NOTE: %d gate textures without mipmaps (run tools/build_catalog.py, then import again)' % (stats['tex RGB8 webp mips=no'] - 1))
    if stats['scenes with uid references']:
        print('NOTE: %d scenes still carry resource UIDs (run tools/relink_scenes.py, then build again)' % stats['scenes with uid references'])
    for bad in FORBIDDEN:
        assert bad not in files, bad
    for name in files:
        assert name.startswith('racemod/') or name.startswith('.godot/imported/'), name
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    pck.write(OUT, files)
    back = pck.Pck(OUT)
    assert set(back.entries) == set(files)
    for name, data in files.items():
        assert back.get(name) == data, name
    back.f.close()
    if '--list' in sys.argv:
        for name in sorted(files):
            print(len(files[name]), name)
    kinds = {}
    for name in files:
        ext = name.rsplit('.', 1)[-1]
        kinds[ext] = kinds.get(ext, 0) + 1
    print('entries by type:', dict(sorted(kinds.items())))
    print('stored textures:', dict(sorted(stats.items())))
    print('PCK %s: %d entries, %.1f MB' % (OUT, len(files), os.path.getsize(OUT) / 1048576.0))


if __name__ == '__main__':
    main()
