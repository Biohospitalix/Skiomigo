"""Build offline height profiles from public piste coordinates only (IGN Géoplateforme).
Run after build_pistes.py. Pass a cache directory as the only argument.
"""
import concurrent.futures
import json
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1] / "Skiomigo"
URL = "https://data.geopf.fr/altimetrie/1.0/calcul/alti/rest/elevation.json"


def request(batch):
    body = json.dumps(dict(resource="ign_rge_alti_wld", measures="false",
                           lat="|".join(str(x) for x, y in batch),
                           lon="|".join(str(y) for x, y in batch)))
    for retry in range(4):
        try:
            raw = subprocess.check_output(["curl", "-fsS", "-m", "60", "-H",
                                           "Content-Type: application/json", "-d", "@-", URL],
                                          input=body.encode())
            heights = json.loads(raw)["elevations"]
            if len(heights) != len(batch):
                raise ValueError("Incomplete elevation response")
            result = {}
            for point, item in zip(batch, heights):
                if point != (item["lat"], item["lon"]):
                    raise ValueError("Unexpected coordinate")
                z = item["z"]
                if z is not None and -100 < z < 5000:
                    result[point] = round(z*10)
            return result
        except (ValueError, KeyError, subprocess.CalledProcessError):
            if retry == 3:
                raise
            time.sleep(2**retry)


def main(cache):
    cache.mkdir(parents=True, exist_ok=True)
    heights = {}
    local = cache / "ign.jsonl"
    if local.exists():
        for line in local.read_text().splitlines():
            x, y, z = json.loads(line)
            heights[x, y] = z
    paths = {}
    needed = set()
    for path in sorted((ROOT / "Pistes").glob("resort-*.json")):
        lines = []
        for run in json.loads(path.read_text())["runs"]:
            c = run["c"]
            vertices = list(zip(c[::2], c[1::2]))
            needed.update(vertices)
            lines.append(vertices)
        paths[path.stem[7:]] = lines
    pending = sorted(needed - heights.keys())
    print(len(needed), "vertices,", len(pending), "to fetch", flush=True)
    batches = [pending[i:i+4000] for i in range(0, len(pending), 4000)]
    with local.open("a") as out, concurrent.futures.ThreadPoolExecutor(2) as pool:
        for index, result in enumerate(pool.map(request, batches)):
            heights.update(result)
            for (x, y), z in result.items():
                print(json.dumps([x,y,z]), file=out)
            out.flush()
            print(index+1, "/", len(batches), len(result), flush=True)
    profiles = {key: [[heights.get(p) for p in line] for line in lines] for key, lines in paths.items()}
    dst = ROOT / "ski-relief.json"
    dst.write_text(json.dumps(profiles, separators=(",", ":"))+"\n")
    print("Missing vertices:", len(needed - heights.keys()))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
