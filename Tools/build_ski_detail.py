"""Assemble ski-detail.bin : profils à pas maximal de 5 m des pistes du jeu.

Usage : python3 Tools/build_ski_detail.py DOSSIER
        python3 Tools/build_ski_detail.py --reste RELEVÉ.json
Le dossier contient un JSON par pays, [{"source": [lat, lon, ...], "z": [dm, ...]}],
relevé sur les modèles officiels : IGN RGE ALTI, swisstopo swissALTI3D,
Kartverket DTM1, CNIG MDT05, GUGiK NMT, CUZK DMR 5G, Province de Bolzano 2,5 m.
Avec --reste, écrit dans ski-profiles.bin les autres pistes nommées, celles que
la recherche trouve. Elles n'influencent pas la sélection proposée.
Retirer ski-detail.bin avant de recalculer la sélection des pistes : un tracé
déjà détaillé reste toujours proposé.
"""
import json
import math
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Skiomigo"
MASK = (1 << 64) - 1


def signature(source):
    key = 14695981039346656037
    for value in source:
        scaled = value*100000
        key = ((key ^ (int(math.copysign(math.floor(abs(scaled)+0.5), scaled)) & MASK))*1099511628211) & MASK
    return key


def count(source):
    total = 1
    for k in range(0, len(source)-3, 2):
        x, y, a, b = source[k:k+4]
        total += math.ceil(math.hypot((x-a)*110540, (y-b)*111320*math.cos(x*math.pi/180))/5)
    return total


out, seen, points = bytearray(b"SD01"), set(), 0
rest = sys.argv[1] == "--reste"
if rest:
    held, at = (ROOT / "ski-detail.bin").read_bytes(), 4
    while at+12 <= len(held):
        key, size = struct.unpack("<QH", held[at:at+10])
        seen.add(key)
        at += 11+size
known = len(seen)
for path in [Path(sys.argv[2])] if rest else sorted(Path(sys.argv[1]).glob("[A-Z][A-Z].json")):
    for run in json.loads(path.read_text()):
        source, z = run["source"], run["z"]
        key = signature(source)
        if key in seen or None in z or len(z) != count(source) or not 0 <= z[0] < 65536:
            continue
        seen.add(key)
        points += len(z)
        out += struct.pack("<QHH", key, len(z), z[0])
        level = z[0]
        for value in z[1:]:
            # Un écart trop grand se rattrape aux points suivants.
            step = max(-128, min(127, value-level))
            level += step
            out += struct.pack("<b", step)
(ROOT / ("ski-profiles.bin" if rest else "ski-detail.bin")).write_bytes(out)
print(len(seen)-known, "tracés,", points, "points,", len(out), "octets")
