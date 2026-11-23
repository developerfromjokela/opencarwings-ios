from PIL import Image, ImageDraw, ImageFilter, ImageChops
import math, sys
S=4096; F=S/1024
def P(x,y): return (x*F,y*F)
def bez(p0,p1,p2,p3,n=40):
    out=[]
    for i in range(n+1):
        t=i/n; u=1-t
        out.append((u**3*p0[0]+3*u*u*t*p1[0]+3*u*t*t*p2[0]+t**3*p3[0],
                    u**3*p0[1]+3*u*u*t*p1[1]+3*u*t*t*p2[1]+t**3*p3[1]))
    return out
def path(segs):
    pts=[]
    for s in segs: pts+= [P(*q) for q in bez(*s)]
    return pts
# hatchback side profile (faces right), baseline y~640
body=path([
 ((130,598),(126,560),(134,515),(170,488)),      # rear bumper / kamm tail
 ((170,488),(210,455),(260,410),(340,380)),      # hatch
 ((340,380),(420,350),(540,342),(620,352)),      # long roof
 ((620,352),(690,362),(740,400),(790,438)),      # raked windscreen
 ((790,438),(840,452),(890,470),(908,500)),      # low bonnet
 ((908,500),(922,525),(920,575),(896,598)),      # nose
 ((896,598),(700,604),(330,604),(130,598)),      # sill
])
glass=path([
 ((262,452),(300,415),(380,388),(470,380)),
 ((470,380),(580,374),(680,392),(752,440)),
 ((752,440),(560,446),(400,450),(262,452)),
])
def render(mode):
    img=Image.new("RGBA",(S,S),(0,0,0,255))
    if mode!="tinted":
        # graphite radial background
        bg=Image.new("L",(S,S),0); d=ImageDraw.Draw(bg)
        for r in range(int(S*0.75),0,-8):
            v=int(48*(1-r/(S*0.75))**1.6)
            d.ellipse([S/2-r,S*0.42-r,S/2+r,S*0.42+r],fill=v)
        base=(10,11,13) if mode=="light" else (0,0,0)
        col=Image.new("RGBA",(S,S),base+(255,))
        lift=Image.new("RGBA",(S,S),(70,76,88,255))
        img=Image.composite(lift,col,bg)
    # floor glow
    glow=Image.new("L",(S,S),0); gd=ImageDraw.Draw(glow)
    gd.ellipse([P(170,600)[0],P(0,598)[1],P(880,0)[0],P(0,660)[1]],fill=150)
    glow=glow.filter(ImageFilter.GaussianBlur(60*F))
    gcol=(255,255,255) if mode=="tinted" else (120,150,200)
    img=Image.composite(Image.new("RGBA",(S,S),gcol+(255,)),img,glow.point(lambda v:int(v*0.55)))
    # body with vertical silver gradient
    mask=Image.new("L",(S,S),0); ImageDraw.Draw(mask).polygon(body,fill=255)
    grad=Image.new("RGBA",(S,S)); gdr=ImageDraw.Draw(grad)
    top,bot=P(0,340)[1],P(0,620)[1]
    for y in range(int(top),int(bot)+1,4):
        t=(y-top)/(bot-top)
        if mode=="tinted": c=int(255-120*t); rgb=(c,c,c)
        else:
            c=int(236-150*t**1.3); rgb=(c,c+2,c+6)
        gdr.rectangle([0,y,S,y+4],fill=rgb+(255,))
    img=Image.composite(grad,img,mask)
    # dark glass
    gm=Image.new("L",(S,S),0); ImageDraw.Draw(gm).polygon(glass,fill=255)
    img=Image.composite(Image.new("RGBA",(S,S),(18,20,26,255)),img,gm)
    # wheels
    d=ImageDraw.Draw(img)
    for cx in (282,752):
        r=74*F; x,y=P(cx,600)
        d.ellipse([x-r-14*F,y-r-14*F,x+r+14*F,y+r+14*F],fill=(0,0,0,255))
        d.ellipse([x-r,y-r,x+r,y+r],fill=(28,30,34,255))
        ri=40*F; rim=(150,155,165,255) if mode!="tinted" else (170,170,170,255)
        d.ellipse([x-ri,y-ri,x+ri,y+ri],outline=rim,width=int(7*F))
    # light streak along the shoulder line + headlight
    streak=Image.new("L",(S,S),0); sd=ImageDraw.Draw(streak)
    line=[P(*q) for q in bez((180,492),(420,474),(700,472),(900,500))]
    sd.line(line,fill=255,width=int(5*F))
    sd.ellipse([P(878,490)[0],P(0,490)[1],P(912,0)[0],P(0,508)[1]],fill=255)
    halo=streak.filter(ImageFilter.GaussianBlur(14*F))
    lc=(255,255,255) if mode=="tinted" else (90,170,255)
    img=Image.composite(Image.new("RGBA",(S,S),lc+(255,)),img,ImageChops.add(halo,streak))
    return img.convert("RGB").resize((1024,1024),Image.LANCZOS)
out=sys.argv[1]
for m,n in [("light","AppIcon.png"),("dark","AppIcon-dark.png"),("tinted","AppIcon-tinted.png")]:
    im=render(m)
    if m=="tinted": im=im.convert("L").convert("RGB")
    im.save(f"{out}/{n}")
print("ok")
