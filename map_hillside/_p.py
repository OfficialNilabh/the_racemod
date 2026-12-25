s=open('place.py',encoding='utf8').read()
s=s.replace("GM, LM, MA, mb, need, step, best):","GM, LM, MA, mb, need, step, best, box):")
s=s.replace("""    for i in range(int(-gx0) + 1, int(nx - gx1) - 1, step):
        for j in range(int(-gz0) + 1, int(nz - gz1) - 1, step):""","""    cx = (gx0 + gx1) / 2; cz = (gz0 + gz1) / 2                      # box: where the middle of the track may stand
    for i in range(max(int(-gx0) + 1, int(box[0] - cx)), min(int(nx - gx1) - 1, int(box[1] - cx) + 1), step):
        for j in range(max(int(-gz0) + 1, int(box[2] - cz)), min(int(nz - gz1) - 1, int(box[3] - cz) + 1), step):""")
s=s.replace("mirror=True, small=False):","mirror=True, small=False, box=None, tidy=False):")
s=s.replace("CM[cls] if mirror else 0., step, b)","CM[cls] if mirror else 0., step, b, np.array([-1e5, 1e5, -1e5, 1e5]) if box is None else (np.array(box) - np.array([A['x0'], A['x0'], A['z0'], A['z0']])) / H)")
s=s.replace("                if r[1] >= 0: b = r[0]","""                if tidy:                                  # square to the court is worth .4 m, more than 2 m of room is worth nothing
                    if r[1] >= 0:
                        v = min(r[0], 2.) + (.4 if a % 90 == 0 else 0)
                        if hit is None or v > hit[4]: hit = (round(float(r[0]), 2), w % 360, round(A['x0'] + r[1] * H, 2), round(A['z0'] + r[2] * H, 2), v)
                    continue
                if r[1] >= 0: b = r[0]""")
open('place.py','w',encoding='utf8').write(s)
