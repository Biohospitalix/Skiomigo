"""After both map exports: python3 Tools/build_lift_facts.py CACHE (include cairn-2026.xlsx in CACHE)
Input: OpenSkiData lifts.geojson.gz. Output: offline ODbL supplement.
Match by type and both mapped endpoints, never by name alone.
"""
import json
import re
import sys
import zlib
from collections import Counter
from build_ski_europe import read, OUTPUT
from build_pistes import lines

def key(kind, c):
    return ':'.join([kind] + [str(round(round(v, 5)*100000)) for v in c[:2]+c[-2:]])

def plans():
    for path in sorted(OUTPUT.glob('resort-*.json')):
        yield json.loads(path.read_text())
    with (OUTPUT.parent/'europe.bin').open('rb') as f:
        for area in json.loads((OUTPUT.parent/'europe-index.json').read_text()):
            f.seek(area['offset'])
            yield json.loads(zlib.decompress(f.read(area['size']), -15))

def facts(p, line):
    d = {k:p[k] for k in ('occupancy','capacity','duration','operator','refFRCAIRN','detachable',
                           'heating','bubble') if p.get(k)}
    # Ignore implausible units and apparent confusion between seats and hourly flow.
    limit = {'chair_lift': 8, 'platter': 1, 't-bar': 2, 'j-bar': 1, 'drag_lift': 2}.get(p['liftType'], 250)
    for field, maximum in [('occupancy',limit), ('duration',3600), ('capacity',10000)]:
        if field in d:
            if not 0 < d[field] <= maximum: del d[field]
            else: d[field] = round(d[field])
    if p.get('detachable') is False:
        d['detachable'] = False
    if re.match(r'^\d{4}\b', str(p.get('startDate'))):
        d['start'] = str(p['startDate'])[:4]
    if all(len(pt)>2 and pt[2] is not None and -200 < pt[2] < 5000 for pt in (line[0],line[-1])):
        d['ends'] = sorted([round(line[0][2]),round(line[-1][2])])
    for src in p.get('sources') or []:
        if src['type']=='openstreetmap' and re.fullmatch('way/[0-9]+',src['id']):
            way = int(src['id'][4:])
            d['way'] = way
            if way == 762971602:
                d.update(maker='Bartholet', start='2020', detachable=True, occupancy=6,
                         vehicles=64, length=1234, rise=198, flow='2 400 / 3 000',
                         source='https://www.bartholet.swiss/fr/reference/telesiege-6-places-gaston-express-au-corbier-france/')
            break
    return d

def export():
    keys = [key(l['t'],l['c']) for plan in plans() for l in plan['lifts']]
    wanted = set(keys)
    result = {}
    for feature in read('lifts'):
        p = feature['properties']
        if p.get('status') not in ('operating',None): continue
        for line in lines(feature['geometry']):
            if len(line)<2: continue
            k = key(p.get('liftType') or '', [*line[0][1::-1], *line[-1][1::-1]])
            if k not in wanted: continue
            item = facts(p,line)
            if result.setdefault(k,item) != item: result[k] = None
    result = {k:v for k,v in result.items() if v}
    from french_lifts import enrich
    enrich(result, OUTPUT, key)
    # Constructeurs notés dans OpenStreetMap (balise manufacturer), par identifiant.
    from pathlib import Path
    makers = json.loads(Path(__file__).with_name('lift-makers.json').read_text())
    for item in result.values():
        if str(item.get('way')) in makers: item.setdefault('maker',makers[str(item['way'])])
    print(len(keys), 'map entries,', len(wanted), 'distinct keys,',len(result),'matched')
    print(Counter(k for v in result.values() for k in v))
    if len(result)<.95*len(wanted): sys.exit('Check map and source versions')
    (OUTPUT.parent/'lift-facts.json').write_text(json.dumps(result,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n')

if __name__ == '__main__': export()
