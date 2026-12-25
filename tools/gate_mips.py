"""Smaller sizes of the gates' texture sheets made piece by piece, so a neighbour on the sheet never blends into a banner seen from afar
(the thin line in the headers, owner 2026-12-25).  Run after every editor import, before build_pck.py.

  map_kowloon/.venv/Scripts/python.exe tools/gate_mips.py [id ...]

The importer averages blocks of 2, 4, 8 ... pixels whatever they show: beside an edge that mixes in the next piece of the sheet. Here every
pixel of a smaller size belongs to ONE piece and averages that piece's own pixels only. Pieces with an edge that shows (gate_seams.py) come
first where two want the same pixel. The card stores blocks of 4 x 4 pixels with four colours on one line, so a block with red, black and grey
turns the red of an edge brown: colour blocks on an edge that shows are packed here again, the edge first (seam_blocks). The full size stays byte for byte as imported. Result: work/mips/*.ctex + index.json; build_pck.py takes
them instead of the imported ones as long as those are the ones they were made from.
"""
import collections, glob, hashlib, json, os, re, struct, subprocess, sys
import numpy as np
from multiprocessing import Pool
from PIL import Image
from scipy import ndimage
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gate_seams as gs
import gate_gutter as gg

ROOT = 'D:/ClaudeProjects/zone-racemod/'
OUT, TMP = ROOT + 'work/mips/', ROOT + 'work/mips_raw/'
GODOT = 'E:/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe'
HEAD = 52


def ctex(png):
    m = re.search(r'^path[^=]*="res://([^"]+)"', open(gs.R + png + '.import', encoding='utf8').read(), re.M)
    return ROOT + 'godot/' + m.group(1)


def pieces(names, W, H):
    """label of every pixel's piece (0 = none) from all gates that use the sheet, and which labels come first"""
    cov = np.zeros((H, W), bool); first = []; line = []
    for n in names:
        for m in gs.load(n)[1]:
            U = m['U'] % 1.0 if m['U'].min() < -2e-3 or m['U'].max() > 1.002 else np.clip(m['U'], 0, 1)
            for a, b in gg.raster(U, m['I'], W, H):
                for q in (a, b):
                    q = q[(q[:, 0] >= 0) & (q[:, 1] >= 0) & (q[:, 0] < W) & (q[:, 1] < H)]; cov[q[:, 1], q[:, 0]] = 1
            for s in gs.seams(m['P'], m['N'], m['U'], m['I']): first += [s[2], s[3], s[4], s[5]]; line += [(s[2], s[3], s[6]), (s[4], s[5], s[7])]
    lab, k = ndimage.label(cov); f = np.zeros(k + 1, bool)
    if first:
        q = np.clip((np.array(first) * [W, H]).astype(int), 0, [W - 1, H - 1])
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1): f[lab[np.clip(q[:, 1] + dy, 0, H - 1), np.clip(q[:, 0] + dx, 0, W - 1)]] = 1
        f[0] = 0
    return lab, f, np.array(line).reshape(-1, 3, 2)


def near_edge(line, w, h):
    """Weight of every pixel of one size: those the card reads right at an edge that shows count most, the next row inwards a bit less."""
    M = np.zeros((h, w), np.float32)
    for a, b, c in line:
        k = int(np.ceil(np.abs((b - a) * [w, h]).max() * 2)) + 2; p = (a + (b - a) * ((np.arange(k) + .5) / k)[:, None]) * [w, h]; n = (c - (a + b) / 2) * [w, h]; n = n / max(np.linalg.norm(n), 1e-6)
        for step, g in ((2., 4.), (1., 12.), (.25, 40.)):
            q = p + n * step - .5; i = np.floor(q).astype(int)
            for dy in (0, 1):
                for dx in (0, 1): y, x = (i[:, 1] + dy) % h, (i[:, 0] + dx) % w; M[y, x] = np.maximum(M[y, x], g)
    return M


def seam_blocks(raw, bc, w, h, line):
    """The colour blocks on edges that show, packed again: the best pair of colours of the block with the edge's own pixels counting most."""
    o = p = 0; bc = bytearray(bc); done = 0; c565 = lambda c: (np.round(c[..., 0] * 31 / 255).astype(int) << 11) | (np.round(c[..., 1] * 63 / 255).astype(int) << 5) | np.round(c[..., 2] * 31 / 255).astype(int); back = lambda v: np.stack([(v >> 11) * 255 / 31, ((v >> 5) & 63) * 255 / 63, (v & 31) * 255 / 31], -1)
    I, J = np.triu_indices(16)
    while w >= 8 and h >= 8 and w % 4 == 0 and h % 4 == 0:
        a = np.frombuffer(raw, np.uint8, w * h * 3, o).reshape(h, w, 3).astype(np.float32); G = near_edge(line, w, h); g = G.reshape(h // 4, 4, w // 4, 4).transpose(0, 2, 1, 3).reshape(-1, 16); px = a.reshape(h // 4, 4, w // 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(-1, 16, 3); t = np.where(g.max(1) > 0)[0]
        for part in np.array_split(t, max(1, len(t) // 400)):
            if not len(part): continue
            P, Q = px[part], np.maximum(g[part], .25); c = c565(P); e0, e1 = c[:, I], c[:, J]; hi, lo = np.maximum(e0, e1), np.minimum(e0, e1); A, B = back(hi), back(lo); pal = np.stack([A, B, (2 * A + B) / 3, (A + 2 * B) / 3], 2)         # block, pair, 4, rgb
            d = ((pal[:, :, None] - P[:, None, :, None]) ** 2).sum(-1); err = (d.min(-1) * Q[:, None]).sum(-1); k = err.argmin(1); r = np.arange(len(part)); idx = d[r, k].argmin(-1); hi, lo = hi[r, k], lo[r, k]; idx[hi == lo] = 0; bits = (idx.astype(np.uint64) << (2 * np.arange(16, dtype=np.uint64))).sum(1)
            for z, x, y, v in zip(part, hi, lo, bits): struct.pack_into('<HHI', bc, p + int(z) * 8, int(x), int(y), int(v)); done += 1
        o += w * h * 3; p += w * h // 2; w //= 2; h //= 2
    return bytes(bc), done


def again(d):
    raw, bc = open(d['raw'], 'rb').read(), open(d['out'], 'rb').read(); b, n = seam_blocks(raw, bc, d['w'], d['h'], np.array(d['line'])); assert len(b) == len(bc); open(d['out'], 'wb').write(b); return n


def job(a):
    names, pngs = a
    im = {p: np.asarray(Image.open(gs.R + p).convert('RGB')) for p in pngs}
    H, W = next(iter(im.values())).shape[:2]
    if any(v.shape[:2] != (H, W) for v in im.values()): return [(p, 'other size') for p in pngs]
    lab, first, line = pieces(names, W, H); out = []
    if not lab.any(): return [(p, 'no pieces') for p in pngs]
    j = ndimage.distance_transform_edt(lab == 0, return_distances=False, return_indices=True); near = lab[j[0], j[1]]; real = lab > 0
    if first.any(): dw, jw = ndimage.distance_transform_edt(~first[lab], return_indices=True); nw = lab[jw[0], jw[1]]
    chain = {p: [] for p in pngs}; L = 1
    while (W >> L) or (H >> L):
        w, h, s = max(1, W >> L), max(1, H >> L), 1 << L
        if min(w, h) < 8 or W % s or H % s:                                   # a handful of pixels: plain
            for p in pngs: chain[p].append(np.asarray(Image.fromarray(im[p]).resize((w, h), Image.BOX)))
            L += 1; continue
        blk = (np.arange(H)[:, None] // s * w + np.arange(W)[None] // s).ravel(); K = lab.max() + 1
        key = [blk[real.ravel()].astype(np.int64) * K + lab.ravel()[real.ravel()], blk.astype(np.int64) * K + near.ravel()]; val = [np.where(first[lab.ravel()[real.ravel()]], 4.0, 1.0), np.full(W * H, .02)]
        if first.any():                                                      # one pixel of this size round a piece that comes first
            r = ((dw > 0) & (dw <= s)).ravel(); key.append(blk[r].astype(np.int64) * K + nw.ravel()[r]); val.append(np.full(r.sum(), 1.2))
        key, val = np.concatenate(key), np.concatenate(val); u, inv = np.unique(key, return_inverse=True); score = np.bincount(inv.ravel(), val); b = u // K; o = np.lexsort((score, b)); last = np.r_[b[o][1:] != b[o][:-1], True]; win = np.zeros(w * h, np.int64); win[b[o][last]] = (u % K)[o][last]
        want = win[blk]; sel = (lab.ravel() == want); n = np.bincount(blk[sel], minlength=w * h); bare = n == 0
        if bare.any(): sel |= bare[blk] & (near.ravel() == want)
        n = np.bincount(blk[sel], minlength=w * h); bare = n == 0; iy, ix = np.divmod(np.where(bare)[0], w)
        for p, v in im.items():
            q = np.stack([np.bincount(blk[sel], v[..., c].ravel()[sel], minlength=w * h) for c in range(3)], 1) / np.maximum(n, 1)[:, None]; q = q.reshape(h, w, 3)
            if len(iy):                                                      # room claimed for a piece that lies just outside: its nearest own pixel
                cy, cx = np.minimum(iy * s + s // 2, H - 1), np.minimum(ix * s + s // 2, W - 1); q[iy, ix] = v[jw[0][cy, cx], jw[1][cy, cx]] if first.any() else v[j[0][cy, cx], j[1][cy, cx]]
            if 'Normal' in p:
                t = q / 127.5 - 1; q = (t / np.maximum(np.linalg.norm(t, axis=2, keepdims=True), 1e-6) + 1) * 127.5
            chain[p].append(np.clip(np.round(q), 0, 255).astype(np.uint8))
        L += 1
    for p in pngs:
        f = ctex(p); raw = b''.join(c.tobytes() for c in chain[p]); open(TMP + p[:-4] + '.rgb', 'wb').write(raw)
        out.append((p, dict(raw=TMP + p[:-4] + '.rgb', w=chain[p][0].shape[1], h=chain[p][0].shape[0], ctex=f, out=TMP + p[:-4] + '.bc', normal='Normal' in p, line=line.tolist())))
    return out


GD = '''extends SceneTree
func _init() -> void:
	var jobs: Array = JSON.parse_string(FileAccess.get_file_as_string("%s"))
	var n: int = 0
	for j: Dictionary in jobs:
		var img: Image = Image.create_from_data(int(j.w), int(j.h), true, Image.FORMAT_RGB8, FileAccess.get_file_as_bytes(j.raw))
		var e: int = img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_NORMAL) if j.normal else img.compress_from_channels(Image.COMPRESS_BPTC if int(j.fmt) == 22 else Image.COMPRESS_S3TC, Image.USED_CHANNELS_RGB)
		if e == OK and img.get_format() == int(j.fmt):
			var f: FileAccess = FileAccess.open(j.out, FileAccess.WRITE)
			f.store_buffer(img.get_data())
			f.close()
			n += 1
		else:
			print("FAILED ", j.out, " ", e, " format ", img.get_format(), " wanted ", j.fmt)
	print("compressed ", n)
	quit()
''' % (ROOT + 'work/mips_jobs.json')


def main():
    os.makedirs(OUT, exist_ok=True); os.makedirs(TMP, exist_ok=True); ids = sys.argv[1:]
    users = collections.OrderedDict()
    for grp in gg.groups():
        for n, im in grp:
            for u in im: users.setdefault(u, set()).add(n)
    # one layout = the same places on the sheet and the same size of picture, however many gates and colours use it
    shape = {n: hashlib.md5(b''.join(np.round(m['U'], 5).astype('<f4').tobytes() + m['I'].tobytes() for m in gs.load(n)[1])).hexdigest() for n in {q for v in users.values() for q in v}}
    G = collections.OrderedDict()
    for p, n in users.items():
        if ids and not any(i in n for i in ids): continue
        one = {}
        for q in sorted(n): one.setdefault(shape[q], q)
        G.setdefault((tuple(sorted(one)), Image.open(gs.R + p).size), [tuple(one[k] for k in sorted(one)), []])[1].append(p)
    print(len(users), 'sheets in', len(G), 'layouts', flush=True); J = []; bad = []
    with Pool(5) as pool:
        for r in pool.imap_unordered(job, [(k, v) for k, v in G.values()]):
            for p, d in r:
                if isinstance(d, str): bad.append((p, d)); continue
                w, h = struct.unpack_from('<II', open(d['ctex'], 'rb').read(16), 8); d['fmt'] = struct.unpack_from('<IHHII', open(d['ctex'], 'rb').read(HEAD), 36)[4]; J.append(d)
    json.dump(J, open(ROOT + 'work/mips_jobs.json', 'w')); open(ROOT + 'work/verify_proj/mips.gd', 'w', newline='\n').write(GD)
    r = subprocess.run([GODOT, '--headless', '--path', ROOT + 'work/verify_proj', '--script', 'mips.gd'], capture_output=True, text=True); print([l for l in r.stdout.splitlines() if 'compressed' in l or 'FAILED' in l or 'ERROR' in l][:10])
    with Pool(5) as pool: print('blocks on edges packed again:', sum(pool.imap_unordered(again, [d for d in J if d['fmt'] == 17 and d['line'] and os.path.exists(d['out'])], 4)), flush=True)
    index = json.load(open(OUT + 'index.json')) if ids and os.path.exists(OUT + 'index.json') else {}; n = 0
    for d in J:
        a = open(d['ctex'], 'rb').read(); b = open(d['out'], 'rb').read() if os.path.exists(d['out']) else b''; keep = len(a) - len(b); full = d['w'] * 2 * d['h'] * 2 // (2 if d['fmt'] == 17 else 1)
        if not b or keep != HEAD + full: bad.append((os.path.basename(d['ctex']), 'size: %d kept, %d wanted' % (keep, HEAD + full))); continue
        name = os.path.basename(d['ctex']); open(OUT + name, 'wb').write(a[:keep] + b); index[name] = hashlib.md5(a).hexdigest(); n += 1
    json.dump(index, open(OUT + 'index.json', 'w')); print('sheets with sizes of their own:', n, 'not done:', len(bad), bad[:6])


if __name__ == '__main__':
    main()
