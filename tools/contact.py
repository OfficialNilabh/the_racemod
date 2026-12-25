"""contact sheet: contact.py out.jpg cols width files..."""
import sys, cv2, numpy as np, os
o, c, w = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); R = []
for f in sys.argv[4:]:
    i = cv2.imread(f); i = cv2.resize(i, (w, int(w * i.shape[0] / i.shape[1])), interpolation=cv2.INTER_AREA); cv2.putText(i, os.path.basename(f)[:-4], (4, i.shape[0] - 5), 0, .42, (0, 0, 0), 3); cv2.putText(i, os.path.basename(f)[:-4], (4, i.shape[0] - 5), 0, .42, (255, 255, 255), 1); R.append(i)
while len(R) % c: R.append(np.zeros_like(R[0]))
cv2.imwrite(o, np.vstack([np.hstack(R[k:k + c]) for k in range(0, len(R), c)]), [1, 88])
