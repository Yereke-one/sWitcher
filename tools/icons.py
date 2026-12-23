import math
def squircle(c=512,a=412,n=5,k=360):
    p=[]
    for i in range(k):
        t=2*math.pi*i/k; f=lambda v: math.copysign(abs(v)**(2/n),v)
        p.append(f"{c+a*f(math.cos(t)):.1f} {c+a*f(math.sin(t)):.1f}")
    return "M"+"L".join(p)+"Z"
SQ=squircle()
def K(x,y,h,w,col,extra="",tail=True):
    """Қ штрихами: x — центр буквы, y — верх, h — высота, w — толщина."""
    a=.66*h; x=x-(a+(.10*w if tail else 0))/2; m=y+h*.60
    t=.40; px,py=x+a*t, m-(m-y)*t           # точка на верхней диагонали, откуда идёт нижняя
    d=f"M{x:.0f} {y}V{y+h}M{x+a*.96:.0f} {y}L{x:.0f} {m:.0f}M{px:.0f} {py:.0f}L{x+a:.0f} {y+h}"
    if tail: d+=f"h{w*.10:.0f}v{w*.85:.0f}"
    return f'<path d="{d}" fill="none" stroke="{col}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" {extra}/>'
def wrap(defs,body):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs><clipPath id="c"><path d="{SQ}"/></clipPath>
<filter id="drop" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity=".32"/></filter>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset=".35" stop-color="#fff" stop-opacity=".06"/><stop offset="1" stop-color="#fff" stop-opacity=".14"/></linearGradient>{defs}</defs>
<path d="{SQ}" fill="#000" filter="url(#drop)"/><g clip-path="url(#c)">{body}<path d="{SQ}" fill="none" stroke="url(#rim)" stroke-width="7"/></g></svg>'''
# 1. Светящаяся клавиша
key=wrap('''<radialGradient id="bg" cx=".5" cy=".30" r=".95"><stop offset="0" stop-color="#2b3a78"/><stop offset=".55" stop-color="#141a44"/><stop offset="1" stop-color="#090b22"/></radialGradient>
<linearGradient id="glow" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#19e3ff"/><stop offset="1" stop-color="#ffc83a"/></linearGradient>
<linearGradient id="side" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#39457f"/><stop offset="1" stop-color="#12173a"/></linearGradient>
<linearGradient id="top" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5a69b4"/><stop offset="1" stop-color="#2c3774"/></linearGradient>
<linearGradient id="hl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".7"/><stop offset=".4" stop-color="#fff" stop-opacity="0"/></linearGradient>
<filter id="b1" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="46"/></filter><filter id="b2" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="20"/></filter>''',
f'''<rect width="1024" height="1024" fill="url(#bg)"/><rect x="208" y="236" width="608" height="600" rx="150" fill="url(#glow)" filter="url(#b1)" opacity=".95"/>
<rect x="222" y="226" width="580" height="590" rx="132" fill="url(#side)"/><rect x="262" y="236" width="500" height="484" rx="108" fill="url(#top)"/>
<rect x="265" y="239" width="494" height="478" rx="105" fill="none" stroke="url(#hl)" stroke-width="6"/>
{K(512,336,250,66,"url(#glow)",'filter="url(#b2)" opacity=".9"')}{K(512,336,250,60,"#fff")}''')
# 2. Переключатель
tog=wrap('''<linearGradient id="bg" x1="0" y1="0" x2=".6" y2="1"><stop offset="0" stop-color="#37d6f2"/><stop offset=".55" stop-color="#0a9fd0"/><stop offset="1" stop-color="#045d9c"/></linearGradient>
<linearGradient id="tr" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#033a66"/><stop offset="1" stop-color="#0a6aa3"/></linearGradient>
<radialGradient id="kn" cx=".38" cy=".25" r=".9"><stop offset="0" stop-color="#fff3bf"/><stop offset=".45" stop-color="#ffd040"/><stop offset="1" stop-color="#f59a0c"/></radialGradient>
<radialGradient id="sun" cx=".5" cy="0" r=".9"><stop offset="0" stop-color="#fff" stop-opacity=".45"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<filter id="ks" x="-40%" y="-40%" width="180%" height="180%"><feDropShadow dx="0" dy="20" stdDeviation="20" flood-color="#012" flood-opacity=".5"/></filter>''',
f'''<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="620" fill="url(#sun)"/>
<rect x="172" y="312" width="680" height="400" rx="200" fill="url(#tr)"/><rect x="176" y="316" width="672" height="392" rx="196" fill="none" stroke="#012a4a" stroke-opacity=".55" stroke-width="8"/>
<path d="M200 560A196 196 0 0 0 372 706H652" fill="none" stroke="#fff" stroke-opacity=".28" stroke-width="6" stroke-linecap="round"/>
<g fill="none" stroke="#9fe6f7" stroke-width="42" stroke-linecap="round" opacity=".85"><circle cx="300" cy="504" r="64"/><path d="M322 532L364 576"/></g>
<circle cx="644" cy="512" r="226" fill="url(#kn)" filter="url(#ks)"/><circle cx="644" cy="512" r="221" fill="none" stroke="#fff" stroke-opacity=".55" stroke-width="7"/>
{K(644,392,206,54,"#07355c")}''')
# 3. Орнамент
arm="M388 512C540 512 700 470 716 344C726 252 620 204 556 262C506 310 540 392 604 384C634 380 648 352 634 330"
low="M388 512C540 512 700 554 716 680C726 772 620 820 556 762C506 714 540 632 604 640C634 644 648 672 634 694"
orn=wrap('''<radialGradient id="bg" cx=".35" cy=".2" r="1.1"><stop offset="0" stop-color="#e2453c"/><stop offset=".5" stop-color="#a3123a"/><stop offset="1" stop-color="#4b0730"/></radialGradient>
<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="350" y1="230" x2="700" y2="830"><stop offset="0" stop-color="#fff1bd"/><stop offset=".45" stop-color="#ffcf4a"/><stop offset="1" stop-color="#ee9414"/></linearGradient>
<filter id="gs" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="14" stdDeviation="12" flood-color="#25001a" flood-opacity=".55"/></filter>''',
f'''<rect width="1024" height="1024" fill="url(#bg)"/><g filter="url(#gs)" fill="none" stroke="url(#g)" stroke-width="58" stroke-linecap="round" stroke-linejoin="round" transform="translate(-14 -22) translate(512 512) scale(.93) translate(-512 -512)"><path d="M348 226V798" stroke-width="74"/><path d="{arm}"/><path d="{low}"/><path d="M708 734L772 812V878"/></g>''')
V={"1":key,"2":tog,"3":orn}
if __name__=="__main__":
    from playwright.sync_api import sync_playwright
    import os,glob
    from PIL import Image
    exe=next(iter(glob.glob('/opt/pw-browsers/chromium-*/chrome-linux*/chrome')+glob.glob('/root/.cache/ms-playwright/chromium-*/chrome-linux*/chrome')),None)
    with sync_playwright() as p:
        b=p.chromium.launch(executable_path=exe) if exe else p.chromium.launch(); g=b.new_page(viewport={"width":1024,"height":1024})
        for n,s in V.items():
            open(f"{n}.svg","w").write(s)
            g.set_content(f'<style>body{{margin:0;background:transparent}}svg{{width:1024px;height:1024px;display:block}}</style>{s}'); g.screenshot(path=f"{n}.png",omit_background=True)
        b.close()
    W=Image.new("RGB",(1320,640),"#f2f2f4"); W.paste("#1d1d22",(0,500,1320,640))
    for i,n in enumerate(V):
        im=Image.open(f"{n}.png").convert("RGBA"); t=im.resize((420,420),Image.LANCZOS); W.paste(t,(10+i*440,20),t)
        x=50+i*440
        for z in (128,64,32,16): t=im.resize((z,z),Image.LANCZOS); W.paste(t,(x,570-z//2),t); x+=z+26
    W.save("sheet.png")
