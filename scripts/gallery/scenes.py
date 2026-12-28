"""Deterministic, original test patterns for the simulator and Web reference."""
from pathlib import Path
import math, random, struct, sys, zlib

def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

def scene(n, w, h):
    rng = random.Random(n)
    hues = [(88,154,213),(230,87,73),(247,169,78),(69,177,175),(183,80,96),
            (160,126,207),(215,162,99),(99,127,180),(146,183,127),(214,100,55)]
    r,g,b = hues[(n-1)%len(hues)]
    x0 = (.51 if n==3 else rng.uniform(.26,.74))*w
    y0 = h * (.36 if n==3 else rng.uniform(.23,.46))
    radius = min(w,h)*(.20 if n==3 else rng.uniform(.12,.25))
    layers = []
    for k in range(6):
        angle = rng.random()*math.pi
        ridges = []
        for i in range(w):
            x = i/h
            ridges.append(h*(.47+.082*k+.081*math.sin(angle*4+x*4)+.03*math.cos(17*x+angle)+.008*math.sin(x*42+angle)+.003*rng.random()))
        layers.append(ridges)
    buf = bytearray()
    for j in range(h):
        buf.append(0)
        for i in range(w):
            dx,dy = i-x0,j-y0
            d = math.hypot(dx,dy)/radius
            grain = rng.randrange(-4,5)
            level = .24 + 1.24*j/h + .35*math.exp(-max(0,d-1))
            a,c,e = r*level,g*level,b*level
            if d < 1:
                a,c,e = 255,244,202
            elif j<h*.36 and rng.random()<.0015:
                a,c,e = 245,229,192
            for k, ridge in enumerate(layers):
                if j > ridge[i]:
                    l=(6-k)*.136 - min(.11,(j-ridge[i])/(h*.9))
                    a,c,e=10+r*l,9+g*l*.81,20+b*l*.85
            for v in (a,c,e):
                buf.append(max(0,min(255,round(v)+grain)))
    image = b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))
    image += chunk(b'IDAT',zlib.compress(bytes(buf),5))+chunk(b'IEND',b'')
    (out/f"scene{n}.png").write_bytes(image)

out=Path(sys.argv[1])
out.mkdir(exist_ok=True, parents=True)
for number in range(1,23):
    scene(number, 640 if number==3 else 192, 760 if number==3 else 288)
scene(23, 960, 540)
