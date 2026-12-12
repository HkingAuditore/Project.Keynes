from pathlib import Path
P = Path(__file__).resolve().parents[2] / "Project/project-keynes"
from PIL import Image, ImageDraw, ImageOps, ImageFilter,ImageChops,ImageEnhance
import math,random
A=P/'assets/ui/annual_chronicle';B=P/'assets/ui/family_folio';B.mkdir(exist_ok=True)
arts=['agrarian','stone','exploration','kingdom','steam','electrical','enlightenment','empire','exploration','stone','kingdom','agrarian','empire','enlightenment']
colors=['486541','205765','924525','394c70','9d5827','94382f','664658']
for i,name in enumerate(arts):
 r=random.Random(900+i);k=i//2; ink='#'+colors[k];w,h=880,410
 im=Image.new('RGB',(w,h),'#f8ebcb');d=ImageDraw.Draw(im,'RGBA')
 tint=tuple(bytes.fromhex(colors[k]));d.rectangle((0,0,w,h),tint+(45,));sx=720 if i%2 else 174
 for j in range(55):
  t=j*math.pi/27.5;d.polygon([(sx,145),(sx+1100*math.cos(t),145+1100*math.sin(t)),(sx+1100*math.cos(t+.052),145+1100*math.sin(t+.052))],(255,249,208,66))
 for j in [96,86,81]: d.ellipse((sx-j,145-j,sx+j,145+j),fill='#ecc271' if j==81 else None,outline='#b4813a',width=2)
 for y in [167,209,255,310]:
  pts=[(x,y+int(31*math.sin(x*.018+i)+r.uniform(-26,15))) for x in range(-5,w+30,22)];d.polygon(pts+[(w,h),(0,h)],tint+(52,));d.line(pts,tint+(110,),2)
 for j in range(46):
  y=r.randrange(315,411);x=r.randrange(0,w);d.line((x,y,x+r.randrange(20,145),y-4),(254,224,159,106),2)
 for j in range(7):
  x=r.randrange(24,164) if sx<200 else r.randrange(728,855);y=r.randrange(40,110);d.line([(x-8,y-4),(x,y),(x+8,y-3)],(71,53,31,192),2)
 for layer,side in [(('chronicle_pencil_scene' if k!=4 else 'kingdom'),True),(name,False)]:
  src=Image.open(A/(layer+'.png')).convert('RGBA');src=src.crop(src.getbbox());src=ImageOps.mirror(src) if ((i%2==1) != side) else src
  src.thumbnail((480,250) if side else (800,428),Image.Resampling.LANCZOS)
  x=(0 if sx<200 else w-src.width) if side else (w-src.width+12 if sx<200 else -12)
  y=h-src.height+(33 if side else 24);im.paste(src,(x,y),src)
 d=ImageDraw.Draw(im,'RGBA');d.rectangle((1,1,w-2,h-2),outline='#573f23',width=6);d.rectangle((7,7,w-8,h-8),outline='#dfb764',width=3)
 for x in [11,w-11]:
  for y in [11,h-11]:d.polygon([(x-18,y),(x,y-18),(x+18,y),(x,y+18)],fill='#b58c4a',outline='#473420',width=3)
 im.save(B/('scene_%02d.webp'%i),quality=91)
# Die-cut shields with enamel fields. Use original project illustrations as charges.
shapes=[[(8,9),(92,9),(90,56),(80,76),(50,96),(20,76),(10,56)],[(5,21),(50,3),(95,21),(87,75),(50,96),(13,75)],[(4,6),(50,15),(96,6),(90,68),(50,98),(10,68)],[(50,1),(99,50),(50,99),(1,50)],[(16,4),(84,4),(97,18),(97,69),(50,95),(3,69),(3,18)],[(50+47*math.cos(t*math.pi/36),50+47*math.sin(t*math.pi/36)) for t in range(72)]]
for k,c in enumerate(colors):
 for j,poly in enumerate(shapes):
  im=Image.new('RGBA',(300,300));d=ImageDraw.Draw(im)
  for s,col in [(1,'#392717'),(.963,'#edcf84'),(.91,'#916126'),(.88,'#f3dc9d'),(.83,'#'+c),(.72,'#dfb56c'),(.70,'#'+c)]: d.polygon([(150+(x-50)*s*3,150+(y-50)*s*3) for x,y in poly],fill=col)
  im.resize((144,144),Image.Resampling.LANCZOS).save(B/f'shield_{k}_{j}.png')
for i,p in enumerate(sorted((P/'assets/icons/era').glob('*.png'))+[A/'chronicle_pencil_badge.png']):
 im=Image.open(p).convert('RGBA');im=im.crop(im.getbbox());im.thumbnail((124,124));im.save(B/f'charge_{i}.png')
