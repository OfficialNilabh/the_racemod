"""Contact sheet of ref_plot overlays (fitted line): ref_sheet.py out.png slug1 slug2 ... (2 x 2 per sheet)."""
import sys, os, subprocess
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out, slugs = sys.argv[1], sys.argv[2:]
ims = []
for s in slugs:
    f = '%s/test/audit/lines/_ref_%s.png' % (ROOT, s)
    fit = '%s/test/audit/_reffit_%s.json' % (ROOT, s)
    subprocess.run([sys.executable, '%s/tools/ref_plot.py' % ROOT, s, f, fit if os.path.exists(fit) else '-'], check=True, capture_output=True)
    ims.append(Image.open(f))
cols = 2
rows = (len(ims) + 1) // 2
sheet = Image.new('RGB', (1100 * cols, 1100 * rows))
for i, im in enumerate(ims):
    sheet.paste(im, ((i % cols) * 1100, (i // cols) * 1100))
sheet.resize((900 * cols, 900 * rows)).save(out)
print('saved', out)
