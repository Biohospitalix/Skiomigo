from pathlib import Path
import json
import lzma
import os
import struct
import zipfile
import zlib
from concurrent.futures import ThreadPoolExecutor


def tiles(data):
    """Tuiles d'un fichier SKI1 : (en-tête, contenu compressé)."""
    assert data[:4] == b"SKI1"
    i = 4
    while i < len(data):
        size = struct.unpack_from("<I", data, i + 6)[0]
        yield data[i:i + 6], data[i + 10:i + 10 + size]
        i += 10 + size


def same(pair):
    (key, ours), (other, theirs) = pair
    return key == other and zlib.decompress(ours, -15) == lzma.decompress(theirs)

with zipfile.ZipFile("Skiomigo.apk") as apk:
    assert apk.testzip() is None
    assert apk.read("classes.dex").startswith(b"dex")
    for path in Path("web").iterdir():
        if path.is_file() and not path.name.startswith("."):
            assert apk.read("assets/" + path.name) == path.read_bytes()
    resorts = json.loads(apk.read("assets/resorts-index.json"))["resorts"]
    for resort in resorts:
        name = "resort-" + resort["id"] + ".json"
        data = apk.read("assets/" + name)
        assert data == Path("../Skiomigo/Pistes", name).read_bytes()
        plan = json.loads(data)
        for line in plan["runs"] + plan["lifts"]:
            assert len(line["c"]) % 2 == 0
    assert json.loads(apk.read("assets/webcams.json"))
    for name in ("ski-detail.bin", "ski-profiles.bin", "europe-dem.bin", "ground.bin", "mountains.bin", "forests.bin", "buildings.bin"):
        assert apk.read("assets/" + name) == Path("../Skiomigo", name).read_bytes(), name
    # Le panorama est recompressé pour Java : même contenu, tuile par tuile.
    ours, theirs = list(tiles(apk.read("assets/horizon.bin"))), list(tiles(Path("../Skiomigo/horizon.bin").read_bytes()))
    assert len(ours) == len(theirs)
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        assert all(pool.map(same, zip(ours, theirs)))
    print(len(resorts), "stations et", len(ours), "tuiles de panorama vérifiées")
