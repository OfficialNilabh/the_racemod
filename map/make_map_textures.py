"""make_map_textures - tiling PBR sets for the_racemod custom map, 1024 x 1024 PNG (no ICC blocks, sizes multiple of 4).
Nothing is painted from scratch: every set is a real CC0 scan, resized and laid out (same recipes as
drone-gates/build/make_tiles.py for the turf and the acrylic court colours).
   python make_map_textures.py   ->  map/textures/RM_<Name>_BaseColor.png, _Normal.png, _ORM.png
ORM = occlusion (R), roughness (G), metallic (B). Normals are OpenGL (+Y up)."""
import os
import numpy as np
from PIL import Image

OUT = 'D:/ClaudeProjects/zone-racemod/map/textures'
ACG = 'D:/ClaudeProjects/cc0-library/ambientcg'
PH = 'D:/ClaudeProjects/cc0-library/polyhaven/court/clean_asphalt'
E = 'E:/3D Assets/Textures'
N = 1024
os.makedirs(OUT, exist_ok=True)


def load(p, mode='RGB', size=N):
    return np.asarray(Image.open(p).convert(mode).resize((size, size), Image.LANCZOS)).astype(np.float32) / 255.0


def save(name, a):
    a = np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)
    Image.fromarray(a, 'RGBA' if a.shape[-1] == 4 else 'RGB').save(f"{OUT}/RM_{name}.png", optimize=True)
    print('wrote', name, a.shape)


def orm(ao, rough, metal):
    return np.stack([ao, rough, metal], -1)


def renorm(n, k=1.0):
    v = n * 2 - 1
    v[..., 0] *= k
    v[..., 1] *= k
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return v * 0.5 + 0.5


def lin(c):
    c = np.asarray(c, np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.clip(c, 0, None) ** (1 / 2.4) - 0.055)


def sstep(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def plain(name, base, color, normal, rough, ao=None, metal=None, dx=False, rough_gain=1.0):
    """Straight copy of a scan set."""
    save(name + '_BaseColor', load(base + color))
    n = load(base + normal)
    if dx:
        n[..., 1] = 1.0 - n[..., 1]                              # DirectX normal -> OpenGL
    save(name + '_Normal', n)
    r = np.clip(load(base + rough, 'L') * rough_gain, 0, 1)
    a = load(base + ao, 'L') if ao else np.ones_like(r)
    m = load(base + metal, 'L') if metal else np.zeros_like(r)
    save(name + '_ORM', orm(a, r, m))


# ---- astro turf, 4 x 4 m, striped (make_tiles recipe: ambientCG Grass005 graded to synthetic-turf green, 2 m bands)
g = f"{ACG}/court_materials/Grass005/Grass005_2K-JPG"
col = np.tile(load(g + '_Color.jpg', size=N // 2), (2, 2, 1))
nor = np.tile(load(g + '_NormalGL.jpg', size=N // 2), (2, 2, 1))
rgh = np.tile(load(g + '_Roughness.jpg', 'L', N // 2), (2, 2))
ao = np.tile(load(g + '_AmbientOcclusion.jpg', 'L', N // 2), (2, 2))
c = lin(col)
mean = c.reshape(-1, 3).mean(0)
c = mean + (c - mean) * 0.80
c = c * np.array([0.50, 0.96, 1.15], np.float32)
x = (np.arange(N) + 0.5) / N
edge = 0.03 / 4.0
band = sstep((x - 0.0) / edge + 0.5) * (1 - sstep((x - 0.5) / edge + 0.5)) + sstep((x - 1.0) / edge + 0.5)
gain = 0.90 + (1.08 - 0.90) * band
c = c * gain[None, :, None]
save('Turf_BaseColor', srgb(c))
save('Turf_Normal', nor)
save('Turf_ORM', orm(ao, np.clip(rgh * 0.86, 0, 1), np.zeros_like(rgh)))

# ---- acrylic hard court, 2 x 2 m (make_tiles recipe: Poly Haven clean_asphalt grit under a paint colour)
d = load(f"{PH}/clean_asphalt_diff_2k.jpg")
lum = d.mean(-1)
var = (lum - lum.mean()) / max(lum.std(), 1e-6)
tone = 1.0 + 0.035 * np.clip(var, -2.5, 2.5)
n_c = renorm(load(f"{PH}/clean_asphalt_nor_gl_2k.jpg"), 0.5)
r_c = load(f"{PH}/clean_asphalt_rough_2k.jpg", 'L')
r_c = 0.62 + 0.16 * (r_c - r_c.min()) / max(r_c.max() - r_c.min(), 1e-6)
for name, rgb in (('CourtBlue', (52, 96, 150)), ('CourtGreen', (70, 128, 84)), ('CourtRed', (158, 82, 62))):
    base = lin(np.array(rgb, np.float32) / 255.0)
    save(name + '_BaseColor', srgb(base[None, None, :] * tone[..., None]))
save('CourtAcrylic_Normal', n_c)
save('CourtAcrylic_ORM', orm(np.ones_like(r_c), r_c, np.zeros_like(r_c)))

# ---- straight scans
plain('Lawn', f"{ACG}/court_materials/Grass008/Grass008_2K-JPG", '_Color.jpg', '_NormalGL.jpg', '_Roughness.jpg', '_AmbientOcclusion.jpg')
plain('Concrete', f"{E}/Concrete020_2K-JPG/Concrete020_2K", '_Color.jpg', '_Normal.jpg', '_Roughness.jpg', dx=True)
plain('Blockwork', f"{E}/Bricks024_2K-JPG/Bricks024_2K", '_Color.jpg', '_NormalGL.jpg', '_Roughness.jpg', '_AmbientOcclusion.jpg')
plain('Paving', f"{E}/PavingStones052_2K-JPG/PavingStones052_2K", '_Color.jpg', '_Normal.jpg', '_Roughness.jpg', '_AmbientOcclusion.jpg', dx=True)
plain('Hedge', f"{E}/Moss002_2K-JPG/Moss002_2K", '_Color.jpg', '_Normal.jpg', '_Roughness.jpg', '_AmbientOcclusion.jpg', dx=True)
plain('Steel', f"{E}/Metal009_2K-JPG/Metal009_2K", '_Color.jpg', '_NormalGL.jpg', '_Roughness.jpg', metal='_Metalness.jpg')

# ---- wire-mesh fence fabric, 1 x 1 m, alpha in the base colour (ambientCG Fence003)
ff = f"{ACG}/court_materials/Fence003/Fence003_2K-JPG"
fc = load(ff + '_Color.jpg')
fa = load(ff + '_Opacity.jpg', 'L')
save('WireMesh_BaseColor', np.concatenate([fc, fa[..., None]], -1))
save('WireMesh_Normal', load(ff + '_NormalGL.jpg'))
fr = load(ff + '_Roughness.jpg', 'L')
save('WireMesh_ORM', orm(np.ones_like(fr), fr, load(ff + '_Metalness.jpg', 'L')))
