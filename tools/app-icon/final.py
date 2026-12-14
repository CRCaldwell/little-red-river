import sys, random
sys.argv=['x']
exec(open('gen.py').read().split("CONCEPTS={")[0])  # load fish defs only
random.seed(11)
# thinned spots: fewer, slightly larger, kept on back and tail
pts=[(845,-70),(770,-95),(705,-45),(640,-100),(585,-70),(520,-48),(470,-98),(405,-66),(340,-90),(290,-50),(150,-30),(118,22),(172,46),(655,48),(470,58),(760,-40)]
SPOTS="".join(f'<circle cx="{x}" cy="{y}" r="12"/>' for x,y in pts)
W=1024
def dpath(cx,cy,r): return f"M {cx} {cy-r*0.86} L {cx+r} {cy} L {cx} {cy+r*0.86} L {cx-r} {cy} Z"
PAL={"default":dict(red="#B5222F",blue="#1B3E8C",white="#FFFFFF",wave="#BFD3F2"),
     "dark":dict(red="#3A0C10",blue="#13285A",white="#E3E6EE",wave="#8FA6CC")}
def fishsvg(tf,mode="color",fill="#fff"):
    if mode=="mono":
        return (f'<defs><mask id="eyeM" maskUnits="userSpaceOnUse" x="-200" y="-400" width="1400" height="800"><rect x="-200" y="-400" width="1400" height="800" fill="#fff"/><circle cx="905" cy="-18" r="24" fill="#000"/></mask></defs>'
                f'<g transform="{tf}" fill="{fill}"><g mask="url(#eyeM)"><path d="{FISH_BODY}"/>{"".join(f"<path d=\'{d}\'/>" for d in FINS)}</g></g>')
    return fish(tf,uid="F").replace(SPOTS_ORIG,SPOTS)
SPOTS_ORIG=globals()['SPOTS'] if False else None
def layers(w=1024,h=1024,variant="default",k=1.0,dx=0,dy=0):
    """returns (bg, diamond, fish) svg fragments; k scales artwork about center"""
    p=PAL[variant if variant in PAL else "default"]
    cx,cy=w/2,h/2
    g=f'translate({cx+dx} {cy+dy}) scale({k}) translate(-512 -512)'
    bg=f'<rect width="{w}" height="{h}" fill="{p["red"]}"/>'
    R=380; dcy=552
    dia=(f'<g transform="{g}"><defs><clipPath id="inD"><path d="{dpath(512,dcy,R-46)}"/></clipPath></defs>'
         f'<path d="{dpath(512,dcy,R)}" fill="{p["white"]}" stroke="{p["white"]}" stroke-width="40" stroke-linejoin="round"/>'
         f'<path d="{dpath(512,dcy,R-46)}" fill="{p["blue"]}" stroke="{p["blue"]}" stroke-width="30" stroke-linejoin="round"/>'
         f'<g clip-path="url(#inD)"><path d="M 212 {dcy+150} C 332 {dcy+105}, 432 {dcy+185}, 552 {dcy+140} S 732 {dcy+105}, 832 {dcy+150}" fill="none" stroke="{p["wave"]}" stroke-width="26" stroke-linecap="round"/></g></g>')
    tf=f"{g} translate(522 {dcy-70}) rotate(-28) scale(0.82) translate(-470 0)"
    return bg,dia,tf
def compose(w,h,variant="default",k=1.0,parts=("bg","dia","fish"),fishmode="color",dx=0,dy=0):
    bg,dia,tf=layers(w,h,variant,k,dx,dy)
    out=""
    if "bg" in parts: out+=bg
    if "dia" in parts: out+=dia
    if "fish" in parts:
        if fishmode=="color":
            f=fish(tf,uid="F")
            import re
            f=re.sub(r'<g fill="#1E2412">.*?</g>','<g fill="#1E2412">'+SPOTS+'</g>',f,flags=re.S)
            out+=f
        else: out+=fishsvg(tf,"mono",fishmode)
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{out}</svg>'
def mono(w,h,k=1.0,col="#fff",fishcol=None):
    # single-color silhouette: diamond ring + fish (for tinted/clear/android themed)
    bg,dia,tf=layers(w,h,"default",k)
    g=dia[:dia.index('>')+1]
    R=380;dcy=552
    ring=(f'{g}<path d="{dpath(512,dcy,R)}" fill="none" stroke="{col}" stroke-width="40" stroke-linejoin="round" opacity=".55"/>'
          f'<path d="{dpath(512,dcy,R-46)}" fill="{col}" opacity=".22"/></g>')
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{ring}{fishsvg(tf,"mono",fishcol or col)}</svg>'
F={}
F["ios-default"]=compose(W,W)
F["ios-dark"]=compose(W,W,"dark")
F["layer-1-background"]=compose(W,W,parts=("bg",))
F["layer-2-diamond"]=compose(W,W,parts=("dia",))
F["layer-3-trout"]=compose(W,W,parts=("fish",))
F["dark-layer-2-diamond"]=compose(W,W,"dark",parts=("dia",))
F["mono-glyph"]=mono(W,W)
F["watch"]=compose(1088,1088,k=0.96)
# tvOS 1280x768 layers (art scaled into safe zone)
for nm,parts in [("tv-back",("bg",)),("tv-middle",("dia",)),("tv-front",("fish",))]:
    F[nm]=compose(1280,768,k=0.78,parts=parts,dy=-8)
F["tv-composite"]=compose(1280,768,k=0.78,dy=-8)
F["tv-small-400x240"]=compose(400,240,k=0.245,dy=-3)
# Android adaptive: 432x432 (108dp @4x); content inside 66dp safe circle -> k ~ 0.61
F["android-background"]=compose(432,432,parts=("bg",))
F["android-foreground"]=compose(432,432,k=0.36,parts=("dia","fish"))
F["android-monochrome"]=mono(432,432,k=0.36,col="#000")
F["android-full"]=compose(432,432,k=0.36)
for k,v in F.items(): open(f"final/svg/{k}.svg","w").write(v)
# top shelf 2320x720 built separately (text)
bg,dia,tf=layers(2320,720,"default",0.62,dx=-700,dy=-10)
import re
f=fish(tf,uid="F"); f=re.sub(r'<g fill="#1E2412">.*?</g>','<g fill="#1E2412">'+SPOTS+'</g>',f,flags=re.S)
ts=(f'<svg xmlns="http://www.w3.org/2000/svg" width="2320" height="720" viewBox="0 0 2320 720">'
    f'<defs><linearGradient id="ts" x1="0" x2="1"><stop offset="0" stop-color="#B5222F"/><stop offset="1" stop-color="#7E1420"/></linearGradient></defs>'
    f'<rect width="2320" height="720" fill="url(#ts)"/>{dia}{f}'
    f'<text x="1010" y="345" font-family="Helvetica Neue,Helvetica,Arial" font-weight="800" font-size="120" fill="#fff">Arkansas Tailwaters</text>'
    f'<text x="1014" y="440" font-family="Helvetica Neue,Helvetica,Arial" font-weight="500" font-size="56" fill="#F6D5DA">Generation, flows &amp; trout fishing</text></svg>')
open("final/svg/tv-top-shelf-2320x720.svg","w").write(ts)
print(len(F)+1)

bg,dia,tf=layers(1920,720,"default",0.62,dx=-560,dy=-10)
f=fish(tf,uid="F"); f=re.sub(r'<g fill="#1E2412">.*?</g>','<g fill="#1E2412">'+SPOTS+'</g>',f,flags=re.S)
ts=(f'<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="720" viewBox="0 0 1920 720">'
    f'<defs><linearGradient id="ts" x1="0" x2="1"><stop offset="0" stop-color="#B5222F"/><stop offset="1" stop-color="#7E1420"/></linearGradient></defs>'
    f'<rect width="1920" height="720" fill="url(#ts)"/>{dia}{f}'
    f'<text x="820" y="345" font-family="Helvetica Neue,Helvetica,Arial" font-weight="800" font-size="100" fill="#fff">Arkansas Tailwaters</text>'
    f'<text x="824" y="430" font-family="Helvetica Neue,Helvetica,Arial" font-weight="500" font-size="48" fill="#F6D5DA">Generation, flows &amp; trout fishing</text></svg>')
open("final/svg/tv-top-shelf-1920x720.svg","w").write(ts)
