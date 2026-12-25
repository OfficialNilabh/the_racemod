"""Contact sheets of the racing-line QA's worst cases: per case the in-game top + oblique shots (red ball = the flaw)
and the plot (top view, zoom, side view, height profile).

  python tools/qa_line_sheet.py <run> [kind ...]      -> test/line_qa/<run>/sheets/<src>_<kind>.jpg
"""
import json, os, sys
from PIL import Image, ImageDraw

ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'


def main():
    run = sys.argv[1]
    want = set(sys.argv[2:])
    base = ROOT + run + '/'
    s = json.load(open(base + 'summary.json'))
    os.makedirs(base + 'sheets', exist_ok=True)
    for src, kinds in s['worst'].items():
        for kind, cases in kinds.items():
            if want and kind not in want:
                continue
            rows = []
            for c in cases:
                if 'shot' not in c and 'plot' not in c:
                    continue
                row = Image.new('RGB', (2400, 470), (12, 12, 12))
                x = 0
                if 'shot' in c:
                    for k in (0, 1):
                        p = base + c['shot'].replace('_0.jpg', '_%d.jpg' % k)
                        if os.path.exists(p):
                            im = Image.open(p).convert('RGB')
                            im.thumbnail((800, 450))
                            row.paste(im, (x, 20))
                        x += 800
                else:
                    x = 1600
                if 'plot' in c and os.path.exists(base + c['plot']):
                    im = Image.open(base + c['plot']).convert('RGB')
                    im.thumbnail((800, 450))
                    row.paste(im, (1600, 20))
                ImageDraw.Draw(row).text((6, 4), '%s  %.3f  %s' % (c['line'], c['value'], c['text'][:200]), fill=(255, 255, 0))
                rows.append(row)
            if not rows:
                continue
            sheet = Image.new('RGB', (2400, 470 * len(rows)), (0, 0, 0))
            for i, r in enumerate(rows):
                sheet.paste(r, (0, 470 * i))
            sheet.save(base + 'sheets/%s_%s.jpg' % (src, kind), quality=85)
    print('sheets in', base + 'sheets')


if __name__ == '__main__':
    main()
