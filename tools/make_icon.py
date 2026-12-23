"""Значок sWitcher: Қ с завитком «қошқар мүйіз». Слои: фон, буква, блик. Светлая, тёмная и прозрачная версии."""
import glob, sys
from shapely.geometry import LineString
from shapely.ops import unary_union
from shapely.affinity import affine_transform
from icons import SQ
def bez(p, n=60):
    out=[]
    for i in range(0,len(p)-1,3):
        a,b,c,d=p[i:i+4]
        for k in range(n+1):
            t=k/n; u=1-t
            out.append(tuple(u**3*a[j]+3*u*u*t*b[j]+3*u*t*t*c[j]+t**3*d[j] for j in (0,1)))
    return out
W=84
def letter(w=W):
    stem=LineString([(360,250),(360,752)]).buffer(w/2+3)
    horn=LineString(bez([(360,566),(470,556),(538,470),(572,366),(604,268),(690,206),(772,240),(852,276),(846,396),(752,398),(724,398),(706,384),(700,362)])).buffer(w/2-2)
    leg=LineString(bez([(478,548),(556,600),(628,676),(690,756)])).buffer(w/2-1)
    tail=LineString([(690,756),(690,850)]).buffer(w/2-1)
    g=unary_union([stem,horn,leg,tail]).buffer(16).buffer(-26).buffer(10)   # мягкие внутренние углы
    x0,y0,x1,y1=g.bounds; s=.86
    return affine_transform(g,[s,0,0,s,512-s*(x0+x1)/2,508-s*(y0+y1)/2])
def path(g):
    f=lambda r:"M"+"L".join(f"{x:.1f} {y:.1f}" for x,y in r.coords[:-1])+"Z"
    return "".join(f(p.exterior)+"".join(f(i) for i in p.interiors) for p in (g.geoms if hasattr(g,"geoms") else [g]))
G=letter(); L=path(G)
def icon(mode):
    bg={"light":("#5fe0f5","#12aede","#0465ad"),"dark":("#17426b","#0b2447","#050f24"),"clear":("#e9eef4","#c3ccd8","#98a4b4")}[mode]
    lt={"light":("#fff6cf","#ffd449","#f7a516"),"dark":("#ffe9a0","#ffc93c","#ee9310"),"clear":("#ffffff","#ffffff","#eef3f8")}[mode]
    sh={"light":"#013a66","dark":"#000814","clear":"#445266"}[mode]
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs><clipPath id="c"><path d="{SQ}"/></clipPath><clipPath id="lc"><path d="{L}" clip-rule="evenodd"/></clipPath>
<linearGradient id="bg" x1=".15" y1="0" x2=".7" y2="1"><stop offset="0" stop-color="{bg[0]}"/><stop offset=".5" stop-color="{bg[1]}"/><stop offset="1" stop-color="{bg[2]}"/></linearGradient>
<linearGradient id="lt" gradientUnits="userSpaceOnUse" x1="380" y1="210" x2="660" y2="830"><stop offset="0" stop-color="{lt[0]}"/><stop offset=".42" stop-color="{lt[1]}"/><stop offset="1" stop-color="{lt[2]}"/></linearGradient>
<radialGradient id="sun" cx=".32" cy="0" r=".85"><stop offset="0" stop-color="#fff" stop-opacity="{.5 if mode!='dark' else .18}"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".7"/><stop offset=".3" stop-color="#fff" stop-opacity=".08"/><stop offset="1" stop-color="#fff" stop-opacity=".28"/></linearGradient>
<filter id="d" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="12" stdDeviation="15" flood-opacity=".3"/></filter>
<filter id="s" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="18" stdDeviation="18" flood-color="{sh}" flood-opacity=".5"/></filter></defs>
<path d="{SQ}" filter="url(#d)"/><g clip-path="url(#c)"><rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#sun)"/>
<path d="{L}" fill="url(#lt)" fill-rule="evenodd" filter="url(#s)"/>
<g clip-path="url(#lc)"><path d="{L}" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="9" transform="translate(0 3)"/><path d="{L}" fill="none" stroke="{lt[2] if mode!='clear' else '#aab6c4'}" stroke-opacity=".55" stroke-width="8" transform="translate(0 -5)"/></g>
<path d="{SQ}" fill="none" stroke="url(#rim)" stroke-width="8"/></g></svg>'''
if __name__=="__main__":
    from playwright.sync_api import sync_playwright
    from PIL import Image
    exe=glob.glob('/opt/pw-browsers/chromium-*/chrome-linux*/chrome')[0]
    with sync_playwright() as p:
        b=p.chromium.launch(executable_path=exe); g=b.new_page(viewport={"width":1024,"height":1024})
        for m in ("light","dark","clear"):
            s=icon(m); open(f"h-{m}.svg","w").write(s)
            g.set_content(f'<style>body{{margin:0}}svg{{width:1024px;height:1024px;display:block}}</style>{s}'); g.screenshot(path=f"h-{m}.png",omit_background=True)
        b.close()
    W_=Image.new("RGB",(1320,640),"#f2f2f4"); W_.paste("#1d1d22",(0,500,1320,640))
    for i,m in enumerate(("light","dark","clear")):
        im=Image.open(f"h-{m}.png").convert("RGBA"); t=im.resize((420,420),Image.LANCZOS); W_.paste(t,(10+i*440,20),t); x=50+i*440
        for z in (128,64,32,16): t=im.resize((z,z),Image.LANCZOS); W_.paste(t,(x,570-z//2),t); x+=z+26
    W_.save("hsheet.png")
