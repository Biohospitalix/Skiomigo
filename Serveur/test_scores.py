import json
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

from scores import PATH, Board, Limiter, check, handler

RUN = "giant.v2.abc123"


def entry(**changes):
    return {"run": RUN, "board": "time", "nickname": "GLISSE 73", "style": "alpine", "value": 82_000, "length": 1052, **changes}


class Rules(unittest.TestCase):
    def test_ranking(self):
        board = Board(":memory:")
        for i in range(14):
            board.add(RUN, "time", "AAA", "alpine", 90_000 - i * 100)
            board.add(RUN, "jumps", "BBB", "snowboard", 100 + i)
        times = [s["value"] for s in board.top(RUN, "time")]
        self.assertEqual(times, sorted(times))
        self.assertEqual((len(times), times[0]), (10, 88_700))
        self.assertEqual(board.top(RUN, "jumps")[0]["value"], 113)
        self.assertEqual(board.add(RUN, "time", "ZZZ", "monoski", 80_000), 1)
        self.assertIsNone(board.add(RUN, "time", "ZZZ", "monoski", 99_000))
        # À égalité, le premier arrivé garde sa place.
        self.assertEqual(board.add(RUN, "time", "YYY", "alpine", 80_000), 2)
        self.assertEqual(board.db.execute("SELECT COUNT(*) FROM scores").fetchone()[0], 20)
        self.assertEqual(board.top("giant.v2.ff", "time"), [])
        self.assertEqual(board.remove("ZZZ"), 1)

    def test_refusals(self):
        check(entry())
        check(entry(board="jumps", value=975))
        check(entry(run="superg.v2.0f"))
        check(entry(run="giant.v5.0f"))
        check(entry(run="giant.v4.0f"))
        check(entry(run="giant.v3.0f"))
        # Le filtre ne doit pas gêner les pseudos ordinaires.
        for name in ("CONSTANCE", "CULOZ", "MASSIF", "ASSIA", "YETI-38", "JO", "SUSSEX", "BITERROIS"):
            check(entry(nickname=name))
        bad = [entry(nickname="jgr"), entry(nickname="J"), entry(nickname="A" * 13),
               entry(nickname=" AB"), entry(nickname="<B>"), entry(nickname="PUT3"), entry(nickname="F-U-C-K"),
               entry(nickname="H1TTLLER"), entry(nickname="LE CUL"), entry(value=1000), entry(value=True),
               entry(value=82.5), entry(board="x"), entry(run="giant.v2.'; DROP"), entry(style="luge"), entry(run="luge.v2.0f"), entry(length=0),
               entry(board="jumps", value=99_999), {**entry(), "lat": 45.2}, [], None]
        for value in bad:
            with self.assertRaises(ValueError, msg=value):
                check(value)

    def test_limit(self):
        limiter = Limiter(2, 60)
        self.assertEqual([limiter.allow("a", 1), limiter.allow("a", 2), limiter.allow("a", 3)], [True, True, False])
        self.assertTrue(limiter.allow("b", 3))
        self.assertTrue(limiter.allow("a", 70))
        self.assertEqual(set(limiter.seen), {"a"})


class Web(unittest.TestCase):
    def setUp(self):
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), handler(Board(":memory:"), Limiter(4)))
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def call(self, path, body=None):
        data = None if body is None else body if isinstance(body, bytes) else json.dumps(body).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(self.base + path, data=data), timeout=5) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def test_round_trip(self):
        status, body = self.call(PATH, entry())
        self.assertEqual((status, body["rank"]), (200, 1))
        self.assertEqual(self.call(f"{PATH}?run={RUN}&board=time")[1]["scores"],
                         [{"nickname": "GLISSE 73", "style": "alpine", "value": 82_000}])
        self.assertEqual(self.call(f"{PATH}?run=..&board=time")[0], 400)
        self.assertEqual(self.call("/etc/passwd")[0], 404)
        self.assertEqual(self.call(PATH, b"x" * 600)[0], 413)
        self.assertEqual(self.call(PATH, b"{")[0], 400)
        self.assertEqual(self.call(PATH, entry(nickname="KKK"))[1]["error"], "pseudo")
        self.assertEqual(self.call(PATH, entry())[0], 200)
        self.assertEqual(self.call(PATH, entry())[0], 429)
        self.assertEqual(self.call("/healthz")[0], 200)


if __name__ == "__main__":
    unittest.main()
