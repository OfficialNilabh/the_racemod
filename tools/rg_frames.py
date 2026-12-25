"""Extracts the frames of a RaceGOW animated diagram as numpy arrays (cached as .npz) and prints basic facts."""
import sys, os, numpy as np
from PIL import Image

def load(slug, root='research/tracks', cache='work/racegow'):
    out = '%s/%s_frames.npz' % (cache, slug)
    if os.path.exists(out):
        return np.load(out)['frames']
    im = Image.open('%s/%s/diagram.gif' % (root, slug))
    frames = []
    for i in range(getattr(im, 'n_frames', 1)):
        im.seek(i)
        frames.append(np.asarray(im.convert('RGB')))
    frames = np.stack(frames)
    np.savez_compressed(out, frames=frames)
    return frames

if __name__ == '__main__':
    for slug in sys.argv[1:]:
        f = load(slug)
        r, g, b = [f[..., k].astype(int) for k in range(3)]
        green = (g > 90) & (g > r * 1.6) & (g > b * 1.6)
        red = (r > 150) & (r > g * 1.8) & (r > b * 1.8)
        white = (r > 150) & (g > 150) & (b > 150) & (abs(r - g) < 25) & (abs(g - b) < 25)
        print(slug, f.shape, 'green px per frame (first 12):', green.reshape(len(f), -1).sum(1)[:12].tolist(), 'red f0', int(red[0].sum()), 'white f0', int(white[0].sum()))
