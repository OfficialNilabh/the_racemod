from PIL import Image, ImageDraw
import os
R = 'D:/ClaudeProjects/zone-racemod/map/renders/'
names = ['overview', 'large', 'medium', 'small', 'small_cutaway', 'room', 'room_out', 'stand_back', 'stand_front', 'courts_low', 'field_low']
for part, (a, b) in enumerate(((0, 6), (6, 11))):
    ns = names[a:b]
    W, H = 960, 540
    sh = Image.new('RGB', (W * 2, H * ((len(ns) + 1) // 2)))
    d = ImageDraw.Draw(sh)
    for i, n in enumerate(ns):
        sh.paste(Image.open(R + n + '.jpg').resize((W, H)), ((i % 2) * W, (i // 2) * H))
        d.text(((i % 2) * W + 8, (i // 2) * H + 6), n, fill='yellow')
    sh.save(R + f'_sheet{part + 1}.jpg', quality=88)
