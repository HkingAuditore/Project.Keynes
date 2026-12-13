"""Bake the close-range sprite strip from the same albedo art as trade/settlements."""
from pathlib import Path
import random
from PIL import Image, ImageDraw, ImageOps, ImageFilter

ROOT = Path(__file__).resolve().parents[2] / 'Project/project-keynes/assets'
SIZE = 96
sheet = Image.new('RGBA', (4 * SIZE, 3 * SIZE))
vehicles = Image.open(ROOT / 'vfx/trade/vehicles_topdown_v2.png').convert('RGBA')


def place(index, sprite, width=84):
    sprite.thumbnail((width, width), Image.Resampling.LANCZOS)
    sheet.alpha_composite(sprite, (index % 4 * SIZE + (SIZE - sprite.width) // 2,
                                   index // 4 * SIZE + (SIZE - sprite.height) // 2))


def vehicle(box):
    im = vehicles.crop(box)
    im.putalpha(im.getchannel('A').point(lambda a: a if a > 24 else 0))
    return im


def gull(fold):
    # Dorsal silhouette, bill to the east. Keep the head and torso fixed across poses.
    im = Image.new('RGBA', (384, 384))
    d = ImageDraw.Draw(im)
    def wing(points, color):
        for side in [-1, 1]:
            def project(x, y):
                return (x - fold * max(0, y - 55) * .34, 192 + side * y * (1 - fold * .28))
            d.polygon([project(x, y) for x, y in points], fill=color)
    wing([(159, 4), (175, 77), (186, 120), (148, 190), (195, 156), (226, 91), (211, 53), (215, 9)], '#585956')
    for i in range(7):
        wing([(188, 85), (148 + i*9, 187 - i*7), (164 + i*8, 180 - i*7), (218, 95)], ['#454948', '#535858', '#686e6d'][i%3])
    wing([(153, 13), (164, 59), (180, 117), (193, 138), (215, 111), (224, 79), (208, 41), (210, 8)], '#aaaead')
    wing([(175, 10), (188, 73), (195, 123), (219, 86), (207, 29), (204, 10)], '#d2d2c7')
    for i in range(9):
        y = i * 10 + 15
        wing([(164+i*3, y), (154+i*3, y+10), (190+i*2, y+3)], '#bcbeb5')
    d.polygon([(160, 184), (115, 174), (118, 211), (161, 201)], '#c8c8bb')
    d.polygon([(246, 186), (275, 192), (246, 198)], '#b69865')
    d.ellipse((136, 173, 238, 211), '#949692')
    d.ellipse((155, 176, 240, 207), '#d5d4c8')
    d.ellipse((215, 176, 253, 207), '#ede8d8')
    return im


def wake():
    rng = random.Random(4051)
    foam = Image.new('RGBA', (384, 384))
    d = ImageDraw.Draw(foam)
    for side in [-1, 1]:
        for _ in range(1700):
            t = rng.random()
            x = 187 - 171*t
            y = 192 + side * (9 + 42*t**.72 + rng.gauss(0, 1.8 + 7*t))
            r = rng.uniform(.7, 2.8)
            d.ellipse((x-r, y-r, x+r, y+r), (220, 230, 216, int((1-t)**.65 * 220)))
    return foam.filter(ImageFilter.GaussianBlur(1.15))


dust = Image.open(ROOT / 'vfx/settlement_dust.png').convert('RGBA')
smoke = ImageOps.colorize(ImageOps.grayscale(dust), '#8a857b', '#ede9df').convert('RGBA')
smoke.putalpha(dust.getchannel('A'))
place(0, smoke)
place(1, gull(0))
place(2, gull(1))
place(3, vehicle((512, 0, 1024, 256)))
place(4, wake())


def awnings():
    # Two canvas bays viewed from the zenith. Stock baskets face the plaza.
    result = Image.new('RGBA', (288, 150))
    for x, shade in [(6, '#b07550'), (151, '#74827b')]:
        cloth = vehicle((35, 560, 254, 686)).resize((129, 88), Image.Resampling.LANCZOS)
        stripe = ImageOps.colorize(ImageOps.grayscale(cloth), '#362f24', shade)
        for start in [0, 52, 104]:
            cloth.paste(stripe.crop((start, 0, start+25, 88)), (start, 0))
        result.alpha_composite(cloth, (x, 8))
        result.alpha_composite(vehicle((77, 330, 196, 411)).resize((54, 37)), (x+6, 98))
        result.alpha_composite(vehicle((39, 821, 241, 929)).resize((64, 35)), (x+61, 97))
    return result


def timber():
    wood = Image.new('RGBA', (288, 142))
    d = ImageDraw.Draw(wood)
    rng = random.Random(413)
    for y in range(6, 121, 23):
        x = rng.randrange(5, 30)
        end = rng.randrange(244, 282)
        d.rounded_rectangle((x, y, end, y+21), 7, rng.choice(['#876344', '#927150', '#9b7955']), '#4e3e2b', 3)
        d.line((x+8, y+8, end-9, y+8), '#b3966c', 3)
    for x in [63, 204]:
        d.rectangle((x, 4, x+8, 140), '#574737', '#ac8f65', 2)
    return wood


def trellis():
    bed = Image.new('RGBA', (288, 128))
    d = ImageDraw.Draw(bed)
    rng = random.Random(117)
    for y in [30, 83]:
        for x in range(16, 274, 24):
            r = rng.randint(12, 20)
            d.ellipse((x-r, y-r, x+r, y+r), rng.choice(['#626947', '#747d49', '#636f38']), '#47492c', 2)
            d.ellipse((x-6,y-6,x+7,y+5), '#98a360')
    for y in [4, 112]:
        d.rectangle((4, y, 284, y+9), '#ab8c61', '#54432d', 2)
        for x in range(6, 282, 55):
            d.ellipse((x-5, y-3, x+6, y+12), '#866843', '#433323', 2)
    return bed


def fishing_rack():
    result = Image.new('RGBA', (290, 136))
    d = ImageDraw.Draw(result)
    d.rectangle((12, 10, 190, 126), '#776c50', '#4e402e', 6)
    for x in range(20, 187, 19):
        d.line((x, 15, x, 122), '#c3ac80', 3)
    for y in range(18, 123, 18):
        d.line((14, y, 186, y), '#b69f75', 3)
    for x in [26, 60, 94, 128, 162]:
        for y in [23, 72]:
            d.ellipse((x, y, x+15, y+37), '#b3b8ac', '#454f50', 2)
            d.polygon([(x+7,y+33), (x,y+43), (x+14,y+43)], '#66706a')
    result.alpha_composite(vehicle((141, 330, 196, 411)).resize((74, 110)), (205, 12))
    return result


# Oriented details occupy atlas slots 5–10, shader kinds 10–15.
place(5, vehicle((275, 76, 455, 202)))
place(6, awnings())
place(7, vehicle((39, 821, 241, 929)))
place(8, timber())
place(9, trellis())
place(10, fishing_rack())
# Leave a transparent gutter around every sprite before mip generation.
for index in range(11):
    x, y = (index % 4) * SIZE, (index // 4) * SIZE
    bounds = sheet.crop((x, y, x + SIZE, y + SIZE)).getchannel('A').getbbox()
    if not bounds or min(bounds[:2]) < 6 or max(bounds[2:]) > SIZE - 6:
        raise ValueError(f'Empty or bleeding atlas tile {index}: {bounds}')
sheet.save(ROOT / 'rendering/ambient/living.png', optimize=True)
