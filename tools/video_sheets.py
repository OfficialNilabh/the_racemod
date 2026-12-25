"""Contact sheets of a lap video for reading the race order: one frame every STEP seconds, timestamped, COLS x ROWS per sheet.
    python tools/video_sheets.py <video.mp4> <out_dir> [step=0.5] [start=0] [end=inf] [cols=4] [rows=3] [tile_w=480]"""
import cv2, sys, os, math
vid, out = sys.argv[1], sys.argv[2]
step = float(sys.argv[3]) if len(sys.argv) > 3 else 0.5
t0 = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
t1 = float(sys.argv[5]) if len(sys.argv) > 5 else math.inf
cols = int(sys.argv[6]) if len(sys.argv) > 6 else 4
rows = int(sys.argv[7]) if len(sys.argv) > 7 else 3
tw = int(sys.argv[8]) if len(sys.argv) > 8 else 480
os.makedirs(out, exist_ok=True)
c = cv2.VideoCapture(vid)
dur = c.get(cv2.CAP_PROP_FRAME_COUNT) / c.get(cv2.CAP_PROP_FPS)
t1 = min(t1, dur)
import numpy as np
tiles, t, n = [], t0, 0
def flush():
    global tiles, n
    if not tiles:
        return
    th = tiles[0].shape[0]
    while len(tiles) < cols * rows:
        tiles.append(np.zeros_like(tiles[0]))
    sheet = np.vstack([np.hstack(tiles[r * cols:(r + 1) * cols]) for r in range(rows)])
    cv2.imwrite(os.path.join(out, 'sheet_%02d.jpg' % n), sheet, [cv2.IMWRITE_JPEG_QUALITY, 85])
    n += 1
    tiles = []
while t <= t1:
    c.set(cv2.CAP_PROP_POS_MSEC, t * 1000)
    ok, f = c.read()
    if not ok:
        break
    h = int(f.shape[0] * tw / f.shape[1])
    f = cv2.resize(f, (tw, h))
    cv2.rectangle(f, (0, 0), (92, 26), (0, 0, 0), -1)
    cv2.putText(f, '%.1fs' % t, (4, 20), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 255, 255), 2)
    tiles.append(f)
    if len(tiles) == cols * rows:
        flush()
    t += step
flush()
print('sheets', n, 'duration', round(dur, 1))
