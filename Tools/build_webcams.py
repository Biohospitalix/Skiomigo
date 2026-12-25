#!/usr/bin/env python3
"""Associe aux stations les webcams répertoriées dans OpenStreetMap (France).

Usage : python3 Tools/build_webcams.py   (après build_pistes.py)
Données © contributeurs OpenStreetMap (ODbL), via l'API Overpass.
"""
import json
import pathlib
import subprocess
import time
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parent.parent
QUERY = """[out:json][timeout:90];area["ISO3166-1"="FR"][admin_level=2]->.fr;
(nwr["contact:webcam"](area.fr);nwr["webcam"~"^http"](area.fr);nwr["url:webcam"](area.fr););out tags center;"""
# Sites officiels des domaines : c'est là que sont les webcams quand la carte n'en a pas.
SITES = """[out:json][timeout:90];area["ISO3166-1"="FR"][admin_level=2]->.fr;
(nwr["landuse"="winter_sports"]["website"](area.fr);relation["site"="piste"]["website"](area.fr););out tags center;"""
# Balises météo et pages génériques : ce ne sont pas des webcams de station.
# webcams.travel a fermé : ses liens ne mènent plus à la caméra.
IGNORED = ("pioupiou.com", "balisemeteo.com", "inforoute", "webcams.travel")


def overpass(query):
    # Le serveur public limite les requêtes rapprochées.
    time.sleep(60)
    # curl plutôt qu'urllib : le Python de python.org n'a pas toujours les certificats.
    reply = subprocess.run(["curl", "--fail", "--silent", "--max-time", "180", "--user-agent", "ski-app-dev",
                            "--data-urlencode", f"data={query}", "https://overpass-api.de/api/interpreter"],
                           capture_output=True, check=True)
    return json.loads(reply.stdout)["elements"]


def position(element):
    return (element.get("lat", element.get("center", {}).get("lat")),
            element.get("lon", element.get("center", {}).get("lon")))


def matching(resorts, lat, lon):
    return [r for r in resorts if lat is not None
            and r["minLat"] - .01 <= lat <= r["maxLat"] + .01
            and r["minLon"] - .015 <= lon <= r["maxLon"] + .015]


def label(tags, url):
    """Nom de la carte, sinon tiré de la fin de l'adresse (« front-de-neige »)."""
    if tags.get("name"):
        return tags["name"].removeprefix("Webcam : ")
    parts = urllib.parse.urlparse(url)
    last = urllib.parse.unquote(parts.path.rstrip("/").rsplit("/", 1)[-1]).rsplit(".", 1)[0]
    words = last.replace("-", " ").replace("_", " ").strip()
    if len(words) < 3 or words.lower().startswith(("webcam", "image", "video", "index")) or words.isdigit():
        return parts.netloc.removeprefix("www.")
    return words[0].upper() + words[1:]


def main():
    resorts = json.loads((ROOT / "Skiomigo/Pistes/resorts-index.json").read_text())["resorts"]
    result, sites = {}, {}
    for element in overpass(QUERY):
        tags = element.get("tags", {})
        url = tags.get("contact:webcam") or tags.get("webcam") or tags.get("url:webcam") or ""
        url = url.split(";")[0].strip()
        if not url.startswith(("http://", "https://")) or any(h in url for h in IGNORED):
            continue
        for resort in matching(resorts, *position(element)):
            result.setdefault(resort["id"], {}).setdefault(url, label(tags, url))
    for element in overpass(SITES):
        tags = element.get("tags", {})
        url = tags.get("website", "").split(";")[0].strip()
        name = tags.get("name", "").casefold()
        if not url.startswith(("http://", "https://")) or not name:
            continue
        for resort in matching(resorts, *position(element)):
            # Le domaine doit porter le même nom : sinon c'est le voisin.
            if name in resort["name"].casefold() or resort["name"].casefold() in name:
                sites.setdefault(resort["id"], url)
    output = {}
    for resort in resorts:
        key = resort["id"]
        cameras = sorted(({"n": n, "u": u} for u, n in result.get(key, {}).items()), key=lambda c: c["n"].casefold())
        if key in sites:
            cameras.insert(0, {"n": "Site officiel de la station", "u": sites[key]})
        if cameras:
            output[key] = cameras
    (ROOT / "Skiomigo/Webcams/webcams.json").write_text(json.dumps(output, ensure_ascii=False, separators=(",", ":")))
    print(f"{len(result)} stations avec webcams, {sum(map(len, result.values()))} liens, {len(sites)} sites officiels")


if __name__ == "__main__":
    main()
