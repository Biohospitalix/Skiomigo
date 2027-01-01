"""Offline Mapzen Terrain Tiles, Terrarium. Pass the Europe cache directory."""
import io, json, math, sys, struct, subprocess, time, zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]/'Skiomigo'
cache=Path(sys.argv[1])/'dem'
cache.mkdir(exist_ok=True,parents=True)
areas=json.loads((ROOT/'europe-index.json').read_text())
fr=json.loads((ROOT/'Pistes'/'resorts-index.json').read_text())['resorts']
areas+=sorted(fr,key=lambda a:-a['runCount'])
blocks={}
for r in areas:
    lon=(r['minLon']+r['maxLon'])/2
    lat=(r['minLat']+r['maxLat'])/2
    scale=111320*math.cos(math.radians(lat))
    for zoom,margin in [(9,10600),(11,1700),(12,850)]:
        if zoom==12 and r['runCount']<110:continue
        if zoom==11 and r['runCount']<10:continue
        n=16<<zoom
        def row(y):return int((1-math.asinh(math.tan(math.radians(y)))/math.pi)*n/2)
        def col(x):return int((x+180)*n/360)
        for x in range(col(r['minLon']-margin/scale),col(r['maxLon']+margin/scale)+1):
            for y in range(row(r['maxLat']+margin/110540),row(r['minLat']-margin/110540)+1):
                blocks.setdefault((zoom,x//16,y//16),set()).add((x%16,y%16))
print({z:sum(k[0]==z for k in blocks) for z in (9,11,12)},flush=True)
if '--count' in sys.argv:sys.exit()

def fetch(key):
    z,x,y=key
    dst=cache/f'{z}-{x}-{y}.png'
    if not dst.exists():
        url=f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png'
        p=subprocess.run(['curl','-fsS','--max-time','20','--retry','2',url],stdout=subprocess.PIPE)
        if p.returncode:return None
        dst.write_bytes(p.stdout)
    pixels=np.array(Image.open(dst).convert('RGB')).astype(np.int32)
    a=pixels[:,:,0]*256+pixels[:,:,1]-32768
    mask=np.zeros((16,16),bool)
    for i,j in blocks[key]:mask[j,i]=True
    a=np.where(mask.repeat(16,0).repeat(16,1),np.clip(a,1,7000),0).astype('<i2')
    raw=np.diff(a,axis=1,prepend=np.zeros((256,1),dtype='<i2')).astype('<i2').tobytes()
    return zlib.compress(raw,6)[2:-4]
keys=list(blocks)
missing=[]
with (cache/'europe-dem.bin').open('wb') as out, ThreadPoolExecutor(8) as pool:
    out.write(b'SKI1')
    for i,(k,data) in enumerate(zip(keys,pool.map(fetch,keys))):
        if data:
            out.write(struct.pack('<HHHI',*k,len(data)))
            out.write(data)
        else:missing.append(k)
        if i%100==0:print(i,len(keys),out.tell(),len(missing),flush=True)
print('Missing:',missing,flush=True)
if not missing:(ROOT/'europe-dem.bin').write_bytes((cache/'europe-dem.bin').read_bytes())
