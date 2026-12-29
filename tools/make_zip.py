"""The race mod as one zip that installs by unpacking it inside the Steam library folder (the folder that holds "steamapps").
With --update: only what changed since the release, for players who have the mod already -> dist/The_Zone_Race_Mod_Update.zip.
With --vanilla: the RaceGOW 6 tracks for the game WITHOUT the mod (map, vanilla/zone_races.gd, vanilla/races/) -> dist/The_Zone_RaceGOW_6_Races.zip.

  map_kowloon/.venv/Scripts/python.exe tools/make_zip.py [--update | --vanilla] [out.zip]

Takes dist/ (pack, loader, map) and adds override.cfg (the one line that starts the mod) and a short text.
The map goes into the folder the game itself would download it to (the_racemod-<number>, MAP_ID in online.gd): the online map then
counts as downloaded, and the game's own Racing page finds the online races. The game compares the size, so this must be the uploaded file.
Then reads the zip back and compares every file with dist/. Plain zip, every file under 4 GB: Windows unpacks it by itself.
"""
import hashlib, os, re, sys, time, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
GAME = 'steamapps/common/The Zone FPV/'
VANILLA, UPDATE = '--vanilla' in sys.argv, '--update' in sys.argv
ARGS = [a for a in sys.argv[1:] if not a.startswith('--')]
OUT = ARGS[0] if ARGS else ROOT + '/dist/' + ('The_Zone_RaceGOW_6_Races.zip' if VANILLA else 'The_Zone_Race_Mod_Update.zip' if UPDATE else 'The_Zone_Race_Mod.zip')
MAP = re.search(r'MAP_ID: String = "(the_racemod-\d+)"', open(ROOT + '/godot/racemod/online.gd', encoding='utf8').read()).group(1)
OVERRIDE = 'config_version=5\r\n\r\n[autoload]\r\n\r\n' + ('ZRaces="*res://mods/zone_races.gd"' if VANILLA else 'ZRaceMod="*res://mods/zracemod_boot.gd"') + '\r\n'
TEXT = open(ROOT + ('/vanilla/read_me.txt' if VANILLA else '/tools/zip_readme.txt'), encoding='utf8').read().replace('\r\n', '\n').replace('\n', '\r\n')


def digest(f):
    h = hashlib.sha256()
    for part in iter(lambda: f.read(1 << 20), b''):
        h.update(part)
    return h.hexdigest()


def main():
    files = {}
    for dp, dn, fn in os.walk(ROOT + '/dist/custom_maps/the_racemod'):
        for f in fn:
            to = MAP + '.glb' if f == 'the_racemod.glb' else os.path.relpath(dp + '/' + f, ROOT + '/dist/custom_maps/the_racemod').replace('\\', '/')
            if not UPDATE:
                files[GAME + 'custom_maps/' + MAP + '/' + to] = dp + '/' + f
    if VANILLA:
        files.pop(GAME + 'custom_maps/' + MAP + '/racemod_zones.json')               # only the mod reads it
        files[GAME + 'mods/zone_races.gd'] = ROOT + '/vanilla/zone_races.gd'
        for f in os.listdir(ROOT + '/vanilla/races'):
            files[GAME + 'mods/races/' + f] = ROOT + '/vanilla/races/' + f
    else:
        # The big pack stays the one of the first release (tools/build_update.py), the small one beside it holds the changes.
        for f in ('thezone_racemod.pck', 'thezone_racemod_update.pck', 'zracemod_boot.gd'):
            if not (UPDATE and f == 'thezone_racemod.pck') and not (f == 'thezone_racemod_update.pck' and not UPDATE and not os.path.exists(ROOT + '/dist/mods/' + f)):
                files[GAME + 'mods/' + f] = ROOT + '/dist/mods/' + f
    texts = {GAME + 'override.cfg': OVERRIDE, GAME + 'mods/' + ('RACEGOW 6 RACES' if VANILLA else 'RACE MOD') + ' - READ ME.txt': '\ufeff' + TEXT}
    if UPDATE:
        del texts[GAME + 'override.cfg']                                             # the player's own stays as it is
    if os.path.exists(OUT):
        os.remove(OUT)
    with zipfile.ZipFile(OUT, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for name, text in texts.items():
            i = zipfile.ZipInfo(name, time.localtime()[:6])
            i.compress_type = zipfile.ZIP_DEFLATED
            i.external_attr = 0o644 << 16
            z.writestr(i, text.encode('utf8'))
        for name in sorted(files):
            z.write(files[name], name)
    bad = 0
    with zipfile.ZipFile(OUT) as z:
        assert sorted(z.namelist()) == sorted(list(files) + list(texts))
        for i in z.infolist():
            with z.open(i) as f:
                h = digest(f)
            if i.filename in files:
                with open(files[i.filename], 'rb') as g:
                    same = digest(g) == h
                bad += not same
            print('%13d %13d %s %s' % (i.file_size, i.compress_size, 'ok ' if i.filename in texts or same else 'BAD', i.filename))
    print('%s  %.1f MB  %s' % (OUT, os.path.getsize(OUT) / 1e6, 'all files read back the same' if not bad else '%d FILES DIFFER' % bad))
    sys.exit(bool(bad))


main()
