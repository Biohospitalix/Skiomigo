"""Join the STRMTG public CAIRN export to the French plans. See docs/REMONTÉES.md."""
import json
import math
import re
import sys
import unicodedata
from collections import defaultdict
from difflib import SequenceMatcher
from pathlib import Path

TYPES = {
    'chair_lift': 'TSF TSD', 'gondola': 'TCD TCP DMD TBD', 'mixed_lift': 'TSCD',
    'cable_car': 'TBV TBP TMV TBA DMV TPM TBD', 'magic_carpet': 'TRSM',
    'rope_tow': 'RAC RCOB RCAB', 'funicular': 'FUN', 'railway': 'CFC',
    't-bar': 'RAE RDP RFP', 'j-bar': 'RAE RDP RFP',
    'platter': 'RDP RAE RFP', 'drag_lift': 'RDP RAE RFP RAC RCOB RCAB'
}

def normal(name):
    words = unicodedata.normalize('NFKD', str(name).lower()).encode('ascii','ignore').decode()
    return ' '.join(x.rstrip('s') if len(x)>3 else x for x in re.findall('[a-z0-9]+',words)
                    if x not in 'a au aux le la les l de d du des en et tk teleski telesiege telecabine tapis roulant express ts tc'.split()
                    and not re.fullmatch(r'(?:tsd|tsf|tcd|tkd|tkf|tke)\d*',x))

def distance(c):
    return sum(math.hypot((c[i]-c[i-2])*111120, (c[i+1]-c[i-1])*111120*math.cos(math.radians(c[i])))
               for i in range(2,len(c),2))

def load(path):
    import openpyxl
    book = openpyxl.load_workbook(path,read_only=True,data_only=True)
    records = iter(book.active.values)
    header = next(records)
    if header[1] != 'Numéro appareil' or header[19:22] != ('Altitude inferieure','Altitude superieure','Longueur appareil'):
        raise ValueError('Unexpected CAIRN columns')
    rows = {str(r[1]).zfill(6):r for r in records}
    book.close()
    return rows

def compatible(lift,r):
    return r[3] in TYPES.get(lift['t'],'').split()

def same_line(lift,d,r):
    ends = d.get('ends')
    if not ends or not r[19] or not r[20] or not r[21]: return False
    return (max(abs(ends[0]-r[19]),abs(ends[1]-r[20])) <= 45 and
            abs(distance(lift['c'])-r[21]) < max(15,r[21]*0.13))

def matches(lift,d,r):
    if not r or not compatible(lift,r): return False
    a,b = normal(lift['n']),normal(r[2])
    if a and b and (a==b or ' '+a+' ' in ' '+b+' ' or ' '+b+' ' in ' '+a+' ' or
                    SequenceMatcher(None,a,b).ratio() >= .8):
        return True
    return same_line(lift,d,r)

# Small sites with no reliable CAIRN tag. Matched by location, class and length.
MANUAL = {48395726:'380367', 139349699:'380244', 139349701:'380242', 139349700:'380704',
          263947933:'680014', 765429224:'620004', 192334488:'620006', 159002175:'570005',
          148927130:'010041', 148925764:'011075'}

def resolve(plans, facts, rows):
    # A reference can outlive a replacement. Reject conflicting types and names.
    areas = defaultdict(set)
    locations = defaultdict(set)
    matched = {}
    mapped = {}
    for area, lifts in plans.items():
        for k,lift in lifts.items():
            mapped[k] = lift
            locations[k].add(area)
            d = facts.get(k,{})
            ref = d.get('refFRCAIRN','').zfill(6)
            manual = MANUAL.get(d.get('way'))
            if manual and compatible(lift,rows[manual]) and abs(distance(lift['c'])-rows[manual][21]) < .22*rows[manual][21]:
                ref = manual
            if ref == manual or matches(lift,d,rows.get(ref)):
                matched[k] = ref
                areas[area].add(rows[ref][7])
    by_name = defaultdict(list)
    for ref,r in rows.items():
        by_name[normal(r[2])].append(ref)
    for k,lift in mapped.items():
        name = normal(lift['n'])
        if k in matched or not name or k not in facts: continue
        candidates = [ref for ref in by_name[name] if compatible(lift,rows[ref])
                      and any(rows[ref][7] in areas[a] for a in locations[k])]
        if len(candidates)==1:
            ref = candidates[0]
            r = rows[ref]
            length = distance(lift['c'])
            if r[21] and abs(length-r[21]) < max(12,.15*r[21]) and (
                    not r[19] or abs(facts[k]['ends'][0]-r[19]) < 60):
                matched[k] = ref
    return matched, mapped

def enrich(facts,output,key):
    rows = load(Path(sys.argv[1])/'cairn-2026.xlsx')
    links = json.loads(Path(__file__).with_name('lift-links.json').read_text())
    plans = {f.stem:{key(l['t'],l['c']):l for l in json.loads(f.read_text())['lifts']}
             for f in output.glob('resort-*.json')}
    matched,mapped = resolve(plans,facts,rows)
    for k,lift in mapped.items():
        if k not in facts: continue
        d = facts[k]
        d.pop('refFRCAIRN',None)
        if k not in matched: continue
        ref = matched[k]
        r = rows[ref]
        d['refFRCAIRN'] = ref
        if r[11] and r[11] not in ('AUTRE FABRICANT','FABRICANT INCONNU'):
            d.setdefault('maker',{'BMF BARTHOLET':'Bartholet','POMAGALSKI':'Pomagalski (Poma)'}.get(
                r[11],r[11].title() if len(r[11])>4 and '(' not in r[11] else r[11]))
        if r[9] and 1850 <= r[9] <= 2026:
            d['installed'] = str(r[9])
            if abs(int(d.get('start',r[9]))-r[9]) > 1: d.pop('start',None)
        if r[10]: d['operator'] = str(r[10]).replace('\x96','–')
        if r[3] in ('TSF','TSD','TCD','TSCD','RFP','RDP'):
            d['detachable'] = r[3] in ('TSD','TCD','TSCD','RDP')
        c = dict(category=r[4].strip(),station=r[7].replace('\x96','–'))
        if r[12]: c['season'] = r[12]
        if r[13]=='Oui': c['night'] = True
        if r[23] in ('AVAL','AMONT'): c['motor'] = r[23].lower()
        if r[24]=='Oui': c['difficult'] = True
        for field,index,limit in [('speed',14,25),('downSpeed',15,25),('up',16,10000),('down',17,10000)]:
            if r[index] and 0 < r[index] <= limit: c[field] = r[index]
        # Never blend whole-installation figures with an individual branch or section.
        length = distance(lift['c'])
        if r[21] and abs(length-r[21]) <= max(15,.16*r[21]):
            c['length'] = round(r[21])
        ends = d.get('ends')
        if ends and r[19] and r[20] and 0 < r[19] < r[20] < 5000 and max(
                abs(ends[0]-r[19]),abs(ends[1]-r[20])) <= 65:
            c['bottom'],c['top'] = round(r[19]),round(r[20])
        d['cairn'] = c
        for field in ('report','stationLink','related'):
            if ref in links[field]: d[field] = links[field][ref]
    print('CAIRN',len(matched),len(set(matched.values())), 'plans',sum(bool(set(p)&matched.keys()) for p in plans.values()))
