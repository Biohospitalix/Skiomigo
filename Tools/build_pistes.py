#!/usr/bin/env python3
"""Convertit les exports OpenSkiData en fichiers compacts embarqués dans l'appli.

Usage :
    python3 Tools/build_pistes.py <dossier_source> [--countries FR]

<dossier_source> contient ski_areas.geojson.gz, lifts.geojson.gz et runs.geojson.gz,
téléchargés depuis https://openskidata.org (une fois par jour au maximum).

Données © contributeurs OpenStreetMap (ODbL), via OpenSkiData / OpenSkiMap.org.
"""
import argparse
import gzip
import json
import math
import pathlib
import shutil
from datetime import date

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / "Skiomigo" / "Pistes"


def features(path):
    """Les exports contiennent une feature par ligne : lecture sans tout charger."""
    with gzip.open(path, "rt", encoding="utf-8") as handle:
        for line in handle:
            line = line.strip().rstrip(",")
            if line.startswith('{"type": "Feature"') or line.startswith('{"geometry"'):
                if line.endswith("]}]}"):
                    try:
                        yield json.loads(line)
                        continue
                    except json.JSONDecodeError:
                        line = line[:-2]
                yield json.loads(line)


def in_countries(properties, countries):
    return any(p.get("iso3166_1Alpha2") in countries for p in properties.get("places") or [])


def simplify(points, tolerance=3.0):
    """Douglas-Peucker, tolérance en mètres."""
    if len(points) < 3:
        return points
    scale = math.cos(math.radians(points[0][1]))
    xy = [(p[0] * 111_320 * scale, p[1] * 110_540) for p in points]
    keep = {0, len(points) - 1}
    stack = [(0, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        ax, ay = xy[a]
        dx, dy = xy[b][0] - ax, xy[b][1] - ay
        norm = dx * dx + dy * dy
        worst, index = 0.0, None
        for i in range(a + 1, b):
            px, py = xy[i][0] - ax, xy[i][1] - ay
            t = max(0.0, min(1.0, (px * dx + py * dy) / norm)) if norm else 0.0
            distance = math.hypot(px - t * dx, py - t * dy)
            if distance > worst:
                worst, index = distance, i
        if worst > tolerance:
            keep.add(index)
            stack += [(a, index), (index, b)]
    return [points[i] for i in sorted(keep)]


def lines(geometry):
    kind, coordinates = geometry["type"], geometry["coordinates"]
    if kind == "LineString":
        return [coordinates]
    if kind == "MultiLineString":
        return coordinates
    if kind == "Polygon":
        return [coordinates[0]]
    if kind == "MultiPolygon":
        return [polygon[0] for polygon in coordinates]
    return []


def packed(line):
    """[lat, lon, lat, lon, ...] arrondi à environ 1 m."""
    return [round(v, 5) for point in simplify(line) for v in (point[1], point[0])]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("--countries", default="FR", help="codes ISO séparés par des virgules")
    args = parser.parse_args()
    countries = set(args.countries.upper().split(","))

    resorts = {}
    for feature in features(args.source / "ski_areas.geojson.gz"):
        p = feature["properties"]
        if "downhill" not in (p.get("activities") or []) or p.get("status") != "operating":
            continue
        if not p.get("name") or not in_countries(p, countries):
            continue
        place = (p.get("places") or [{}])[0]
        region = (place.get("localized") or {}).get("en", {}).get("region")
        resorts[p["id"]] = {"name": p["name"], "region": region or "", "runs": [], "lifts": []}

    def resort_ids(properties):
        return [a["properties"]["id"] for a in properties.get("skiAreas") or []
                if a["properties"]["id"] in resorts]

    for feature in features(args.source / "runs.geojson.gz"):
        p = feature["properties"]
        if "downhill" not in (p.get("uses") or []):
            continue
        targets = resort_ids(p)
        if not targets:
            continue
        for line in lines(feature["geometry"]):
            item = {"n": p.get("name") or p.get("ref") or "", "d": p.get("difficulty") or "",
                    "c": packed(line)}
            for target in targets:
                resorts[target]["runs"].append(item)

    for feature in features(args.source / "lifts.geojson.gz"):
        p = feature["properties"]
        if p.get("status", "operating") != "operating":
            continue
        targets = resort_ids(p)
        for line in lines(feature["geometry"]) if targets else []:
            item = {"n": p.get("name") or p.get("ref") or "", "t": p.get("liftType") or "",
                    "c": packed(line)}
            for target in targets:
                resorts[target]["lifts"].append(item)

    shutil.rmtree(OUTPUT, ignore_errors=True)
    OUTPUT.mkdir(parents=True)
    index = []
    for identifier, resort in resorts.items():
        if not resort["runs"]:
            continue
        latitudes = [v for r in resort["runs"] for v in r["c"][0::2]]
        longitudes = [v for r in resort["runs"] for v in r["c"][1::2]]
        key = identifier[:16]
        index.append({
            "id": key, "name": resort["name"], "region": resort["region"],
            "minLat": min(latitudes), "maxLat": max(latitudes),
            "minLon": min(longitudes), "maxLon": max(longitudes),
            "runCount": len(resort["runs"]), "liftCount": len(resort["lifts"]),
        })
        with open(OUTPUT / f"resort-{key}.json", "w", encoding="utf-8") as handle:
            json.dump({"runs": resort["runs"], "lifts": resort["lifts"]}, handle,
                      ensure_ascii=False, separators=(",", ":"))

    index.sort(key=lambda r: r["name"].casefold())
    with open(OUTPUT / "resorts-index.json", "w", encoding="utf-8") as handle:
        json.dump({"generated": date.today().isoformat(), "resorts": index}, handle,
                  ensure_ascii=False, separators=(",", ":"))
    size = sum(f.stat().st_size for f in OUTPUT.iterdir()) / 1e6
    print(f"{len(index)} stations, {size:.1f} Mo dans {OUTPUT}")


if __name__ == "__main__":
    main()
