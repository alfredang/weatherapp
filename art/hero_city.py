import random
random.seed(7)
W,H=2400,800
o=[]
a=o.append
a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">')
a('''<defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
 <stop offset="0" stop-color="#3D9BFF"/><stop offset="0.55" stop-color="#8ED8FF"/><stop offset="1" stop-color="#FFE7B0"/></linearGradient>
<radialGradient id="glow"><stop offset="0" stop-color="#FFF3B0" stop-opacity="0.9"/><stop offset="1" stop-color="#FFF3B0" stop-opacity="0"/></radialGradient>
<linearGradient id="sun" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFE15A"/><stop offset="1" stop-color="#FFA41B"/></linearGradient>
<linearGradient id="ground" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5DD07A"/><stop offset="1" stop-color="#2FA35A"/></linearGradient>
<linearGradient id="water" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4FC3F7"/><stop offset="1" stop-color="#2B8FE0"/></linearGradient>
</defs>''')
a(f'<rect width="{W}" height="{H}" fill="url(#sky)"/>')
# sun
sx,sy=1640,230
a(f'<circle cx="{sx}" cy="{sy}" r="260" fill="url(#glow)"/>')
import math
for i in range(12):
    ang=i*math.pi/6
    x1,y1=sx+math.cos(ang)*120,sy+math.sin(ang)*120
    x2,y2=sx+math.cos(ang)*165,sy+math.sin(ang)*165
    a(f'<line x1="{x1:.0f}" y1="{y1:.0f}" x2="{x2:.0f}" y2="{y2:.0f}" stroke="#FFC93C" stroke-width="16" stroke-linecap="round"/>')
a(f'<circle cx="{sx}" cy="{sy}" r="98" fill="url(#sun)"/>')
def cloud(cx,cy,s,op=1):
    p=[(0,0,60),(-70,15,45),(70,12,50),(-30,-35,50),(35,-40,58),(120,25,35),(-115,28,32)]
    a(f'<g opacity="{op}">')
    a(f'<rect x="{cx-140*s:.0f}" y="{cy+5*s:.0f}" width="{280*s:.0f}" height="{55*s:.0f}" rx="{27*s:.0f}" fill="#FFFFFF"/>')
    for dx,dy,r in p:
        a(f'<circle cx="{cx+dx*s:.0f}" cy="{cy+dy*s:.0f}" r="{r*s:.0f}" fill="#FFFFFF"/>')
    a('</g>')
cloud(1500,330,1.05)
cloud(1190,120,0.7,0.95)
cloud(130,320,0.6,0.9)
cloud(2150,150,0.85,0.9)
cloud(1980,380,0.6,0.85)
# back skyline
x=0
while x<W:
    w=random.randint(70,140); h=random.randint(180,330)
    a(f'<rect x="{x}" y="{H-110-h}" width="{w}" height="{h+110}" fill="#B7A8F2" opacity="0.75"/>')
    if random.random()<0.25:
        a(f'<rect x="{x+w//2-4}" y="{H-110-h-40}" width="8" height="40" fill="#B7A8F2" opacity="0.75"/>')
    x+=w+random.randint(0,12)
# front skyline
cols=["#FF6B6B","#2EC4B6","#FFB627","#3A86FF","#FF5DA2","#8B5CF6","#FF8C42","#06B6D4","#22C55E","#F43F5E"]
x=-20; i=0
while x<W:
    w=random.randint(90,170); h=random.randint(110,260)
    c=cols[i%len(cols)]; i+=1
    top=H-90-h
    a(f'<rect x="{x}" y="{top}" width="{w}" height="{h+90}" rx="6" fill="{c}"/>')
    kind=random.random()
    if kind<0.2:
        a(f'<polygon points="{x},{top+2} {x+w/2:.0f},{top-50} {x+w},{top+2}" fill="{c}"/>')
    elif kind<0.35:
        a(f'<rect x="{x+w*0.25:.0f}" y="{top-26}" width="{w*0.5:.0f}" height="30" rx="4" fill="{c}"/>')
    # windows
    for wy in range(top+22,H-100,34):
        for wx in range(x+16,x+w-24,30):
            lit=random.random()<0.75
            a(f'<rect x="{wx}" y="{wy}" width="16" height="20" rx="3" fill="{"#FFF6D5" if lit else "#FFFFFF"}" opacity="{0.9 if lit else 0.35}"/>')
    x+=w+random.randint(6,22)
# ground + trees + water
a(f'<rect x="0" y="{H-95}" width="{W}" height="95" fill="url(#ground)"/>')
a(f'<rect x="0" y="{H-38}" width="{W}" height="38" fill="url(#water)"/>')
for k in range(0,W,40):
    a(f'<rect x="{k+8}" y="{H-24}" width="22" height="4" rx="2" fill="#FFFFFF" opacity="0.5"/>')
tx=30
while tx<W:
    r=random.randint(22,34)
    a(f'<rect x="{tx-4}" y="{H-75}" width="8" height="30" fill="#7A4E2D"/>')
    a(f'<circle cx="{tx}" cy="{H-78-r//2}" r="{r}" fill="{random.choice(["#1FAA59","#34C46A","#139A4E"])}"/>')
    tx+=random.randint(70,140)
a('</svg>')
open('hero_city.svg','w').write('\n'.join(o))
