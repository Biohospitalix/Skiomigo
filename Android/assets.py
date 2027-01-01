"""Prépare .local/assets et .local/res depuis les sources partagées avec l'iPhone."""
import json, lzma, os, re, shutil, struct, sys, zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

here = Path(__file__).resolve().parent
app = here.parent / "Skiomigo"
out = here / ".local/assets"
res = here / ".local/res/drawable-nodpi"


def copy(source, name=None):
    target = out / (name or source.name)
    if not target.exists() or target.stat().st_mtime < source.stat().st_mtime or target.stat().st_size != source.stat().st_size:
        shutil.copyfile(source, target)


def deflated(source):
    """Les tuiles LZMA de l'iPhone passent en DEFLATE, seul format lu par Java sans bibliothèque."""
    target = out / source.name
    if target.exists() and target.stat().st_mtime >= source.stat().st_mtime:
        return
    data, tiles, i = source.read_bytes(), [], 4
    if data[:4] != b"SKI1":
        sys.exit(source.name + " : format inconnu")
    while i < len(data):
        head, size = data[i:i+6], struct.unpack_from("<I", data, i+6)[0]
        tiles.append((head, i+10, size))
        i += 10+size

    def convert(tile):
        head, start, size = tile
        raw = lzma.decompress(data[start:start+size])
        if len(raw) != 163840:
            sys.exit(source.name + " : tuile incomplète")
        pack = zlib.compressobj(9, zlib.DEFLATED, -15, 9, zlib.Z_FILTERED)
        packed = pack.compress(raw)+pack.flush()
        return head+struct.pack("<I", len(packed))+packed

    partial = target.with_suffix(".partiel")
    with ThreadPoolExecutor(os.cpu_count()) as pool, partial.open("wb") as file:
        file.write(b"SKI1")
        for part in pool.map(convert, tiles):
            file.write(part)
    partial.replace(target)


def languages():
    strings = json.loads((app / "Localizable.xcstrings").read_text())["strings"]
    extra = json.loads((here / "traductions.json").read_text())
    tables = {}
    for lang in ["en", "it", "nl", "de"]:
        table = {k: v["localizations"][lang]["stringUnit"]["value"] for k, v in strings.items()
                 if "stringUnit" in v.get("localizations", {}).get(lang, {})}
        table.update({k: v[lang] for k, v in extra.items()})
        tables[lang] = table
    (out / "lang.js").write_text("const languages=" + json.dumps(tables, ensure_ascii=False) + ";")
    # Le jeu n'emporte que ses propres textes. Un texte sans traduction arrête la compilation.
    used = set()
    for script in (here / "jeu").glob("*.gd"):
        used |= set(re.findall(r'\bT\("([^"]+)"', script.read_text()))
    missing = [(lang, k) for lang in tables for k in sorted(used) if k not in tables[lang]]
    if missing:
        sys.exit("Traductions du jeu manquantes : " + repr(missing))
    (out / "jeu-langues.json").write_text(json.dumps({l: {k: t[k] for k in sorted(used)} for l, t in tables.items()}, ensure_ascii=False))


out.mkdir(parents=True, exist_ok=True)
res.mkdir(parents=True, exist_ok=True)
shutil.copyfile(app / "Assets.xcassets/ArvesIcon.appiconset/icon.png", res / "icon.png")
for picture in app.glob("Assets.xcassets/*imageset/*.png"):
    copy(picture)
for source in [*app.glob("Pistes/*.json"), *app.glob("Webcams/*.json"), *[app / n for n in
               ("europe.bin", "mountains.bin", "europe-dem.bin", "europe-index.json", "lift-facts.json", "ski-relief.json", "ski-detail.bin",
                "ground.bin", "forests.bin", "buildings.bin", "ski-profiles.bin")]]:
    copy(source)
deflated(app / "horizon.bin")
for source in (here / "web").iterdir():
    # Les webcams viennent du projet iOS, copiées plus haut.
    if source.is_file() and not source.name.startswith(".") and source.name != "webcams.json":
        shutil.copyfile(source, out / source.name)
# Données remplacées depuis la version précédente.
for old in ("ski-detail.json", "saint-sorlin.json"):
    (out / old).unlink(missing_ok=True)
languages()
print("Ressources prêtes")
