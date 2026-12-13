"""Collage plates for the national register. No text or runtime values baked in."""
from pathlib import Path
from random import Random
from math import sin
from PIL import Image, ImageDraw, ImageOps, ImageFilter, ImageEnhance

UI = Path(__file__).resolve().parents[2] / 'Project/project-keynes/assets/ui'
OUT = UI / 'family_folio'
R = Random(1652)


def print_cut(page, name, width, anchor, opacity, mirror=False):
    art = Image.open(UI / 'annual_chronicle' / (name + '.png')).convert('RGBA')
    art = art.crop(art.getbbox())
    if mirror:
        art = ImageOps.mirror(art)
    art = art.resize((width, round(width * art.height / art.width)), Image.Resampling.LANCZOS)
    ink = ImageEnhance.Color(art).enhance(.75)
    ink.putalpha(art.getchannel('A').point(lambda a: a * opacity))
    page.alpha_composite(ink, (anchor[0], anchor[1]-ink.height))


def panorama():
    page = Image.new('RGBA', (1800, 420))
    d = ImageDraw.Draw(page)
    for radius in (98, 91, 85):
        d.ellipse((1260-radius, 145-radius, 1260+radius, 145+radius),
                  fill='#d8995860' if radius == 85 else None, outline='#ba7f4077', width=2)
    for k, (tint, edge) in enumerate([('#83866c35', '#8a82684a'), ('#94915b44', '#97834655'), ('#51807740', '#4c696156')]):
        points = [(x, int(212+42*k+47*sin(.011*x+k)+R.uniform(-23,21))) for x in range(-5,1840,24)]
        d.polygon(points+[(1810,420),(-5,420)], fill=tint)
        d.line(points, fill=edge, width=2)
    for _ in range(12):
        x, y = R.randint(570,1100), R.randint(75,165)
        r = R.randint(5,17)
        d.line([(x-r, y-r//3), (x,y), (x+r,y-r//2)], '#7142259a', 2)
    print_cut(page, 'chronicle_pencil_scene', 548, (0,413), .51, True)
    print_cut(page, 'agrarian', 330, (387,420), .43)
    print_cut(page, 'kingdom', 592, (1208,421), .70)
    print_cut(page, 'exploration', 358, (962,429), .65, True)
    alpha = page.getchannel('A')
    fade = Image.new('L', (1800,420))
    ImageDraw.Draw(fade).rectangle((12,0,1788,394), 255)
    from PIL import ImageChops
    page.putalpha(ImageChops.multiply(alpha, fade.filter(ImageFilter.GaussianBlur(17))))
    page.save(OUT/'register_countryside.webp', quality=93)


def slip(*, pin=False):
    # Flat middle for nine-slicing; fibres, under-sheet and turned corner are real alpha.
    w, h = (328 if pin else 1200), 100
    rng = Random(1859) if pin else R
    page = Image.new('RGBA',(w,h))
    base = Image.open(UI/'paper_aux_v1/torn_note_v1.png').convert('RGB')
    base = base.crop((base.width//6, base.height//4, 5*base.width//6, base.height//2)).resize((w,h))
    for layer, tint in enumerate(['#a87b48','#fff3d4','#fffbed']):
        mask = Image.new('L', (w,h))
        def edge(y):
            return [(x,y+round(1.3*sin(x*.061+layer)+rng.uniform(-1.5,1.5))) for x in range(8,w-7,2)]
        path = edge(6+layer)+edge(92-layer*2)[::-1]
        m = ImageDraw.Draw(mask)
        m.polygon(path, 255)
        for y in range(5,h-6):
            m.line((0,y,8+rng.randint(0,4),y),0)
            m.line((w-9-rng.randint(0,5),y,w,y),0)
        if layer==2:
            m.polygon([(w-35,90),(w-9,64),(w,90)],0)
        shadow=Image.new('RGBA',page.size,'#47240c')
        shadow.putalpha(mask.filter(ImageFilter.GaussianBlur(2)).point(lambda x:x*.45))
        page.alpha_composite(shadow,(1,3))
        leaf=ImageOps.colorize(base.convert('L'),'#7b5433',tint,blackpoint=110,whitepoint=252)
        leaf.putalpha(mask)
        page.alpha_composite(leaf)
    d=ImageDraw.Draw(page)
    d.polygon([(w-34,87),(w-31,68),(w-13,66)], '#986740')
    d.polygon([(w-34,86),(w-35,66),(w-14,66)], '#ecd298')
    d.line([(w-34,86),(w-35,66),(w-14,66)],'#fff8df',2)
    if pin:
        # The HUD has no crest column below its heading. Keep the writing area clear.
        page.save(OUT/'pin_slip.webp', quality=95)
        return
    for x in [84,86]: d.line((x,17,x,77),'#bc9660')
    page.save(OUT/'register_slip.webp', quality=95)


if __name__ == '__main__':
    panorama()
    slip()
    slip(pin=True)
