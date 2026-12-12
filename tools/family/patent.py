"""Engraved silk binding and separate vermilion wax medallion; no baked text."""
import math
from pathlib import Path
from random import Random
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[2] / 'Project/project-keynes/assets/ui/family_folio'
rng = Random(4307)
W, H = 800, 960
page = Image.new('RGB', (W, H), '#203a3e')
d = ImageDraw.Draw(page, 'RGBA')
for y in range(H):
    d.line((0, y, W, y), (255, 226, 137, rng.randrange(15)))
for x in range(0, W, 3):
    d.line((x, 0, x, H), (0, 4, 12, rng.randrange(32)))
for y in range(-48, H + 50, 48):
    for x in range(-48 + y % 96, W + 96, 96):
        for r in (32, 40, 48):
            d.arc((x-r, y-r, x+r, y+r), 180, 360, (209, 192, 135, 36), 2)
for n, width in [(6, 5), (15, 2), (31, 2), (38, 3)]:
    d.rounded_rectangle((n, n, W-n, H-n), 12, outline='#dba967', width=width)
for x in [0, W]:
    for y in [0, H]:
        for r in [118, 128, 142, 156]:
            d.ellipse((x-r, y-r, x+r, y+r), outline='#b98a4b', width=3)
        for j in range(16):
            a = j * math.pi / 30
            cx = x + (1 if x == 0 else -1) * 135 * math.cos(a)
            cy = y + (1 if y == 0 else -1) * 135 * math.sin(a)
            d.ellipse((cx-4, cy-4, cx+4, cy+4), fill='#ffe0a2')
for n in range(14):
    pts = []
    for j in range(721):
        a = j * math.tau / 720
        r = 248 + 43 * math.cos(a*12+n*0.37) + 20 * math.cos(4*a)
        pts.append((400 + r*math.cos(a), 480 + r*math.sin(a)))
    d.line(pts, (241, 194, 109, 160), 2)
for r in (175, 186, 195, 324, 330):
    d.ellipse((400-r, 480-r, 400+r, 480+r), outline='#d6a457', width=3)
for y in [85, 875]:
    for x in range(240, 561, 32):
        r = 16 if x == 400 else 7
        d.polygon([(x-r,y),(x,y-r),(x+r,y),(x,y+r)], fill='#e6bf72')
page.save(OUT/'patent_back.webp', quality=94)

wax = Image.new('RGBA', (400, 400))
d = ImageDraw.Draw(wax)
for r, offset, color in [(188,9,'#190e11aa'),(186,0,'#590f10'),(182,0,'#c23723'),(169,0,'#8f140f')]:
    pts = []
    for j in range(360):
        a = math.radians(j)
        s = r + 5*math.cos(7*a) + 4*math.sin(11*a) + 2*math.sin(17*a)
        pts.append((200+s*math.cos(a), 200+offset+s*math.sin(a)))
    d.polygon(pts, fill=color)
for r, color, width in [(151,'#f17a42',6),(141,'#500e11',9),(133,'#ec9d52',3)]:
    d.ellipse((200-r,200-r,200+r,200+r),outline=color,width=width)
for j in range(8):
    a = j*math.pi/4
    def pt(theta, r):
        return (200+math.cos(theta)*r,200+math.sin(theta)*r)
    d.polygon([pt(a,26),pt(a-0.31,69),pt(a,119),pt(a+0.31,69)],fill='#eeb966',outline='#662109',width=4)
    d.line([pt(a,45),pt(a,97)],fill='#ab3020',width=5)
d.ellipse((170,170,230,230),fill='#fcda81',outline='#6c190b',width=6)
wax.filter(ImageFilter.GaussianBlur(0.65)).save(OUT/'patent_seal.webp', quality=96)
