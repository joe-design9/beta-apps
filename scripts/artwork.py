"""Generate original Beta Radar wallpapers. Optional: Pillow and NumPy."""
import math, json, random
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT=Path(__file__).resolve().parents[1]/"RadarBeta"/"Assets.xcassets"
W,H=1080,1520
X,Y=np.meshgrid(np.linspace(0,1,W),np.linspace(0,1,H))
profiles={
    "AtlasAurora":((3,8,24),(12,44,124),(71,226,240),(164,114,252),.69,.29,17),
    "AtlasEmber":((16,6,26),(77,18,85),(246,82,163),(255,169,116),.63,.32,37),
    "AtlasMint":((4,14,24),(7,69,85),(136,244,154),(64,161,247),.68,.29,63),
}
def smooth(a): return np.clip(a,0,1)
for name,(night,far,glow,trace,cx,cy,seed) in profiles.items():
    rng=np.random.default_rng(seed); random.seed(seed)
    color=np.zeros((H,W,3),float)+night
    def add(rgb, weight):
        global color
        color+=weight[:,:,None]*np.array(rgb,dtype=float)
    broad=np.exp(-(((X-cx)*1.7)**2+((Y-cy)*1.7)**2)*4)
    add(far,broad*.86)
    for k in range(10):
        line=.18+.042*k+.13*np.sin(3.9*(X-.27)+k*.08)+.04*np.sin(7*X+k*.15)
        taper=np.exp(-((X-.70)/(.57-.015*k))**2)
        band=np.exp(-((Y-line)/(.045+.004*k))**2)
        add(glow,band*taper*(.024+.013*(10-k)))
        slim=np.exp(-((Y-line+.025)/(.005+.0009*k))**2)
        add(trace,slim*taper*.085)
    dx=(X-cx)*W; dy=(Y-cy)*H
    radius=np.sqrt(dx*dx+dy*dy)
    ring=(1.8*np.exp(-((radius-228)/2.0)**2)+.55*np.exp(-((radius-228)/16)**2))
    edge=(.48+.38*np.clip(dx/228, -.8,1))*np.exp(-((Y-cy)/.27)**2)
    add(glow,ring*edge)
    disc=smooth((228-radius)/2)
    add(far,disc*(.16+.30*np.clip(dy/228,-.5,1)))
    add(trace,.44*np.exp(-((radius-282)/2.2)**2)*(0.58+0.38*np.sin(np.arctan2(dy,dx)*4)))
    add(glow,.22*np.exp(-((radius-347)/1.8)**2))
    noise=rng.normal(0,1.3,(H,W,1)); color+=noise
    color*=np.clip(1.09-.76*np.maximum(0,(Y-.36))-.18*(X-.5)**2,.35,1.2)[:,:,None]
    im=Image.fromarray(np.uint8(np.clip(color,0,255)),"RGB")
    layer=Image.new("RGBA",(W,H)); d=ImageDraw.Draw(layer)
    for i in range(180):
        x,y=random.randrange(W),random.randrange(int(H*.67)); a=random.randint(20,105); s=1 if i%7 else 2
        d.ellipse((x-s,y-s,x+s,y+s),fill=(*glow,a))
    for j in range(6):
        base=(.57+j*.071)*H
        samples=[]
        for x in range(-10,W+20,8):
            u=x/W
            yy=base+(47+8*j)*math.sin(u*math.pi*(2.5+j*.33)+j*.66)+(15+j*3)*math.sin(u*16+j*.83)+(6+j)*math.sin(u*33+j)
            samples.append((x,yy))
        shade=tuple(int(night[i]+(far[i]-night[i])*(.47-.057*j)) for i in range(3))
        d.polygon(samples+[(W,H),(0,H)],fill=(*shade,255))
        d.line(samples,fill=(*glow,130-16*j),width=2 if j<2 else 1)
    im=Image.alpha_composite(im.convert("RGBA"),layer).convert("RGB")
    out=ROOT/(name+".imageset");out.mkdir(parents=True,exist_ok=True)
    im.save(out/"wallpaper.jpg",quality=86,optimize=True)
    (out/"Contents.json").write_text(json.dumps({"images":[{"filename":"wallpaper.jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}},indent=2)+"\n")
