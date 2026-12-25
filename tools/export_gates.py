"""Export every baked gate to glTF (placeholder materials, patched later) and analyse its geometry.

Run (never saves the .blend):
  blender.exe -b D:/ClaudeProjects/drone-gates/zone_gates_baked.blend --python tools/export_gates.py -- [ID ...] [--noexport]

Writes  godot/racemod/gates/<ID>.gltf + .bin   (mesh in gate-root coordinates, +Y up)
        work/raw/<ID>.json                      (bounds, silhouette regions, top corners, boundary edges)
"""
import bpy, sys, os, json, math
import numpy as np
from collections import deque

ROOT = 'D:/ClaudeProjects/zone-racemod'
OUT = ROOT + '/godot/racemod/gates'
RAW = ROOT + '/work/raw'
os.makedirs(OUT, exist_ok=True)
os.makedirs(RAW, exist_ok=True)
ARGS = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
NOEXPORT = '--noexport' in ARGS
ONLY = [a for a in ARGS if not a.startswith('--')]


def gate_list():
    out = []
    for c in bpy.data.collections:
        roots = [o for o in c.objects if o.type == 'EMPTY' and o.parent is None]
        vis = [o for o in c.objects if o.type == 'MESH' and not o.hide_viewport and not o.hide_render]
        if not roots or len(vis) != 1:
            continue
        out.append((c.name.split('_')[0], c, roots[0], vis[0]))
    return out


def raster(P, T, a0, a1, cell, lo, hi):
    """Conservative silhouette of triangles T (indices into P) on the plane of axes a0 (columns), a1 (rows).
    Returns bool grid [rows, cols]; lo = (min a0, min a1)."""
    nx = int(math.ceil((hi[0] - lo[0]) / cell)) + 1
    ny = int(math.ceil((hi[1] - lo[1]) / cell)) + 1
    grid = np.zeros((ny, nx), dtype=bool)
    A = P[T[:, 0]][:, [a0, a1]]
    B = P[T[:, 1]][:, [a0, a1]]
    C = P[T[:, 2]][:, [a0, a1]]
    e = np.maximum(np.maximum(np.linalg.norm(B - A, axis=1), np.linalg.norm(C - A, axis=1)), np.linalg.norm(C - B, axis=1))
    n = np.clip(np.ceil(e / (cell * 0.45)).astype(int), 1, 2000)
    for k in np.unique(n):
        sel = np.nonzero(n == k)[0]
        ii, jj = np.meshgrid(np.arange(k + 1), np.arange(k + 1), indexing='ij')
        m = (ii + jj) <= k
        u = (ii[m] / k)[None, :, None]
        v = (jj[m] / k)[None, :, None]
        step = max(1, int(4e6 // (u.shape[1] * 1)))
        for s in range(0, len(sel), step):
            q = sel[s:s + step]
            pts = A[q][:, None, :] + (B[q] - A[q])[:, None, :] * u + (C[q] - A[q])[:, None, :] * v
            cx = np.clip(((pts[..., 0] - lo[0]) / cell).astype(int), 0, nx - 1)
            cy = np.clip(((pts[..., 1] - lo[1]) / cell).astype(int), 0, ny - 1)
            grid[cy.ravel(), cx.ravel()] = True
    return grid


def regions(blocked, ground_row=None):
    """Enclosed free regions of a blocked grid (free cells not reachable from the border).
    ground_row: rows <= it are blocked (ground)."""
    ny, nx = blocked.shape
    b = blocked.copy()
    if ground_row is not None and ground_row >= 0:
        b[:ground_row + 1, :] = True
    lab = np.zeros((ny, nx), dtype=np.int32)
    lab[b] = -1
    # outside = 1
    dq = deque()
    for x in range(nx):
        for y in (0, ny - 1):
            if lab[y, x] == 0:
                lab[y, x] = 1; dq.append((y, x))
    for y in range(ny):
        for x in (0, nx - 1):
            if lab[y, x] == 0:
                lab[y, x] = 1; dq.append((y, x))
    def flood(lbl):
        while dq:
            y, x = dq.popleft()
            for yy, xx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                if 0 <= yy < ny and 0 <= xx < nx and lab[yy, xx] == 0:
                    lab[yy, xx] = lbl; dq.append((yy, xx))
    flood(1)
    out = []
    nxt = 2
    free = np.argwhere(lab == 0)
    for y, x in free:
        if lab[y, x] != 0:
            continue
        lab[y, x] = nxt; dq.append((y, x)); flood(nxt)
        ys, xs = np.nonzero(lab == nxt)
        out.append(dict(label=nxt, x0=int(xs.min()), x1=int(xs.max()), y0=int(ys.min()), y1=int(ys.max()),
                        cells=int(len(xs)), cx=float(xs.mean()), cy=float(ys.mean())))
        nxt += 1
    return lab, out


def opened(m, k):
    """Binary opening of mask m with a diamond of radius k cells (removes slits thinner than ~2k cells)."""
    e = m.copy()
    for _ in range(k):
        n = e.copy()
        n[1:, :] &= e[:-1, :]; n[:-1, :] &= e[1:, :]; n[:, 1:] &= e[:, :-1]; n[:, :-1] &= e[:, 1:]
        n[0, :] = False; n[-1, :] = False; n[:, 0] = False; n[:, -1] = False
        e = n
    d = e.copy()
    for _ in range(k):
        n = d.copy()
        n[1:, :] |= d[:-1, :]; n[:-1, :] |= d[1:, :]; n[:, 1:] |= d[:, :-1]; n[:, :-1] |= d[:, 1:]
        d = n
    return d & m


def analyse_front(P, T, mn, mx, cell, ax=0, dax=1):
    """Silhouette seen along the depth axis `dax` (front view: ax = 0 (x), dax = 1 (y); side view: ax = 1, dax = 0).
    Region keys are named for the front view (x0, x1 = across, y_lo, y_hi = depth)."""
    pad = cell * 4
    lo = (mn[ax] - pad, min(mn[2], 0.0) - pad)
    hi = (mx[ax] + pad, mx[2] + pad)
    g = raster(P, T, ax, 2, cell, lo, hi)
    ground_row = int(math.floor((0.0 - lo[1]) / cell))  # row containing z = 0 is ground
    lab, regs = regions(g, ground_row - 1)
    res = []
    kk = max(1, int(math.ceil(0.04 / cell)))
    A = P[:, ax]; D = P[:, dax]; Z = P[:, 2]
    for r in regs:
        if (r['x1'] - r['x0'] + 1) * cell < 0.12 or (r['y1'] - r['y0'] + 1) * cell < 0.12:
            continue
        m = opened(lab == r['label'], kk)
        if not m.any():
            continue
        ys_, xs_ = np.nonzero(m)
        r = dict(label=r['label'], x0=int(xs_.min()), x1=int(xs_.max()), y0=int(ys_.min()), y1=int(ys_.max()), cells=int(len(xs_)), cx=float(xs_.mean()), cy=float(ys_.mean()))
        w = (r['x1'] - r['x0'] + 1) * cell
        h = (r['y1'] - r['y0'] + 1) * cell
        if w < 0.12 or h < 0.12:
            continue
        rowsum = m.sum(axis=1)[r['y0']:r['y1'] + 1] * cell
        nrow = len(rowsum)
        x0 = lo[0] + r['x0'] * cell; x1 = lo[0] + (r['x1'] + 1) * cell
        z0 = lo[1] + r['y0'] * cell; z1 = lo[1] + (r['y1'] + 1) * cell
        touches_ground = r['y0'] <= ground_row + 1
        # depth of the frame: the member right above the middle of the opening (header bar, ring top, arch crown)
        xm = (x0 + x1) / 2
        sel = (np.abs(A - xm) < 0.25 * (x1 - x0)) & (Z > z1 - 0.03) & (Z < z1 + 0.30)
        if not sel.any():
            sel = (A > x0 - 0.2) & (A < x1 + 0.2) & (Z > z0 + 0.4 * (z1 - z0)) & (Z < z1 + 0.2)
        ds = D[sel]
        y_lo, y_hi = (float(ds.min()), float(ds.max())) if len(ds) else (0.0, 0.0)
        res.append(dict(x0=x0, x1=x1, z0=z0, z1=z1, w=w, h=h, area=r['cells'] * cell * cell, fill=r['cells'] * cell * cell / (w * h),
                        ground=bool(touches_ground), y_lo=y_lo, y_hi=y_hi,
                        w_top=float(rowsum[int(nrow * 0.9):].mean()) if nrow > 3 else w,
                        w_mid=float(rowsum[int(nrow * 0.45):int(nrow * 0.55) + 1].mean()),
                        w_bot=float(rowsum[:max(1, int(nrow * 0.1))].mean())))
    cols = np.nonzero(g.any(axis=0))[0]
    top = {}
    if len(cols):
        tops = np.array([np.nonzero(g[:, c])[0].max() for c in cols])
        zc = lo[1] + (tops + 1) * cell
        xc = lo[0] + (cols + 0.5) * cell
        mid = np.abs(xc - (mn[ax] + mx[ax]) / 2) < (mx[ax] - mn[ax]) * 0.3
        top = dict(z_med_mid=float(np.median(zc[mid])) if mid.any() else float(zc.max()))
    return res, top


def analyse_top(P, T, mn, mx, cell):
    """View from above (for dive / launch gates): only geometry in the top 35 % of the gate height."""
    zcut = mn[2] + (mx[2] - mn[2]) * 0.65
    keep = (P[T[:, 0]][:, 2] > zcut) | (P[T[:, 1]][:, 2] > zcut) | (P[T[:, 2]][:, 2] > zcut)
    T2 = T[keep]
    pad = cell * 4
    lo = (mn[0] - pad, mn[1] - pad)
    hi = (mx[0] + pad, mx[1] + pad)
    g = raster(P, T2, 0, 1, cell, lo, hi)
    lab, regs = regions(g, None)
    res = []
    kk = max(1, int(math.ceil(0.04 / cell)))
    for r in regs:
        if (r['x1'] - r['x0'] + 1) * cell < 0.3 or (r['y1'] - r['y0'] + 1) * cell < 0.3:
            continue
        m = opened(lab == r['label'], kk)
        if not m.any():
            continue
        ys_, xs_ = np.nonzero(m)
        r = dict(label=r['label'], x0=int(xs_.min()), x1=int(xs_.max()), y0=int(ys_.min()), y1=int(ys_.max()), cells=int(len(xs_)), cx=float(xs_.mean()), cy=float(ys_.mean()))
        w = (r['x1'] - r['x0'] + 1) * cell
        d = (r['y1'] - r['y0'] + 1) * cell
        if w < 0.3 or d < 0.3:
            continue
        x0 = lo[0] + r['x0'] * cell; x1 = lo[0] + (r['x1'] + 1) * cell
        y0 = lo[1] + r['y0'] * cell; y1 = lo[1] + (r['y1'] + 1) * cell
        ring = 0.12
        sel = (P[:, 0] > x0 - ring) & (P[:, 0] < x1 + ring) & (P[:, 1] > y0 - ring) & (P[:, 1] < y1 + ring) & (P[:, 2] > zcut)
        inner = (P[:, 0] > x0 + 0.02) & (P[:, 0] < x1 - 0.02) & (P[:, 1] > y0 + 0.02) & (P[:, 1] < y1 - 0.02)
        sel &= ~inner
        Q = P[sel]
        # plane z = a*y + b through the frame
        a, b = 0.0, float(Q[:, 2].mean()) if len(Q) else 0.0
        if len(Q) > 10 and Q[:, 1].std() > 0.05:
            a, b = np.polyfit(Q[:, 1], Q[:, 2], 1)
        res.append(dict(x0=x0, x1=x1, y0=y0, y1=y1, w=w, d=d, area=r['cells'] * cell * cell, fill=r['cells'] * cell * cell / (w * d),
                        slope=float(a), z_at0=float(b)))
    return res


def top_corners(P, mn, mx):
    out = []
    for edge, sgn in ((mn[0], 1), (mx[0], -1)):
        col = np.abs(P[:, 0] - edge) < 0.12
        Q = P[col]
        if not len(Q):
            continue
        zt = Q[:, 2].max()
        zmid = (mn[2] + mx[2]) / 2
        Mq = P[(np.abs(P[:, 0] - edge) < 0.03) & (np.abs(P[:, 2] - zmid) < (mx[2] - mn[2]) * 0.15)]
        r = 0.02
        yc = 0.0
        if len(Mq):
            r = min(0.5 * float(Mq[:, 1].max() - Mq[:, 1].min()), 0.04)
            yc = float((Mq[:, 1].max() + Mq[:, 1].min()) / 2)
        out.append([float(edge + sgn * r), yc, float(zt)])
    return out


def main():
    gates = gate_list()
    print('GATES', len(gates))
    scene = bpy.context.scene
    done = 0
    for gid, coll, root, obj in gates:
        if ONLY and gid not in ONLY:
            continue
        M = root.matrix_world.inverted() @ obj.matrix_world
        me = obj.data.copy()
        me.transform(M)
        me.update()
        me.calc_loop_triangles()
        nv = len(me.vertices)
        P = np.empty(nv * 3, dtype=np.float64)
        me.vertices.foreach_get('co', P)
        P = P.reshape(-1, 3)
        nt = len(me.loop_triangles)
        T = np.empty(nt * 3, dtype=np.int32)
        me.loop_triangles.foreach_get('vertices', T)
        T = T.reshape(-1, 3)
        mn = P.min(axis=0); mx = P.max(axis=0)
        size = mx - mn
        cell = 0.01 if max(size[0], size[2]) < 3.2 else 0.015
        if max(size[0], size[2]) < 1.2:
            cell = 0.005
        front, top = analyse_front(P, T, mn, mx, cell)
        topv = analyse_top(P, T, mn, mx, cell)
        side = []
        if gid in ('C17',):
            sv, _ = analyse_front(P, T, mn, mx, cell, 1, 0)
            for r in sv:
                side.append(dict(y0=r['x0'], y1=r['x1'], z0=r['z0'], z1=r['z1'], w=r['w'], h=r['h'], fill=r['fill'], ground=r['ground'],
                                 x_lo=r['y_lo'], x_hi=r['y_hi']))
        # boundary edges (open sheets)
        nl = len(me.loops)
        le = np.empty(nl, dtype=np.int32)
        me.loops.foreach_get('edge_index', le)
        cnt = np.bincount(le, minlength=len(me.edges))
        be = np.nonzero(cnt == 1)[0]
        ev = np.empty(len(me.edges) * 2, dtype=np.int32)
        me.edges.foreach_get('vertices', ev)
        ev = ev.reshape(-1, 2)
        blen = float(np.linalg.norm(P[ev[be, 0]] - P[ev[be, 1]], axis=1).sum()) if len(be) else 0.0
        props = {}
        for k, v in root.items():
            props[k] = v if isinstance(v, (int, float, str)) else str(v)
        snaps = []
        for e in coll.objects:
            if e.type == 'EMPTY' and e.parent is not None:
                p = root.matrix_world.inverted() @ e.matrix_world.translation
                snaps.append([e.name.split('.', 1)[-1], [float(p[0]), float(p[1]), float(p[2])]])
        mat = obj.data.materials[0]
        bsdf = [n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'][0]
        raw = dict(id=gid, coll=coll.name, root=root.name, mn=[float(v) for v in mn], mx=[float(v) for v in mx], tris=int(nt), verts=int(nv),
                   cell=cell, front=front, top_profile=top, topview=topv, side=side, corners=top_corners(P, mn, mx),
                   boundary_edges=int(len(be)), boundary_len=blen, props=props, snaps=snaps,
                   emission_strength=float(bsdf.inputs['Emission Strength'].default_value), material=mat.name)
        json.dump(raw, open('%s/%s.json' % (RAW, gid), 'w'), indent=1)
        if not NOEXPORT:
            tmp = bpy.data.objects.new(gid, me)
            me.name = gid
            scene.collection.objects.link(tmp)
            for o in bpy.context.view_layer.objects:
                if o.select_get():
                    o.select_set(False)
            tmp.select_set(True)
            bpy.context.view_layer.objects.active = tmp
            bpy.ops.export_scene.gltf(filepath='%s/%s.gltf' % (OUT, gid), export_format='GLTF_SEPARATE', use_selection=True,
                                      export_materials='PLACEHOLDER', export_tangents=True, export_yup=True, export_apply=False,
                                      export_animations=False, export_vertex_color='NONE', export_extras=False,
                                      export_cameras=False, export_lights=False, export_texcoords=True, export_normals=True)
            scene.collection.objects.unlink(tmp)
            bpy.data.objects.remove(tmp)
        bpy.data.meshes.remove(me)
        done += 1
        print('OK', gid, nt, 'front', [(round(r['w'], 2), round(r['h'], 2), r['ground']) for r in front], 'top', [(round(r['w'], 2), round(r['d'], 2)) for r in topv], flush=True)
    print('DONE', done)


main()
