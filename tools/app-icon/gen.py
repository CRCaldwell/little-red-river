import math, random, os
random.seed(7)
FISH_BODY = ("M 1000 10 C 965 -68, 845 -122, 680 -128 C 520 -134, 330 -95, 205 -38 "
             "L 40 -128 Q 95 0, 40 128 L 205 38 C 330 104, 520 138, 680 134 C 845 128, 965 84, 1000 10 Z")
FINS = ["M 575 -128 L 505 -222 Q 610 -214 665 -131 Z",
        "M 310 -86 Q 290 -128 250 -114 Q 262 -88 282 -76 Z",
        "M 500 131 L 445 200 Q 520 194 560 133 Z",
        "M 340 100 L 290 168 Q 355 164 395 110 Z"]
PECT = "M 815 75 L 735 158 Q 805 150 850 85 Z"
STRIPE = "M 975 8 C 820 -28, 470 -26, 205 -4 L 205 8 C 470 46, 820 52, 975 8 Z"
def spots(n=26):
    pts=[]
    while len(pts)<n:
        x=random.uniform(60,880); y=random.uniform(-125,40)
        # inside body roughly above midline
        top = -128 if x>300 else -38-(205-x)*0.55 if x<205 else -38-(x-205)*0.6
        if x<205: lim=abs(y)<(38+(205-x)*0.55)-10
        else: lim = y> -120+abs(x-650)*0.12 and y< 30
        if lim: pts.append((x,y))
    return "".join(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{random.uniform(7,11):.0f}"/>' for x,y in pts)
SPOTS = spots()
def fish(tf, mode="color", fill="#fff", uid="f"):
    if mode=="flat":
        return f'<g transform="{tf}" fill="{fill}"><path d="{FISH_BODY}"/>{"".join(f"<path d=\'{d}\'/>" for d in FINS)}<circle cx="905" cy="-18" r="20" fill="BG"/></g>'
    return f'''<g transform="{tf}">
 <defs><linearGradient id="{uid}g" gradientUnits="userSpaceOnUse" x1="0" y1="-135" x2="0" y2="135">
  <stop offset="0" stop-color="#5E6B2E"/><stop offset=".38" stop-color="#9AA35A"/>
  <stop offset=".55" stop-color="#E7E2CF"/><stop offset="1" stop-color="#F7F4EA"/></linearGradient>
  <clipPath id="{uid}c"><path d="{FISH_BODY}"/></clipPath></defs>
 <g fill="#7C843F">{"".join(f"<path d='{d}'/>" for d in FINS)}</g>
 <path d="{FISH_BODY}" fill="url(#{uid}g)"/>
 <g clip-path="url(#{uid}c)"><path d="{STRIPE}" fill="#E0566F" opacity=".92" transform="scale(1,1.6)"/>
   <g fill="#1E2412">{SPOTS}</g></g>
 <path d="{PECT}" fill="#B9B27A"/>
 <path d="M 805 -62 Q 772 18 808 98" fill="none" stroke="#5E6430" stroke-width="7" stroke-linecap="round"/>
 <circle cx="905" cy="-18" r="21" fill="#1A1A12"/><circle cx="911" cy="-24" r="6" fill="#fff"/>
</g>'''
def svg(w,h,body,defs=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}"><defs>{defs}</defs>{body}</svg>'

C={}
# 1 Leaping Rainbow
def leap(w=1024,h=1024,variant="default"):
    cx=w/2
    bg={"default":("#F39A4A","#7A2E4A"),"dark":("#3A1B2A","#0D0609")}[variant if variant!="tinted" else "dark"]
    d=f'<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></linearGradient>'
    wave="#FFE7C2" if variant=="default" else "#B98A86"
    b=f'<rect width="{w}" height="{h}" fill="url(#bg)"/>'
    by=h*0.70
    b+=f'<path d="M {cx-430} {by+40} C {cx-250} {by-30}, {cx-120} {by+70}, {cx} {by+20} S {cx+260} {by-40}, {cx+430} {by+30}" fill="none" stroke="{wave}" stroke-width="34" stroke-linecap="round"/>'
    b+=f'<path d="M {cx-330} {by+140} C {cx-170} {by+90}, {cx-60} {by+170}, {cx+70} {by+125} S {cx+250} {by+90}, {cx+340} {by+135}" fill="none" stroke="{wave}" stroke-width="26" stroke-linecap="round" opacity=".55"/>'
    for (dx,dy,r) in [(-300,-40,16),(-345,-95,11),(-262,-120,9),(250,-55,14),(300,-115,10)]:
        b+=f'<circle cx="{cx+dx}" cy="{by+dy}" r="{r}" fill="{wave}"/>'
    s=0.88
    tf=f"translate({cx-400*s*0.98} {h*0.53}) rotate(-24) scale({s})"
    tf=f"translate({cx} {h*0.45}) rotate(-24) scale({s}) translate(-500 0)"
    if variant=="tinted":
        b=b.replace(wave,"#9a9a9a")
        b+=fish(tf,"flat","#E8E8E8").replace("BG","#111")
    else: b+=fish(tf,uid="a")
    return svg(w,h,b,d)
# 2 Rise to the fly
def rise(w=1024,h=1024,variant="default"):
    cx=w/2
    bg=("#3B4A4F","#151B1D") if variant=="default" else ("#1E2527","#060809")
    d=f'<radialGradient id="bg" cx=".5" cy=".25" r=".9"><stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></radialGradient>'
    b=f'<rect width="{w}" height="{h}" fill="url(#bg)"/>'
    ry=h*0.2
    ring="#E9F1D8" if variant!="tinted" else "#aaa"
    b+=f'<ellipse cx="{cx}" cy="{ry}" rx="330" ry="66" fill="none" stroke="{ring}" stroke-width="22" opacity=".45"/>'
    b+=f'<ellipse cx="{cx}" cy="{ry}" rx="205" ry="40" fill="none" stroke="{ring}" stroke-width="26" opacity=".85"/>'
    # fly: wing + body on the surface
    fc="#F2A33A" if variant!="tinted" else "#ddd"
    b+=f'<g transform="translate({cx-20} {ry-8})"><path d="M -60 0 Q 0 -18 70 0 Q 0 14 -60 0 Z" fill="{fc}"/>'
    b+=f'<path d="M 10 -4 C -10 -110, 70 -130, 60 -4 Z" fill="#F7F1E1" opacity=".95"/><path d="M 30 -4 C 30 -95, 100 -100, 75 -4 Z" fill="#D9D2BF"/></g>'
    s=0.74
    tf=f"translate({cx+105} {h*0.99}) rotate(-100) scale({s}) translate(-20 0)"
    if variant=="tinted": b+=fish(tf,"flat","#E8E8E8").replace("BG","#111")
    else: b+=fish(tf,uid="r")
    return svg(w,h,b,d)
# 3 Arkansas diamond
def diamond(w=1024,h=1024,variant="default"):
    cx,cy=w/2,h/2
    red={"default":"#B5222F","dark":"#3A0C10","tinted":"#111"}[variant]
    blue={"default":"#1B3E8C","dark":"#16306B","tinted":"#2a2a2a"}[variant]
    white={"default":"#FFFFFF","dark":"#E9ECF5","tinted":"#cfcfcf"}[variant]
    b=f'<rect width="{w}" height="{h}" fill="{red}"/>'
    R=430
    def dia(r): return f"M {cx} {cy-r*0.86} L {cx+r} {cy} L {cx} {cy+r*0.86} L {cx-r} {cy} Z"
    b+=f'<path d="{dia(R)}" fill="{white}" stroke="{white}" stroke-width="40" stroke-linejoin="round"/>'
    b+=f'<path d="{dia(R-46)}" fill="{blue}" stroke="{blue}" stroke-width="30" stroke-linejoin="round"/>'
    s=0.62
    tf=f"translate({cx} {cy+6}) rotate(-8) scale({s}) translate(-520 0)"
    b+=fish(tf,"flat",white).replace("BG",blue)
    if variant!="tinted":
        b+=f'<g transform="{tf}"><clipPath id="dc"><path d="{FISH_BODY}"/></clipPath><path d="{STRIPE}" fill="#E8566C" clip-path="url(#dc)" transform="scale(1,1.35)"/></g>'
    return svg(w,h,b)
# 4 Dry fly
def fly(w=1024,h=1024,variant="default"):
    cx,cy=w/2,h/2
    bg=("#E07A2E","#A8461C") if variant=="default" else ("#2A1A12","#0B0705")
    d=f'<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></linearGradient>'
    b=f'<rect width="{w}" height="{h}" fill="url(#bg)"/>'
    t = variant=="tinted"
    hook = "#C9CED3" if not t else "#999"
    wing="#F4EBD5" if not t else "#eee"; wing2="#D8CDB2" if not t else "#bbb"
    hackle="#5A2E14" if not t else "#ccc"; body="#3F5E2A" if not t else "#ddd"
    g=f'<g transform="translate({cx-30} {cy+40})">'
    # hook: shank, bend, point
    g+=f'<path d="M 230 -10 L -150 -10 C -300 -10, -300 230, -130 230 C -40 230, 0 180, 10 120" fill="none" stroke="{hook}" stroke-width="34" stroke-linecap="round"/>'
    g+=f'<path d="M 10 120 L 52 160 L 26 92 Z" fill="{hook}"/>'
    g+=f'<circle cx="262" cy="-10" r="36" fill="none" stroke="{hook}" stroke-width="22"/>'
    # tail
    g+=f'<path d="M -140 -18 L -330 -90 L -320 -60 L -140 -2 Z" fill="{wing2}"/>'
    # body
    g+=f'<path d="M -150 -10 C -100 -52, 60 -62, 120 -38 L 120 18 C 60 40, -100 32, -150 -10 Z" fill="{body}"/>'
    # wings upright
    g+=f'<path d="M 120 -30 C 40 -230, 90 -330, 170 -330 C 220 -260, 190 -120, 150 -30 Z" fill="{wing}"/>'
    g+=f'<path d="M 150 -30 C 170 -200, 250 -300, 310 -290 C 320 -200, 250 -100, 175 -30 Z" fill="{wing2}"/>'
    # hackle collar: spiky wheel
    spikes=[]
    for i in range(18):
        a=math.radians(i*20+10)
        r1,r2=40,128
        x1,y1=150+r1*math.cos(a),-10+r1*math.sin(a)*1.0
        x2,y2=150+r2*math.cos(a),-10+r2*math.sin(a)
        spikes.append(f'<line x1="{x1:.0f}" y1="{y1:.0f}" x2="{x2:.0f}" y2="{y2:.0f}"/>')
    g+=f'<g stroke="{hackle}" stroke-width="18" stroke-linecap="round">{"".join(spikes)}</g><circle cx="150" cy="-10" r="52" fill="{hackle}"/>'
    g+='</g>'
    b+=g
    return svg(w,h,b,d)
CONCEPTS={"1-leaping-rainbow":leap,"2-rise-to-the-fly":rise,"3-arkansas-diamond":diamond,"4-dry-fly":fly}
for k,f in CONCEPTS.items():
    for v in ["default","dark","tinted"]:
        open(f"svg/{k}-{v}.svg","w").write(f(variant=v))
    open(f"svg/{k}-tv.svg","w").write(f(1280,768))
print("ok")

# Android adaptive foreground: same art, mark shrunk into 66/108 safe zone (background extends)
def android(f):
    s=f(variant="default")
    import re
    # wrap everything after first background rect into a scaled group
    i=s.index('/>', s.index('<rect'))+2
    j=s.rindex('</svg>')
    k=0.74
    return s[:i]+f'<g transform="translate({512*(1-k)} {512*(1-k)}) scale({k})">'+s[i:j]+'</g></svg>'
for k,f in CONCEPTS.items():
    open(f"svg/{k}-android.svg","w").write(android(f))

def tv(f):
    s=f(variant="default")
    i=s.index('/>', s.index('<rect'))+2; j=s.rindex('</svg>')
    k=0.72
    body=s[i:j]
    bgrect=s[s.index('<rect'):i].replace('width="1024" height="1024"','width="1280" height="768"')
    head=s[:s.index('<rect')].replace('width="1024" height="1024" viewBox="0 0 1024 1024"','width="1280" height="768" viewBox="0 0 1280 768"')
    return head+bgrect+f'<g transform="translate({640-512*k} {384-512*k}) scale({k})">'+body+'</g></svg>'
for k,f in CONCEPTS.items():
    open(f"svg/{k}-tv.svg","w").write(tv(f))

# ---------- Hybrids: rainbow trout + diamond ----------
def dpath(cx,cy,r): return f"M {cx} {cy-r*0.86} L {cx+r} {cy} L {cx} {cy+r*0.86} L {cx-r} {cy} Z"
def hybrid(style):
    def f(w=1024,h=1024,variant="default"):
        cx,cy=w/2,h/2; t=variant=="tinted"; dk=variant=="dark"
        defs=""
        if style in ("flag","breakout"):
            red={"default":"#B5222F","dark":"#3A0C10","tinted":"#111"}[variant]
            blue={"default":"#1B3E8C","dark":"#13285A","tinted":"#2a2a2a"}[variant]
            white={"default":"#FFFFFF","dark":"#E3E6EE","tinted":"#bdbdbd"}[variant]
            b=f'<rect width="{w}" height="{h}" fill="{red}"/>'
            R=410 if style=="flag" else 380
            dcy=cy+(0 if style=="flag" else 40)
            b+=f'<path d="{dpath(cx,dcy,R)}" fill="{white}" stroke="{white}" stroke-width="40" stroke-linejoin="round"/>'
            b+=f'<path d="{dpath(cx,dcy,R-46)}" fill="{blue}" stroke="{blue}" stroke-width="30" stroke-linejoin="round"/>'
            wave="#BFD3F2" if not t else "#777"
            defs+=f'<clipPath id="inD"><path d="{dpath(cx,dcy,R-46)}"/></clipPath>'
            b+=f'<g clip-path="url(#inD)" fill="none" stroke="{wave}" stroke-linecap="round" opacity=".9"><path d="M {cx-300} {dcy+175} C {cx-180} {dcy+130}, {cx-80} {dcy+210}, {cx+40} {dcy+165} S {cx+220} {dcy+130}, {cx+320} {dcy+175}" stroke-width="26"/></g>'
            if style=="flag":
                s=0.57; tf=f"translate({cx-5} {dcy-20}) rotate(-20) scale({s}) translate(-500 0)"
            else:
                s=0.82; tf=f"translate({cx+10} {dcy-70}) rotate(-28) scale({s}) translate(-470 0)"
        else:  # dawn: less flag-like
            bg={"default":("#F39A4A","#7A2E4A"),"dark":("#3A1B2A","#0D0609"),"tinted":("#1a1a1a","#050505")}[variant]
            defs+=f'<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></linearGradient>'
            line={"default":"#FFE7C2","dark":"#C9A48F","tinted":"#aaa"}[variant]
            b=f'<rect width="{w}" height="{h}" fill="url(#bg)"/>'
            R=400; dcy=cy+30
            inner={"default":"#4A1D36","dark":"#1E0C16","tinted":"#000"}[variant]
            b+=f'<path d="{dpath(cx,dcy,R)}" fill="{inner}" stroke="{line}" stroke-width="40" stroke-linejoin="round"/>'
            b+=f'<path d="M {cx-200} {dcy+175} C {cx-120} {dcy+140}, {cx-50} {dcy+200}, {cx+30} {dcy+165} S {cx+150} {dcy+140}, {cx+210} {dcy+170}" fill="none" stroke="{line}" stroke-width="26" stroke-linecap="round" opacity=".75"/>'
            s=0.80; tf=f"translate({cx+10} {dcy-60}) rotate(-26) scale({s}) translate(-480 0)"
        if t: b+=fish(tf,"flat","#E8E8E8").replace("BG","#111")
        else: b+=fish(tf,uid="h"+style)
        return svg(w,h,b,defs)
    return f
H={"5-diamond-rainbow":hybrid("flag"),"6-diamond-breakout":hybrid("breakout"),"7-dawn-diamond":hybrid("dawn")}
for k,f in H.items():
    for v in ["default","dark","tinted"]:
        open(f"svg/{k}-{v}.svg","w").write(f(variant=v))
    open(f"svg/{k}-tv.svg","w").write(tv(f)); open(f"svg/{k}-android.svg","w").write(android(f))
