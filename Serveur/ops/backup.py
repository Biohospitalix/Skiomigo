"""Copie SQLite cohérente sur disque, vérifiée avant rotation quotidienne."""
from contextlib import closing
from datetime import datetime, timezone, timedelta
from pathlib import Path
import os
import shutil
import sqlite3

os.umask(0o077)
source = Path("/var/lib/docker/volumes/personal-apps-skiomigo-scores_scores/_data/scores.sqlite")
folder = Path("/var/backups/skiomigo-scores")
today = datetime.now(timezone.utc).date()
dest = folder / f"scores-{today}.sqlite"
temp = folder / ".scores.partial"
if shutil.disk_usage(folder).free < 2**30 + 2 * sum(p.stat().st_size for p in source.parent.glob("scores.sqlite*")):
    raise SystemExit("Espace disque insuffisant")
try:
    temp.unlink(missing_ok=True)
    with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as src, closing(sqlite3.connect(temp)) as dst:
        src.backup(dst, pages=128, sleep=0.1)
        dst.execute("PRAGMA journal_mode=DELETE")
        if dst.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
            raise SystemExit("Échec du contrôle SQLite")
        dst.execute("SELECT id,run,board,nickname,style,value FROM scores LIMIT 1")
    os.replace(temp, dest)
    for old in folder.glob("scores-????-??-??.sqlite"):
        if old.name < f"scores-{today - timedelta(days=6)}.sqlite":
            old.unlink()
finally:
    temp.unlink(missing_ok=True)
