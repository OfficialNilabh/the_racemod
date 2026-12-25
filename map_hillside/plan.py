"""plan.png: ground heights in colour, what stands up to 3 m above it (dark: solid, green: leaves), overhead things as dots, 10 m grid."""
import numpy as np, cv2, sys
def base(scale=1, x0=-125, x1=135, z0=-125, z1=135):
    f = np.load('field.npz'); g = np.load('ground.npz')['g']; occ = f['occ']; lo = f['lo']; H = float(f['h'])
    ny = occ.shape[1]; yi = np.clip(np.round((np.nan_to_num(g, nan=0) - lo[1]) / H).astype(int), 0, ny - 1); I, J = np.indices(g.shape)
    low = np.zeros(g.shape, np.uint8); 
    for d in range(2, 16): v = occ[I, np.clip(yi + d, 0, ny - 1), J]; low = np.where((v == 1) | (low == 1), 1, np.maximum(low, v))
    hi = np.zeros(g.shape, np.uint8)
    for d in range(16, 60): v = occ[I, np.clip(yi + d, 0, ny - 1), J]; hi = np.where((v == 1) | (hi == 1), 1, np.maximum(hi, v))
    c = cv2.applyColorMap(np.clip(np.nan_to_num(g) / 30 * 255, 0, 255).astype(np.uint8), cv2.COLORMAP_TURBO).astype(float) * .55 + 110
    gx, gz = np.gradient(np.nan_to_num(g), H); c *= np.clip(1 - (gx * .5 + gz * .5), .55, 1.3)[..., None]
    c[hi == 1] = c[hi == 1] * .72; c[hi == 2] = c[hi == 2] * .8 + np.array([0, 40, 0]); c[low == 2] = (60, 130, 50); c[low == 1] = (25, 25, 25)
    img = np.clip(c, 0, 255).astype(np.uint8).transpose(1, 0, 2)      # rows = z, columns = x
    a, b = int((x0 - lo[0]) / H), int((x1 - lo[0]) / H); e, d = int((z0 - lo[2]) / H), int((z1 - lo[2]) / H); img = img[e:d, a:b]
    img = cv2.resize(img, None, fx=scale, fy=scale, interpolation=cv2.INTER_NEAREST); s = scale / H
    for k in range(int(np.ceil(x0 / 10)) * 10, int(x1) + 1, 10): cv2.line(img, (int((k - x0) * s), 0), (int((k - x0) * s), img.shape[0]), (255, 255, 255) if k % 50 == 0 else (200, 200, 200), 1); cv2.putText(img, str(k), (int((k - x0) * s) + 2, 12), 0, .4, (0, 0, 0), 1)
    for k in range(int(np.ceil(z0 / 10)) * 10, int(z1) + 1, 10): cv2.line(img, (0, int((k - z0) * s)), (img.shape[1], int((k - z0) * s)), (255, 255, 255) if k % 50 == 0 else (200, 200, 200), 1); cv2.putText(img, str(k), (2, int((k - z0) * s) - 2), 0, .4, (0, 0, 0), 1)
    return img, lambda x, z: (int((x - x0) * s), int((z - z0) * s)), s
if __name__ == '__main__':
    img, P, s = base(1.6, -100, 100, -100, 110); cv2.imwrite('plan.png', img); print(img.shape)
