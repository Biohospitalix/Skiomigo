"""Vrais arbres et vrais bâtiments autour des pistes du jeu.

Usage : python3 Tools/build_ski_scenery.py TRACÉS.json CACHE forets|batiments
TRACÉS.json : [{"c": [lat, lon, ...], "country": "AT"}, ...], les pistes proposées.

- forets    -> Skiomigo/forests.bin. Masque forêt IGN 2021-2023 en France, ESA
               WorldCover 2021 à 10 m ailleurs (classe 10, arbres).
- batiments -> Skiomigo/buildings.bin. IGN BD TOPO en France, Overture Maps
               (surtout OpenStreetMap) ailleurs : emprise, orientation et hauteur si elle est connue.

Les deux archives ont le format SKI1 de mountains.bin, par tuile Web Mercator
de niveau 14. Un bâtiment prend 8 octets : x et y dans la tuile (u16), longueur
et largeur en demi-mètres, angle sur un demi-tour en 256 pas, hauteur en quarts
de mètre (0 si inconnue). Ne lit que les blocs utiles des fichiers distants.
"""
import bisect
import gzip
import json
import math
import struct
import subprocess
import sys
import threading
import time
import zlib
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Skiomigo"
N = 1 << 14
COVER = "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_{}_Map.tif"
MASK = ("https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile&STYLE=normal"
        "&LAYER=IGNF_MASQUE-FORET.2021-2023&FORMAT=image%2Fpng&TILEMATRIXSET=PM_6_16&TILEMATRIX=14&TILEROW={}&TILECOL={}")
TOPO = ("https://data.geopf.fr/wfs/ows?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature&TYPENAMES=BDTOPO_V3:batiment"
        "&SRSNAME=EPSG:4326&PROPERTYNAME=hauteur,etat_de_l_objet,geometrie&OUTPUTFORMAT=application/json&COUNT=5000&STARTINDEX={}&BBOX={}")
OVERTURE = "https://overturemaps-extras-us-west-2.s3.us-west-2.amazonaws.com/tiles/2026-12-16.0/buildings.pmtiles"
lock, last = threading.Lock(), {}


def fetch(url, path, gap=0.0, part=None):
    """Garde la réponse en cache. Un seul départ toutes les `gap` secondes."""
    if path.exists():
        return path.read_bytes()
    for attempt in range(5):
        host = url.split("/")[2]
        with lock:
            wait = max(0, last.get(host, 0)+gap-time.time())
            last[host] = time.time()+wait
        time.sleep(wait)
        command = ["curl", "-fsS", "-m", "120", "-A", "python-script/1.0"]
        if part:
            command += ["-r", f"{part[0]}-{part[0]+part[1]-1}"]
        r = subprocess.run(command+[url], capture_output=True)
        if r.returncode == 0 and (not part or len(r.stdout) == part[1]):
            path.write_bytes(r.stdout)
            return r.stdout
        if b"404" in r.stderr:
            return None
        time.sleep(2**attempt)
    return None


def xy(lat, lon):
    return (lon+180)/360*N, (1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*N


def latitude(y):
    return math.degrees(math.atan(math.sinh(math.pi*(1-2*y/N))))


def write(name, tiles):
    out = bytearray(b"SKI1")
    for (x, y), raw in sorted(tiles.items()):
        data = zlib.compress(raw, 9)[2:-4]
        out += struct.pack("<HHHI", 14, x, y, len(data))+data
    (ROOT/name).write_bytes(out)
    print(name, len(tiles), "tuiles,", len(out), "octets", flush=True)


# Forêts -----------------------------------------------------------------

def png_alpha(raw):
    """Canal alpha d'un PNG 256 x 256, palette ou RGBA, sans bibliothèque."""
    i, parts, trans, kind, depth = 8, b"", b"", 6, 8
    while i < len(raw):
        size, tag = struct.unpack(">I4s", raw[i:i+8])
        body = raw[i+8:i+8+size]
        if tag == b"IHDR":
            depth, kind = body[8], body[9]
        elif tag == b"IDAT":
            parts += body
        elif tag == b"tRNS":
            trans = body
        i += 12+size
    data = zlib.decompress(parts)
    bits = depth*{0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[kind]
    step, width = max(1, bits//8), (256*bits+7)//8
    before, rows = bytearray(width), []
    for r in range(256):
        f, row = data[r*(width+1)], bytearray(data[r*(width+1)+1:(r+1)*(width+1)])
        if f:
            for k in range(width):
                a = row[k-step] if k >= step else 0
                b, c = before[k], before[k-step] if k >= step else 0
                if f == 1: p = a
                elif f == 2: p = b
                elif f == 3: p = (a+b)//2
                else:
                    q = a+b-c
                    p = min((abs(q-a), 0, a), (abs(q-b), 1, b), (abs(q-c), 2, c))[2]
                row[k] = (row[k]+p) & 255
        before = row
        if kind == 3:
            trans_full = trans+b"\xff"*(256-len(trans))
            if depth == 8: index = row
            else: index = [(row[k*depth >> 3] >> (8-depth-(k*depth & 7))) & ((1 << depth)-1) for k in range(256)]
            rows.append([trans_full[v] > 127 for v in index])
        elif kind in (4, 6):
            rows.append([v > 127 for v in row[step-1::step]])
        else:
            rows.append([True]*256)
    return rows


def pack(rows):
    return b"".join(int("".join("1" if v else "0" for v in row), 2).to_bytes(32, "big") for row in rows)


def french(job):
    key, raw = job
    return key, pack(png_alpha(raw))


def sheet(lat, lon):
    return f"{'N' if lat >= 0 else 'S'}{abs(lat):02d}{'E' if lon >= 0 else 'W'}{abs(lon):03d}"


def grid(key):
    """Pixels WorldCover (ligne, colonne) absolus, 12000 par degré, d'une tuile."""
    x, y = key
    rows = [int((90-latitude(y+(j+.5)/256))*12000) for j in range(256)]
    cols = [int(((x+(i+.5)/256)/N*360)*12000) for i in range(256)]
    return rows, cols


def blocks(key):
    rows, cols = grid(key)
    return {(r//36000, c//36000, r % 36000//1024, c % 36000//1024) for r in rows[::32]+rows[-1:] for c in cols[::32]+cols[-1:]}


def european(job):
    key, folder = job
    rows, cols = grid(key)
    held = {}
    for b in blocks(key):
        path = Path(folder)/("wc-%d-%d-%d-%d" % b)
        held[b] = zlib.decompress(path.read_bytes()) if path.exists() else None
    out = []
    for r in rows:
        line = []
        for c in cols:
            d = held[(r//36000, c//36000, r % 36000//1024, c % 36000//1024)]
            line.append(d is not None and d[(r % 36000 % 1024)*1024+c % 36000 % 1024] == 10)
        out.append(line)
    return key, pack(out)


def forests(runs, cache):
    keys, france = set(), set()
    for run in runs:
        c = run["c"]
        for lat, lon in zip(c[::2], c[1::2]):
            dx, dy = 420/(111320*math.cos(math.radians(lat))), 420/110540
            for i in (-1, 0, 1):
                for j in (-1, 0, 1):
                    x, y = xy(lat+j*dy, lon+i*dx)
                    keys.add((int(x), int(y)))
                    if run["country"] == "FR":
                        france.add((int(x), int(y)))
    def mask(k):
        return k, fetch(MASK.format(k[1], k[0]), cache/f"mask-{k[0]}-{k[1]}.png", 0.12)
    tiles = {}
    with ThreadPoolExecutor(6) as pool, ProcessPoolExecutor(6) as work:
        got = [(k, raw) for k, raw in pool.map(mask, sorted(france)) if raw and raw[:4] == b"\x89PNG"]
        tiles.update(work.map(french, got, chunksize=16))
        print("IGN", len(got), "/", len(france), flush=True)
        # Sur la frontière, le masque IGN est vide hors de France : garder les deux.
        other = sorted(keys)
        need = set().union(*map(blocks, other))
        index = {}
        for a, b in sorted({(r, c) for r, c, _, _ in need}):
            url = COVER.format(sheet(87-3*a, 3*b-180))
            head = fetch(url, cache/f"wch-{a}-{b}", 0, (0, 65536))
            if not head:
                continue
            o = struct.unpack("<I", head[4:8])[0]
            tag = {}
            for i in range(struct.unpack("<H", head[o:o+2])[0]):
                t, _, n, v = struct.unpack("<HHII", head[o+2+12*i:o+14+12*i])
                tag[t] = (n, v)
            at = [struct.unpack(f"<{tag[t][0]}I", head[tag[t][1]:tag[t][1]+4*tag[t][0]]) for t in (324, 325)]
            index[(a, b)] = (url, at)
        def block(b):
            if b[:2] not in index:
                return 0
            url, (offsets, sizes) = index[b[:2]]
            k = b[2]*36+b[3]
            return len(fetch(url, cache/("wc-%d-%d-%d-%d" % b), 0, (offsets[k], sizes[k])) or b"")
        print("WorldCover", len(need), "blocs,", sum(pool.map(block, sorted(need)))//1000000, "Mo", flush=True)
        for key, raw in work.map(european, [(k, str(cache)) for k in other], chunksize=16):
            if key not in tiles or not any(tiles[key]):
                tiles[key] = raw
    write("forests.bin", tiles)


# Bâtiments --------------------------------------------------------------

def shape(ring, height):
    """Rectangle orienté selon la plus longue façade."""
    lat0, lon0 = ring[0]
    scale = 111320*math.cos(math.radians(lat0))
    p = [complex((lon-lon0)*scale, (lat0-lat)*110540) for lat, lon in ring]
    axis = max((b-a for a, b in zip(p, p[1:])), key=abs)
    if abs(axis) < 2:
        return None
    axis /= abs(axis)
    u, v = [(q/axis).real for q in p], [(q/axis).imag for q in p]
    w, d = max(u)-min(u), max(v)-min(v)
    area = abs(sum(a.real*b.imag-b.real*a.imag for a, b in zip(p, p[1:])))/2
    if min(w, d) < 3 or max(w, d) > 125:
        return None
    # Un plan en L ou en U garde sa surface, pas son rectangle englobant.
    fill = area/(w*d)
    if fill < 0.75:
        d = max(3, d*max(0.45, fill))
    if d > w:
        w, d, turn = d, w, axis*1j
    else:
        turn = axis
    c = complex(max(u)+min(u), max(v)+min(v))*axis/2
    lat, lon = lat0-c.imag/110540, lon0+c.real/scale
    x, y = xy(lat, lon)
    return (int(x), int(y)), struct.pack("<HHBBBB", int(x % 1*65536), int(y % 1*65536), min(255, round(w*2)), min(255, round(d*2)),
                                         round(math.atan2(turn.imag, turn.real)/math.pi*256) % 256, min(255, max(0, round(height*4))))


def varints(b):
    out, value, shift = [], 0, 0
    for c in b:
        value |= (c & 127) << shift
        if c > 127:
            shift += 7
        else:
            out.append(value)
            value = shift = 0
    return out


def fields(b):
    """Champs d'un message protobuf : (numéro, valeur brute)."""
    i = 0
    def one():
        nonlocal i
        value = shift = 0
        while True:
            c = b[i]
            i += 1
            value |= (c & 127) << shift
            shift += 7
            if c < 128:
                return value
    while i < len(b):
        tag = one()
        if tag & 7 == 0:
            yield tag >> 3, one()
        else:
            size = {1: 8, 5: 4}.get(tag & 7) or one()
            yield tag >> 3, b[i:i+size]
            i += size


def outlines(raw, x, y, zoom):
    """Contours et hauteurs d'une tuile vectorielle, centres dans la tuile."""
    out = []
    for n, layer in fields(raw):
        if n != 3:
            continue
        parts = defaultdict(list)
        for k, v in fields(layer):
            parts[k].append(v)
        if parts[1][0] != b"building":
            continue
        extent = (parts[5] or [4096])[0]
        names = [k.decode() for k in parts[3]]
        def value(v):
            for k, w in fields(v):
                return struct.unpack("<f", w)[0] if k == 2 else struct.unpack("<d", w)[0] if k == 3 else w
        values = [value(v) for v in parts[4]]
        for f in parts[2]:
            f = dict(fields(f))
            if f.get(3) != 3:
                continue
            t = varints(f.get(2, b""))
            tags = {names[a]: values[b] for a, b in zip(t[::2], t[1::2])}
            g, k, px, py, rings = varints(f[4]), 0, 0, 0, []
            while k < len(g):
                command, times = g[k] & 7, g[k] >> 3
                k += 1
                if command == 7:
                    rings[-1].append(rings[-1][0])
                    continue
                for _ in range(times):
                    px += (g[k] >> 1) ^ -(g[k] & 1)
                    py += (g[k+1] >> 1) ^ -(g[k+1] & 1)
                    k += 2
                    if command == 1:
                        rings.append([])
                    rings[-1].append((px, py))
            ring = rings[0]
            mx, my = (min(p[0] for p in ring)+max(p[0] for p in ring))/2, (min(p[1] for p in ring)+max(p[1] for p in ring))/2
            if not (0 <= mx < extent and 0 <= my < extent) or len(ring) < 4 or tags.get("is_underground"):
                continue
            unit = N/(1 << zoom)
            height = tags.get("height") or (tags.get("num_floors") or 0)*2.9
            out.append(([(latitude((y+b/extent)*unit), (x+a/extent)*unit/N*360-180) for a, b in ring],
                        height if isinstance(height, (int, float)) else 0))
    return out


class Archive:
    """Lecture par morceaux d'un fichier PMTiles distant."""
    def __init__(self, url, cache):
        self.url, self.cache, self.leaves = url, cache, {}
        h = fetch(url, cache/"ov-head", 0, (0, 127))
        self.root, size, _, _, self.leaf, _, self.data = struct.unpack("<7Q", h[8:64])
        self.zoom = min(14, h[101])
        self.top = self.directory(fetch(url, cache/"ov-root", 0, (self.root, size)))
        print("Overture, zoom", h[100], "à", h[101], flush=True)

    @staticmethod
    def directory(raw):
        v = varints(gzip.decompress(raw))
        n, ids, at = v[0], [], 0
        for d in v[1:n+1]:
            at += d
            ids.append(at)
        runs, sizes, rows = v[n+1:2*n+1], v[2*n+1:3*n+1], []
        for k, o in enumerate(v[3*n+1:4*n+1]):
            rows.append((ids[k], runs[k], sizes[k], o-1 if o else rows[-1][3]+rows[-1][2]))
        return rows

    def tile(self, x, y):
        a, b, d, s = x, y, 0, 1 << (self.zoom-1)
        while s:
            u, v = int(a & s > 0), int(b & s > 0)
            d += s*s*((3*u) ^ v)
            if not v:
                if u:
                    a, b = s-1-(a & (s-1)), s-1-(b & (s-1))
                a, b = b, a
            s >>= 1
        key, rows = (4**self.zoom-1)//3+d, self.top
        for _ in range(4):
            i = bisect.bisect_right(rows, (key, math.inf))-1
            if i < 0:
                return b""
            start, run, size, offset = rows[i]
            if run:
                if key >= start+run:
                    return b""
                raw = fetch(self.url, self.cache/f"ov-{x}-{y}", 0, (self.data+offset, size))
                return raw and gzip.decompress(raw)
            if offset not in self.leaves:
                raw = fetch(self.url, self.cache/f"ovl-{offset}", 0, (self.leaf+offset, size))
                if raw is None:
                    return None
                self.leaves[offset] = self.directory(raw)
            rows = self.leaves[offset]
        return b""


def thin(c, step=150):
    """Un point tous les 150 m suffit pour chercher autour d'une piste."""
    line, out = list(zip(c[::2], c[1::2])), []
    for p in line:
        if not out or math.hypot((p[0]-out[-1][0])*110540, (p[1]-out[-1][1])*111320*math.cos(math.radians(p[0]))) > step:
            out.append(p)
    return out+[line[-1]]


def buildings(runs, cache):
    found, groups = {}, defaultdict(list)
    for run in runs:
        lat, lon = run["c"][:2]
        groups[run["country"] == "FR", int(lat/0.05), int(lon/0.07)].append(run["c"])
    def topo(key):
        points = [p for c in groups[key] for p in thin(c)]
        s, w = min(p[0] for p in points)-0.009, min(p[1] for p in points)-0.013
        n, e = max(p[0] for p in points)+0.009, max(p[1] for p in points)+0.013
        box, out, start = f"{w:.4f},{s:.4f},{e:.4f},{n:.4f},EPSG:4326", [], 0
        while True:
            raw = fetch(TOPO.format(start, box), cache/f"topo-{key[1]}-{key[2]}-{start}.json", 0.15)
            if not raw:
                return None
            rows = json.loads(raw)["features"]
            for f in rows:
                if f["properties"].get("etat_de_l_objet") == "En service" and f["geometry"]:
                    for polygon in f["geometry"]["coordinates"]:
                        out.append(([(p[1], p[0]) for p in polygon[0]], f["properties"].get("hauteur") or 0))
            if len(rows) < 5000:
                return out, points
            start += 5000
    archive = Archive(OVERTURE, cache)
    def overture(key):
        points = [p for c in groups[key] for p in thin(c)]
        wanted, k = set(), (1 << archive.zoom)/N
        for lat, lon in points:
            dx, dy = 950/(111320*math.cos(math.radians(lat))), 950/110540
            for i in (-1, 0, 1):
                for j in (-1, 0, 1):
                    x, y = xy(lat+j*dy, lon+i*dx)
                    wanted.add((int(x*k), int(y*k)))
        out = []
        for x, y in sorted(wanted):
            raw = archive.tile(x, y)
            if raw is None:
                return None
            out += outlines(raw, x, y, archive.zoom)
        return out, points
    keys, lost = sorted(groups), 0
    with ThreadPoolExecutor(8) as pool:
        for done, got in enumerate(pool.map(lambda k: topo(k) if k[0] else overture(k), keys)):
            if got is None:
                lost += 1
                continue
            rings, points = got
            cells = defaultdict(list)
            for p in points:
                cells[int(p[0]*100), int(p[1]*70)].append(p)
            for ring, height in rings:
                lat, lon = ring[0]
                # À plus de 1 km de toute piste, un bâtiment ne se voit guère.
                if not any((lat-a)**2*110540**2+((lon-b)*111320*math.cos(math.radians(lat)))**2 < 1e6
                           for i in (-1, 0, 1) for j in (-1, 0, 1) for a, b in cells.get((int(lat*100)+i, int(lon*70)+j), ())):
                    continue
                item = shape(ring, height)
                if item:
                    found.setdefault(item[0], set()).add(item[1])
            if done % 50 == 0:
                print(done, "/", len(keys), sum(map(len, found.values())), "bâtiments", flush=True)
    print("zones perdues", lost, "bâtiments", sum(map(len, found.values())))
    write("buildings.bin", {k: b"".join(sorted(v)) for k, v in found.items()})


if __name__ == "__main__":
    selection, store = json.loads(Path(sys.argv[1]).read_text()), Path(sys.argv[2])
    store.mkdir(parents=True, exist_ok=True)
    {"forets": forests, "batiments": buildings}[sys.argv[3]](selection, store)
