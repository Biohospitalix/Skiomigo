"""Profil IGN RGE ALTI® à pas maximal de 5 m sur des tracés publics du catalogue."""
import json
import math
from pathlib import Path
from build_relief import ROOT, request

profiles = []
for domain, name in [("775634f8f5f5b072", "Edelweiss")]:
    runs = json.loads((ROOT / "Pistes" / f"resort-{domain}.json").read_text())["runs"]
    for run in runs:
        if run["n"] != name:
            continue
        coords = run["c"]
        line = list(zip(coords[::2], coords[1::2]))
        points = [line[0]]
        for (x,y),(a,b) in zip(line,line[1:]):
            distance = math.hypot((x-a)*110540, (y-b)*111320*math.cos(math.radians(x)))
            n = math.ceil(distance/5)
            for i in range(1,n+1):
                points.append((round(x+(a-x)*i/n,7),round(y+(b-y)*i/n,7)))
        heights = request(points)
        profiles.append(dict(source=coords, samples=[[x,y,heights[x,y]] for x,y in points]))
(ROOT / "ski-detail.json").write_text(json.dumps(profiles,separators=(",",":"))+"\n")
