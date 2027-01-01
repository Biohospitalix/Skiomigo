"""IGN BD TOPO®, Licence Ouverte 2.0. Export des volumes simplifiés du village."""
import json
import math
from pathlib import Path
import sys
import urllib.request

url = ("https://data.geopf.fr/wfs/ows?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature"
       "&TYPENAMES=BDTOPO_V3:batiment&SRSNAME=EPSG:4326"
       "&BBOX=6.192,45.211,6.251,45.244,EPSG:4326&OUTPUTFORMAT=application/json&COUNT=4000")
cache = Path(sys.argv[1])
if not cache.exists():
    urllib.request.urlretrieve(url, cache)
data = json.loads(cache.read_text())
assert len(data["features"]) == data["numberMatched"] > 0
buildings = []
scale = 111320 * math.cos(math.radians(45.22))
for f in data["features"]:
    props = f["properties"]
    if props["etat_de_l_objet"] != "En service":
        continue
    for polygon in f["geometry"]["coordinates"]:
        points = [complex((p[0]-6.22)*scale, (45.22-p[1])*110540) for p in polygon[0]]
        axis = max((b-a for a,b in zip(points,points[1:])), key=abs)
        if abs(axis) < 3:
            continue
        axis /= abs(axis)
        local = [p / axis for p in points]
        x, z = [v.real for v in local], [v.imag for v in local]
        w, d = max(x)-min(x), max(z)-min(z)
        if min(w,d) < 3:
            continue
        center = complex(max(x)+min(x), max(z)+min(z))*axis/2
        buildings.append([round(45.22-center.imag/110540,6), round(6.22+center.real/scale,6),
                          round(w,1),round(d,1),round(math.atan2(axis.imag,axis.real),3),
                          props["hauteur"] or 5])
out = Path(__file__).resolve().parents[1] / "Skiomigo" / "saint-sorlin.json"
out.write_text(json.dumps(buildings,separators=(",",":"))+"\n")
print(len(buildings))
