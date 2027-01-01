#!/usr/bin/env python3
"""Tableau des dix meilleurs par piste. Un pseudo, un score, rien d'autre.

Aucun compte, aucune position, aucune adresse IP enregistrée. Bibliothèque standard seule.
"""
import json
import os
import re
import sqlite3
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

PATH = "/skiomigo/scores"
TOP = 10
MAX_RUNS = 250_000
STYLES = {"alpine", "telemark", "monoski", "snowboard"}
RUN = re.compile(r"(free|slalom|giant|superg|downhill)\.v[2345]\.[0-9a-f]{1,16}")
NICKNAME = re.compile(r"[A-Z0-9](?:[A-Z0-9 -]{0,10}[A-Z0-9])")
# Filtre simple, à compléter. Le retrait manuel reste possible avec --remove.
REFUSED_INSIDE = ("HITLER", "NAZI", "FUCK", "NIGGER", "NIGGA", "NEGRE", "BOUGNOUL", "YOUPIN", "PEDOPHIL", "PUTAIN",
                  "SALOPE", "ENCULE", "CONNARD", "CONNASSE", "BATARD", "WHORE", "CUNT", "BITCH", "FAGGOT", "TARLOUZE",
                  "FOTZE", "SCHLAMPE", "ARSCHLOCH", "PUTTANA", "VAFFANCUL", "TROIA", "HOER", "PORN", "VIOLEUR", "RAPIST")
REFUSED_WORDS = {"PUTE", "PD", "CUL", "BITE", "CON", "SEX", "SEXE", "KKK", "SS", "FAG", "ASS", "NIQUE", "NTM", "FDP", "KUT"}
LEET = str.maketrans("0134578", "OIEASTB")


def decent(nickname):
    """Compare sans séparateurs, chiffres de substitution ni lettres répétées."""
    words = nickname.translate(LEET).replace("-", " ").split()
    joined = "".join(words)
    short = re.sub(r"(.)\1+", r"\1", joined)
    single = [re.sub(r"(.)\1+", r"\1", bad) for bad in REFUSED_INSIDE]
    if any(bad in joined for bad in REFUSED_INSIDE) or any(bad in short for bad in single):
        return False
    return not REFUSED_WORDS & {*words, joined}


# Vitesse maximale du moteur, en descente.
FASTEST = 37


class Board:
    def __init__(self, path):
        self.lock = threading.Lock()
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.execute("""CREATE TABLE IF NOT EXISTS scores(
            id INTEGER PRIMARY KEY, run TEXT NOT NULL, board TEXT NOT NULL,
            nickname TEXT NOT NULL, style TEXT NOT NULL, value INTEGER NOT NULL)""")
        self.db.execute("CREATE INDEX IF NOT EXISTS ranking ON scores(run,board,value)")
        self.db.commit()

    @staticmethod
    def order(board):
        # Au chrono, le plus petit temps gagne. Aux sauts, le plus de points.
        return "value ASC, id ASC" if board == "time" else "value DESC, id ASC"

    def _top(self, run, board):
        rows = self.db.execute(
            f"SELECT id,nickname,style,value FROM scores WHERE run=? AND board=? ORDER BY {self.order(board)} LIMIT ?",
            (run, board, TOP)).fetchall()
        return rows

    def top(self, run, board):
        with self.lock:
            return [dict(nickname=i, style=s, value=v) for _, i, s, v in self._top(run, board)]

    def add(self, run, board, nickname, style, value):
        """Renvoie le rang obtenu, ou None si le score n'entre pas dans le tableau."""
        with self.lock, self.db:
            known = self.db.execute("SELECT 1 FROM scores WHERE run=? LIMIT 1", (run,)).fetchone()
            if not known and self.db.execute("SELECT COUNT(DISTINCT run) FROM scores").fetchone()[0] >= MAX_RUNS:
                return None
            new = self.db.execute("INSERT INTO scores(run,board,nickname,style,value) VALUES(?,?,?,?,?)",
                                  (run, board, nickname, style, value)).lastrowid
            keep = [row[0] for row in self._top(run, board)]
            marks = ",".join("?" * len(keep))
            self.db.execute(f"DELETE FROM scores WHERE run=? AND board=? AND id NOT IN ({marks})", (run, board, *keep))
            return keep.index(new) + 1 if new in keep else None

    def remove(self, nickname):
        """Modération : efface toutes les lignes d'un pseudo."""
        with self.lock, self.db:
            return self.db.execute("DELETE FROM scores WHERE nickname=?", (nickname,)).rowcount


class Limiter:
    """Envois par adresse, en mémoire vive seulement et oubliés après une minute."""
    def __init__(self, count=12, period=60):
        self.count, self.period = count, period
        self.seen, self.lock = {}, threading.Lock()

    def allow(self, who, now=None):
        now = time.monotonic() if now is None else now
        with self.lock:
            self.seen = {k: v for k, v in self.seen.items() if v[-1] > now - self.period}
            recent = [t for t in self.seen.get(who, []) if t > now - self.period]
            if len(recent) >= self.count:
                return False
            self.seen[who] = recent + [now]
            return True


def check(entry):
    """Valide un envoi. Lève ValueError avec un motif court."""
    if not isinstance(entry, dict) or set(entry) != {"run", "board", "nickname", "style", "value", "length"}:
        raise ValueError("format")
    run, board, nickname, style = (entry[k] for k in ("run", "board", "nickname", "style"))
    value, length = entry["value"], entry["length"]
    if not all(isinstance(x, str) for x in (run, board, nickname, style)) or not all(type(x) is int for x in (value, length)):
        raise ValueError("format")
    if not RUN.fullmatch(run) or board not in ("time", "jumps") or style not in STYLES:
        raise ValueError("format")
    if not NICKNAME.fullmatch(nickname) or not decent(nickname):
        raise ValueError("pseudo")
    if not 1 <= length <= 60_000:
        raise ValueError("score")
    if board == "time" and not length * 1000 / FASTEST <= value <= 3_600_000:
        raise ValueError("score")
    # Au plus un saut de 3 s tous les 40 m : large, mais borne les envois absurdes.
    if board == "jumps" and not 1 <= value <= 365 * (length // 40 + 1):
        raise ValueError("score")
    return run, board, nickname, style, value


def handler(board, limiter):
    class Handler(BaseHTTPRequestHandler):
        server_version, sys_version = "scores", ""
        timeout = 10

        def reply(self, status, body):
            data = json.dumps(body, separators=(",", ":")).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *_):
            pass

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path == "/healthz":
                return self.reply(200, {"ok": True})
            query = parse_qs(url.query)
            run, kind = query.get("run", [""])[0], query.get("board", ["time"])[0]
            if url.path != PATH:
                return self.reply(404, {"error": "introuvable"})
            if not RUN.fullmatch(run) or kind not in ("time", "jumps"):
                return self.reply(400, {"error": "format"})
            self.reply(200, {"scores": board.top(run, kind)})

        def do_POST(self):
            # Derrière Caddy, la dernière adresse ajoutée est celle vue par le proxy.
            who = self.headers.get("X-Forwarded-For", self.client_address[0]).split(",")[-1].strip()
            size = self.headers.get("Content-Length", "")
            if self.path != PATH:
                return self.reply(404, {"error": "introuvable"})
            if not size.isdigit() or int(size) > 512:
                self.close_connection = True
                return self.reply(413, {"error": "taille"})
            body = self.rfile.read(int(size))
            if not limiter.allow(who):
                return self.reply(429, {"error": "patience"})
            try:
                entry = check(json.loads(body))
            except (ValueError, UnicodeDecodeError, RecursionError) as error:
                reason = str(error)
                return self.reply(400, {"error": reason if reason in ("pseudo", "score") else "format"})
            rank = board.add(*entry)
            self.reply(200, {"rank": rank, "scores": board.top(entry[0], entry[1])})

    return Handler


def main():
    board = Board(os.environ.get("SCORES_DB", "/data/scores.sqlite"))
    if len(sys.argv) == 3 and sys.argv[1] == "--remove":
        print(board.remove(sys.argv[2]), "ligne(s) effacée(s)")
        return
    ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PORT", "8099"))), handler(board, Limiter())).serve_forever()


if __name__ == "__main__":
    main()
