"""Room between the pieces on the gates' texture sheets, so a neighbour on the sheet does not bleed over an edge when the gate is seen
from farther away (light lines across the banners, owner 2026-12-25).  Run after export_gates.py, before the editor import.

  map_kowloon/.venv/Scripts/python.exe tools/gate_gutter.py [--write] [id ...]       (without --write: only says what it would do)

Every piece of the sheet is moved by whole pixels (multiples of 4, the blocks of the card's compression) to a place with room round it,
and its edge colour is carried on into that room. Nothing is scaled or baked again. Gates that share a sheet are moved alike.
"""
import collections, json, os, sys
import numpy as np
from multiprocessing import Pool
from PIL import Image
from scipy import ndimage
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.signal import fftconvolve
import gate_seams as gs

R = gs.R
CELL = 4
STEPS = [(16, 4), (16, 2), (12, 4), (12, 2), (8, 4), (8, 2)]     # Room round wide pieces and small ones, pixels of a 1024 sheet
WIDE_PX = 20
FORCE = '--all' in sys.argv


def groups(ids=None):
    G = collections.OrderedDict()
    for x in json.load(open(R + 'catalog.json', encoding='utf8'))['gates']:
        g = json.load(open(R + x['id'] + '.gltf', encoding='utf8')); im = [i['uri'] for i in g['images']]; G.setdefault(next((u for u in im if 'Normal' in u), im[0]), []).append((x['id'], im))
    return [v for v in G.values() if not ids or any(n in ids for n, _ in v)]


def raster(U, I, W, H):
    """Per triangle: pixels whose middle it covers, and pixels its edges run through."""
    uv = U * [W, H]
    for t in I:
        p = uv[t]; lo = np.floor(p.min(0)).astype(int); hi = np.ceil(p.max(0)).astype(int) + 1; x, y = np.meshgrid(np.arange(lo[0], hi[0]) + .5, np.arange(lo[1], hi[1]) + .5)
        d = (p[1, 0] - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (p[1, 1] - p[0, 1]); inner = np.zeros((0, 2), int)
        if abs(d) > 1e-9:
            b = ((x - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (y - p[0, 1])) / d; c = ((p[1, 0] - p[0, 0]) * (y - p[0, 1]) - (x - p[0, 0]) * (p[1, 1] - p[0, 1])) / d
            ok = (b >= -1e-6) & (c >= -1e-6) & (b + c <= 1 + 1e-6); inner = np.stack([x[ok], y[ok]], 1).astype(int)
        e = []
        for k in range(3):
            a, z = p[k], p[(k + 1) % 3]; n = int(np.abs(z - a).max() * 2) + 2; e.append(a + (z - a) * np.linspace(0, 1, n)[:, None])
        e = np.floor(np.concatenate(e) - 1e-9).astype(int); yield inner, np.unique(np.clip(e, 0, [W - 1, H - 1]), axis=0)


def plan(U, I, W, H, wide_v):
    """Pieces of the sheet: list of (own pixels, touched pixels, vertices, wide?)."""
    _, w = np.unique(np.round(U * 1e5).astype(np.int64), axis=0, return_inverse=True); w = w.ravel(); n = w.max() + 1; T = w[I]
    _, lab = connected_components(coo_matrix((np.ones(2 * len(T), np.int8), (np.r_[T[:, 0], T[:, 1]], np.r_[T[:, 1], T[:, 2]])), (n, n)), directed=False); tl = lab[T[:, 0]]; ids = np.unique(tl); num = {k: i for i, k in enumerate(ids)}
    own = [[] for _ in ids]; touch = [[] for _ in ids]
    for t, (a, b) in enumerate(raster(U, I, W, H)): own[num[tl[t]]].append(a); touch[num[tl[t]]].append(b)
    M = []
    for a, b in zip(own, touch):
        m = np.zeros((H, W), bool); q = np.zeros((H, W), bool); a = np.concatenate(a); a = a[(a[:, 0] >= 0) & (a[:, 1] >= 0) & (a[:, 0] < W) & (a[:, 1] < H)]; m[a[:, 1], a[:, 0]] = 1; b = np.concatenate(b); q[b[:, 1], b[:, 0]] = 1
        M.append((np.packbits(m), np.packbits(q | m), int(m.sum())))
    # Pieces lying on the same pixels (both sides of a banner printed alike) stay together.
    up = lambda x: np.unpackbits(x).reshape(H, W).astype(bool); par = list(range(len(M)))
    def root(i):
        while par[i] != i: i = par[i]
        return i
    top = np.full((H, W), -1)
    for i in sorted(range(len(M)), key=lambda i: -M[i][2]):
        m = up(M[i][0]); hit = top[m]; hit = hit[hit >= 0]
        for j, c in zip(*np.unique(hit, return_counts=True)):
            if c > max(2, .04 * min(M[i][2], M[j][2])): par[root(i)] = root(int(j))
        top[m & (top < 0)] = i
    out = []
    for r in sorted({root(i) for i in range(len(M))}):
        k = [i for i in range(len(M)) if root(i) == r]; m = np.zeros((H, W), bool); q = m.copy()
        for i in k: m |= up(M[i][0]); q |= up(M[i][1])
        vs = np.where(np.isin(lab[w], ids[k]))[0]
        if m.sum() < .3 * q.sum(): m = q.copy()
        ys, xs = np.where(q); broad = min(ys.max() - ys.min(), xs.max() - xs.min()) + 1; y0, x0 = ys.min() // CELL * CELL, xs.min() // CELL * CELL; b = np.s_[y0:-(-(ys.max() + 1) // CELL) * CELL, x0:-(-(xs.max() + 1) // CELL) * CELL]
        out.append((m[b], q[b], (y0, x0), vs, bool(wide_v[vs].any()) or broad >= WIDE_PX * W / 1024))
    return out


def cells(mask, c):
    H, W = mask.shape; return mask.reshape(H // c, c, W // c, c).any((1, 3))


def pack(pieces, W, H, big, small, order=0, CELL=4):
    """Where every piece goes: pixels to add to its place now; None when they do not fit."""
    h, w = H // CELL, W // CELL; occ = np.zeros((h, w), bool); at = [None] * len(pieces); L = []
    for i, (m, q, (y0, x0), vs, wide) in enumerate(pieces):
        g = max(1, round((big if wide else small) * W / 1024)); k = -(-(g + 1) // CELL); c = cells(ndimage.distance_transform_edt(~np.pad(q, k * CELL)) <= g + .5, CELL); a, b = q.shape[0] // CELL, q.shape[1] // CELL
        # A piece as long as the sheet keeps what room there is at its ends.
        ky, kx = min(k, (h - a) // 2), min(k, (w - b) // 2); c = c[k - ky:k + a + ky, k - kx:k + b + kx]
        ys = np.where(c.any(1))[0]; xs = np.where(c.any(0))[0]; c = c[ys[0]:ys[-1] + 1, xs[0]:xs[-1] + 1]; L.append((i, c, ys[0] - ky, xs[0] - kx))
    key = [lambda q: -q[1].sum(), lambda q: -max(q[1].shape), lambda q: -q[1].shape[0], lambda q: -q[1].shape[1]][order % 4]
    for i, c, oy, ox in sorted(L, key=lambda q: (key(q), q[0])):
        free = (fftconvolve(occ.astype(np.float32), c[::-1, ::-1].astype(np.float32), mode='valid') if c.size > 6 else ndimage.maximum_filter(occ, c.shape, origin=[-(n // 2) if n > 1 else 0 for n in c.shape])[:h - c.shape[0] + 1, :w - c.shape[1] + 1]) < .5; ys, xs = np.where(free)
        if not len(ys): return None
        y0, x0 = pieces[i][2]      # Orders 4 to 7: as near to its old place as it fits (rings that lie in each other)
        k = np.argmin(np.hypot(ys - (y0 // CELL + oy), xs - (x0 // CELL + ox)) if order > 3 else [ys + xs * 1.001, xs + ys * .001, ys + xs * .001][order % 3]); y, x = ys[k], xs[k]; occ[y:y + c.shape[0], x:x + c.shape[1]] |= c; at[i] = ((x - ox) * CELL - x0, (y - oy) * CELL - y0)
    return at, occ.mean()


def job(a):
    grp, write = a; n0 = grp[0][0]
    try: return _job(grp, write)
    except Exception as e:
        import traceback; return n0, 'ERROR ' + traceback.format_exc()[-400:]


def _job(grp, write):
    n0 = grp[0][0]; L = [gs.load(n) for n, _ in grp]; m = L[0][1][0]; U = m['U']; I = m['I']
    if any(len(l[1]) != 1 or l[1][0]['U'].shape != U.shape or np.abs(l[1][0]['U'] - U).max() > 1e-5 for l in L): return n0, 'left alone: its gates use the sheet in different ways'
    if U.min() < -2e-3 or U.max() > 1 + 2e-3: return n0, 'left alone: repeated texture (%.2f to %.2f)' % (U.min(), U.max())
    img = {}
    for n, im in grp:
        for u in im: img[u] = np.asarray(Image.open(R + u))
    sz = {v.shape[:2] for v in img.values()}
    if len(sz) != 1: return n0, 'left alone: pictures of different sizes %s' % sz
    H, W = sz.pop(); U = np.clip(U, 0, 1); wide = np.zeros(len(U), bool); pos = {}
    for s in gs.seams(m['P'], m['N'], m['U'], m['I']):
        for uv in s[2:6]: wide |= np.abs(U - uv).max(1) < 1e-6
    # Only sheets with an edge across something flat that shows (gate_seams.py); on pipes nobody sees it.
    if not FORCE and max(sum(l for l, d, *_ in gs.one(n)[1] if max(d) > 10) for n, _ in grp) < .05: return n0, 'left alone: no edge shows'
    P = plan(U, I, W, H, wide)
    # A sheet too full for enough room gets longer (by half, then double), the picture on it stays the same size.
    H0 = H; r = None
    for H in (H0, H0 * 3 // 2, H0 * 2):
        for big, small in STEPS:
            if big < 8: break
            r = next((q for q in (pack(P, W, H, big, small, o, c) for c in ((4, 2) if big < 12 else (4,)) for o in ((0, 1, 4, 5, 2, 3) if c == 4 else (0, 4))) if q), None)
            if r: break
        if r: break
    else: return n0, 'NO ROOM, %d pieces, %.0f%% of the sheet used' % (len(P), 100 * sum(p[1].sum() for p in P) / W / H0)
    at, full = r; V = U * [1, H0 / H]; new = {u: np.zeros((H,) + v.shape[1:], v.dtype) for u, v in img.items()}; best = np.full((H, W), np.inf)
    pad = 40; seen = np.zeros((H, W), np.uint8)
    for own, touch, (y0, x0), _, _ in P: seen[y0:y0 + own.shape[0], x0:x0 + own.shape[1]] += touch
    for (own, touch, (y0, x0), vs, _), (dx, dy) in zip(P, at):
        V[vs] = U[vs] * [1, H0 / H] + [dx / W, dy / H]
        own = own | (touch & (seen[y0:y0 + own.shape[0], x0:x0 + own.shape[1]] == 1))
        # Carried on from the piece's own nearest pixel, up to half way to the next piece.
        d, (jy, jx) = ndimage.distance_transform_edt(~np.pad(own, pad), return_indices=True); Y, X = np.meshgrid(np.arange(d.shape[0]) + y0 + dy - pad, np.arange(d.shape[1]) + x0 + dx - pad, indexing='ij')
        ok = (Y >= 0) & (X >= 0) & (Y < H) & (X < W) & (d <= pad); yy, xx, dd, sy, sx = Y[ok], X[ok], d[ok], jy[ok] - pad + y0, jx[ok] - pad + x0; t = dd < best[yy, xx]; yy, xx = yy[t], xx[t]; best[yy, xx] = dd[t]
        for u, v in img.items(): new[u][yy, xx] = v[sy[t], sx[t]]
    far = ~np.isfinite(best)
    if far.any():
        j = ndimage.distance_transform_edt(far, return_distances=False, return_indices=True)
        for u in new: new[u] = new[u][j[0], j[1]]
    # Same picture on the gate: colours at points inside the triangles, old sheet against new.
    rng = np.random.default_rng(1); k = np.linalg.norm(np.cross(m['P'][I[:, 1]] - m['P'][I[:, 0]], m['P'][I[:, 2]] - m['P'][I[:, 0]]), axis=1); t = rng.choice(len(I), 20000, p=k / k.sum()); b = rng.dirichlet([1, 1, 1], 20000); q0 = (U[I[t]] * b[:, :, None]).sum(1); q1 = (V[I[t]] * b[:, :, None]).sum(1); u = grp[0][1][0]
    e = np.abs(gs.at(img[u][..., :3].astype(np.float32), q0) - gs.at(new[u][..., :3].astype(np.float32), q1)).max(1)
    if write:
        for u, v in new.items(): Image.fromarray(v).save(R + u, optimize=False, compress_level=6)
        for (n, _), (g, _) in zip(grp, L):
            f = R + g['buffers'][0]['uri']; raw = bytearray(open(f, 'rb').read()); p = g['meshes'][0]['primitives'][0]; A = g['accessors'][p['attributes']['TEXCOORD_0']]; B = g['bufferViews'][A['bufferView']]; o = B.get('byteOffset', 0) + A.get('byteOffset', 0); assert B.get('byteStride', 8) == 8 and A['componentType'] == 5126
            raw[o:o + 8 * len(V)] = V.astype('<f4').tobytes(); open(f, 'wb').write(raw)
            if 'min' in A: A['min'] = [float(x) for x in V.astype('<f4').min(0)]; A['max'] = [float(x) for x in V.astype('<f4').max(0)]; json.dump(g, open(R + n + '.gltf', 'w', encoding='utf8'), indent='\t', ensure_ascii=False)
    return n0, 'ok %d gates, %d pieces, room %d and %d px, sheet %d x %d %.0f%% full; picture differs over 12 levels at %.2f%% of the points' % (len(grp), len(P), big, small, W, H, 100 * full, 100 * (e > 12).mean())


if __name__ == '__main__':
    write = '--write' in sys.argv; ids = [a for a in sys.argv[1:] if not a.startswith('--')]; J = [(g, write) for g in groups(ids)]
    with Pool(4) as p:
        for n, t in p.imap(job, J): print('%-10s %s' % (n, t), flush=True)
