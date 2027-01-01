"""Pack European alpine areas from the three daily OpenSkiData GeoJSON exports.
Keep existing French plans and their IGN profiles intact. Usage: python3
Tools/build_ski_europe.py CACHE, then python3 Tools/build_europe_dem.py CACHE.
"""
import gzip
import json
import math
import os
import struct
import sys
import zlib
from pathlib import Path
from build_pistes import lines, simplify, OUTPUT

CACHE = Path(sys.argv[1])
EU = set("AD AL AT BA BE BG BY CH CY CZ DE DK EE ES FI FO GB GR HR HU IE IS IT LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS SE SI SK SM UA XK".split())

def read(name):
    path = CACHE / (name+".geojson.gz")
    with path.open('rb') as f:
        compressed = f.read(2) == b'\x1f\x8b'
    with (gzip.open if compressed else open)(path,'rt',encoding='utf8') as f:
        for line in f:
            if line.lstrip().startswith(('{"geometry"', '{"type": "Feature"')):
                yield json.loads(line.strip().rstrip(','))
        assert line.strip().endswith(']}'), name

def export():
    old = json.loads((OUTPUT/'resorts-index.json').read_text())['resorts']
    french = {r['id'] for r in old}
    areas = {}
    for feature in read('ski_areas'):
        p = feature['properties']
        if 'downhill' not in (p.get('activities') or []) or p.get('status')!='operating' or not p.get('name'):
            continue
        places = p.get('places') or []
        codes = [q.get('iso3166_1Alpha2') for q in places]
        # Include the European portions of transcontinental countries.
        x,y = (p.get('viewportHint') or {}).get('center') or (180,0)
        if -25 < x < 60 and y > 42 and ('RU' in codes or 'TR' in codes and x < 29):
            codes = ['RU' if 'RU' in codes else 'TR']
        code = next((c for c in codes if c in EU or c in ['RU','TR'] and x<60 and y>42),None)
        if not code or p['id'][:16] in french: continue
        if 'FR' in codes and any(r['name']==p['name'] and r['minLon']-.15<x<r['maxLon']+.15 and r['minLat']-.15<y<r['maxLat']+.15 for r in old):continue
        region = (places[0].get('localized') or {}).get('en',{}).get('region') or ''
        areas[p['id']]=dict(name=p['name'],country=code,region=region,runs=[],lifts=[],km=0)
    for kind in ['runs','lifts']:
        for f in read(kind):
            p=f['properties']
            if p.get('status') not in ('operating',None):continue
            if kind=='runs' and 'downhill' not in (p.get('uses') or []):continue
            targets = {a['properties']['id'] for a in p.get('skiAreas') or []} & areas.keys()
            if not targets:continue
            for line in lines(f['geometry']):
                if len(line)<2:continue
                points = simplify(line,1.8)
                c = [round(v,5) for pt in points for v in (pt[1],pt[0])]
                if len(set(zip(c[::2],c[1::2]))) < 2:continue
                item = dict(n=str(p.get('name') or p.get('ref') or ''),c=c)
                length=0
                if kind=='runs':
                    item['d']=p.get('difficulty') or ''
                    item['z']=[round(pt[2]*10) if len(pt)>2 and pt[2]!=None and -200<pt[2]<5000 else None for pt in points]
                    if line[0][:2]!=line[-1][:2]:
                        scale=111320*math.cos(math.radians(line[0][1]))
                        length=sum(math.hypot((a[0]-b[0])*scale,(a[1]-b[1])*110540) for a,b in zip(line,line[1:]))
                else:item['t']=p.get('liftType') or ''
                for target in targets:
                    areas[target][kind].append(item)
                    areas[target]['km']+=length/1000
    index=[]
    dst=OUTPUT.parent/'europe.bin'
    with (CACHE/'europe.bin').open('wb') as out:
        out.write(b'EU01')
        for key,a in sorted(areas.items(),key=lambda kv:-kv[1]['km']):
            runs=a['runs']
            if not runs:continue
            ys=[v for r in runs for v in r['c'][::2]]
            xs=[v for r in runs for v in r['c'][1::2]]
            buf=json.dumps(dict(runs=runs,lifts=a['lifts']),ensure_ascii=False,separators=(',',':')).encode()
            data=zlib.compress(buf,9)[2:-4]
            index.append(dict(id=key[:16],name=a['name'],country=a['country'],region=a['region'],runCount=len(runs),liftCount=len(a['lifts']),minLat=min(ys),maxLat=max(ys),minLon=min(xs),maxLon=max(xs),offset=out.tell(),size=len(data),rawSize=len(buf),km=round(a['km'],1)))
            out.write(data)
    assert len(index)>500 and len({r['id'] for r in index})==len(index)
    dst.write_bytes((CACHE/'europe.bin').read_bytes())
    (OUTPUT.parent/'europe-index.json').write_text(json.dumps(index,ensure_ascii=False,separators=(',',':'))+'\n')
    print(len(index),sum(a['runCount'] for a in index),len({r['country'] for r in index}),dst.stat().st_size)

if __name__=='__main__':export()
