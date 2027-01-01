"""IGN RGE ALTI + masque forêt 2021–2023. Python 3, numpy, Pillow.
Only public resort geometries. Pass a cache directory as first argument.
"""
import io
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
import time
import zlib
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1] / "Skiomigo"
IDS = "a6e33a705cdc20bf 91c44085267ba327 68b126bc3175516c f5fcc0e543cfb0e4 775634f8f5f5b072".split()
CACHE = Path(sys.argv[1])
CACHE.mkdir(exist_ok=True, parents=True)
URL = "https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile&STYLE=normal&"


def tile(key):
    z,x,y = key
    path = CACHE / f"tile-{z}-{x}-{y}"
    if z == 14:
        layer = "LAYER=IGNF_MASQUE-FORET.2021-2023&FORMAT=image%2Fpng&TILEMATRIXSET=PM_6_16"
    else:
        layer = "LAYER=ELEVATION.ELEVATIONGRIDCOVERAGE.HIGHRES&FORMAT=image%2Fx-bil%3Bbits%3D32&TILEMATRIXSET=WGS84G_6_14"
    url = URL + layer + f"&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}"
    if not path.exists():
        time.sleep(0.35)
        data = subprocess.check_output(["curl","-fsS","--retry","4","-m","35",url])
        path.write_bytes(data)
    raw = path.read_bytes()
    if z == 14:
        mask = np.array(Image.open(io.BytesIO(raw)).convert("RGBA"))[:,:,3] > 127
        data = np.packbits(mask).tobytes()
    else:
        a = np.frombuffer(zlib.decompress(raw), dtype="<f4").reshape(256,256)
        a = np.where((a > 0) & (a < 4900),np.round(a*2),0).astype("<i2")
        if z == 13:
            mask = np.zeros((16,16),dtype=bool)
            for i,j in blocks[key]:
                mask[i,j] = True
            a[~mask.repeat(16,0).repeat(16,1)] = 0
        data = np.diff(a,axis=1,prepend=np.zeros((256,1), dtype="<i2")).astype("<i2").tobytes()
    return zlib.compress(data,9)[2:-4]


blocks = {}
for identifier in IDS:
    obj = json.loads((ROOT / "Pistes" / f"resort-{identifier}.json").read_text())
    for line in obj["runs"]:
        c = line["c"]
        for lat,lon in zip(c[::2],c[1::2]):
            xx = (lon+180)*16384/360
            yy = (90-lat)*8192/180
            my = (1-math.asinh(math.tan(math.radians(lat)))/math.pi)*8192
            for i in range(-1,2):
                for j in range(-1,2):
                    blocks.setdefault((10,int(xx/8)+i,int(yy/8)+j), set())
                    blocks.setdefault((14,int(xx+i*0.09),int(my+j*0.09)),set())
            for i in range(int(yy*16)-2,int(yy*16)+3):
                for j in range(int(xx*16)-2,int(xx*16)+3):
                    blocks.setdefault((13,j//16,i//16),set()).add((i%16,j%16))
keys = sorted(blocks)
print(len(keys), "tiles", flush=True)
with ThreadPoolExecutor(4) as pool, (CACHE / "mountains.bin").open("wb") as out:
    out.write(b"SKI1")
    for n,(key,data) in enumerate(zip(keys,pool.map(tile,keys))):
        out.write(struct.pack("<HHHI", *key,len(data)))
        out.write(data)
        if n%25 == 0:
            print(n, key, out.tell(), flush=True)
(ROOT / "mountains.bin").write_bytes((CACHE / "mountains.bin").read_bytes())
