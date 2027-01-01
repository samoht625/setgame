#!/usr/bin/env python3
"""Capture App Store screenshots from a booted simulator.

Serves made-up players and results from a local stand-in for the API, so no
request reaches setdaily.app. Needs a Debug build of the app. --landscape
rotates the simulator with `xcrun devicectl` (Xcode 27 or later).

    ios/scripts/capture_screenshots.py --udid <UDID> --app <SetDaily.app> --out shots
    ios/scripts/capture_screenshots.py --udid <UDID> --app <SetDaily.app> --out shots \
        --scenes 01-puzzle,02-start --landscape
"""
import argparse
import datetime
import itertools
import json
import os
import shutil
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

BUNDLE = "app.setdaily.ios"
DAY = datetime.date(2026, 12, 29)
NUMBER = 66
ME = "me"
NEXT_AT = "2099-01-01T08:00:00Z"

PUZZLE = [("PlumFinch", 48), ("QuietComet", 55), ("PixelHeron", 64), ("AmberLynx", 64),
          ("SaffronJay", 67), ("RustyKoi", 77), ("CobaltNewt", 101), ("MapleFox", 102),
          ("CedarWren", 109), ("MossyOwl", 116)]
DAILY = [("MossyOwl", 130), ("MapleFox", 140), ("QuietComet", 160), ("PixelHeron", 170),
         ("TealOtter", 176), ("RustyKoi", 185), ("AmberLynx", 190), ("PlumFinch", 201),
         ("LinenMoth", 216)]


def third(a, b):
    a, b, out, place = a - 1, b - 1, 1, 1
    for _ in range(4):
        out += ((6 - a % 3 - b % 3) % 3) * place
        a, b, place = a // 3, b // 3, place * 3
    return out


def sets_in(board):
    return sorted([a, b, c] for a, b, c in itertools.combinations(sorted(board), 3) if third(a, b) == c)


class Rng:
    def __init__(self, seed):
        self.state = seed

    def next(self):
        m = 0xFFFFFFFF
        self.state = (self.state + 0x6D2B79F5) & m
        t = self.state
        t = ((t ^ (t >> 15)) * (t | 1)) & m
        t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & m)) & m
        return t ^ (t >> 14)

    def shuffle(self, items):
        items = list(items)
        for i in range(len(items) - 1, 0, -1):
            j = self.next() % (i + 1)
            items[i], items[j] = items[j], items[i]
        return items


def puzzle_board():
    rng = Rng(20261229)
    while True:
        board = rng.shuffle(range(1, 82))[:12]
        if len(sets_in(board)) == 6:
            return board


class Deal:
    def __init__(self, seed):
        self.rng = Rng(seed)
        self.deck = self.rng.shuffle(range(1, 82))
        self.board = []
        self.draw(12)
        self.ensure()

    def draw(self, n):
        self.board += self.deck[:n]
        del self.deck[:n]

    def ensure(self):
        while len(self.board) < 18 and not sets_in(self.board) and self.deck:
            self.draw(3)
        if len(self.board) >= 18 and not sets_in(self.board):
            self.deck = self.rng.shuffle(self.board + self.deck)
            self.board = []
            self.draw(12)
            while len(self.board) < 18 and not sets_in(self.board) and self.deck:
                self.draw(3)

    def claim(self, cards):
        if len(self.board) >= 15:
            self.board = [c for c in self.board if c not in cards]
        else:
            for c in cards:
                if self.deck:
                    self.board[self.board.index(c)] = self.deck.pop(0)
                else:
                    self.board.remove(c)
        self.ensure()


def play(seed, limit=99, pick=0):
    deal, claims = Deal(seed), []
    while len(claims) < limit and (options := sets_in(deal.board)):
        cards = options[pick % len(options)]
        deal.claim(cards)
        claims.append(cards)
    return deal, claims


def deal_seed():
    """A deal with 15 cards on the table after four claims."""
    for seed in range(1, 5000):
        deal, _ = play(seed, 4)
        if len(deal.board) == 15:
            return seed


BOARD = puzzle_board()
SEED = deal_seed()


def stats(difficulty, best=48, median=104):
    return {"count": 13, "best_ms": best * 1000, "median_ms": median * 1000,
            "p25_ms": (median - 30) * 1000, "p75_ms": (median + 50) * 1000, "difficulty": difficulty}


def entry(name, seconds, replay=False, player=None):
    return {"player_id": player or name.lower(), "display_name": name,
            "elapsed_ms": seconds * 1000, "replay": replay}


def ago(seconds):
    t = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seconds)
    return t.strftime("%Y-%m-%dT%H:%M:%SZ")


def day(back=0):
    return (DAY - datetime.timedelta(days=back)).isoformat()


ARCHIVE = [("easy", 39, "hard", 403), ("hard", 115, "medium", 295), ("easy", 61, "easy", 138),
           ("easy", 46, "hard", 495), ("hard", 101, "hard", 242), ("medium", 77, "easy", 262),
           ("easy", None, "easy", None), ("easy", 141, "medium", 310), ("medium", 88, "easy", 205),
           ("hard", None, "medium", 276), ("easy", 52, "hard", 388), ("medium", 70, "easy", None),
           ("easy", 44, "medium", 250), ("hard", 132, "easy", 190)]


def summary(kind, back, difficulty, seconds):
    return {"kind": kind, "number": NUMBER - back, "date": day(back), "stats": stats(difficulty),
            "played_elapsed_ms": seconds * 1000 if seconds else None}


class Api:
    scene = ""

    def status(self, kind):
        done = self.scene in ("04-results", "05-daily-results", "compare")
        puzzle = kind == "puzzle"
        rows = [entry(n, s, replay=not puzzle) for n, s in (PUZZLE if puzzle else DAILY)]
        me = {"attempted": done, "resumable": False, "streak": 7 if done else 6}
        if puzzle:
            me["yesterday"] = {"kind": "puzzle", "date": day(1), "number": NUMBER - 1, "elapsed_ms": 39000,
                               "rank": 5, "total": 11, "percentile": 45, "streak": 6}
        if done:
            rank, seconds = (5, 64) if puzzle else (3, 153)
            rows.insert(rank - 1, entry("JuniperLynx", seconds, replay=not puzzle, player=ME))
            me["result"] = {"display_name": "JuniperLynx", "elapsed_ms": seconds * 1000, "rank": rank,
                            "total": 13, "streak": 7, "replay": not puzzle,
                            "marks": "hhhhmhh" if puzzle else "gggygggggyggygggggrygyy"}
        return {"date": day(), "number": NUMBER, "next_at": NEXT_AT, "total": 13,
                "stats": stats("medium") if puzzle else stats("easy", 130, 190),
                "leaderboard": rows, "me": me}

    def answer(self, method, path, query):
        head = {"date": day(), "number": NUMBER, "next_at": NEXT_AT}
        if path == "/api/me":
            return {"signed_in": False, "player_id": ME, "player_key": "k",
                    "display_name": "JuniperLynx", "two_card_mode": False}
        if path in ("/api/puzzle", "/api/daily"):
            return self.status(path.rsplit("/", 1)[1])
        if path == "/api/puzzle/games":
            found = [{"cards": c, "t_ms": 4000 + i * 5000} for i, c in enumerate(sets_in(BOARD)[:2])]
            return {**head, "game_id": "g", "cards": BOARD, "started_at": ago(11), "found": found}
        if path == "/api/daily/games":
            _, claims = play(SEED, 4)
            events = [{"type": "claim", "cards": c, "t_ms": 4000 + i * 4000} for i, c in enumerate(claims)]
            return {**head, "seed": SEED, "rules_version": 1, "game_id": "d", "started_at": ago(18),
                    "resumed": True, "events": events}
        if path == "/api/daily/compare":
            def run(name, rank, seconds, pick):
                _, claims = play(SEED, pick=pick)
                step = seconds * 1000 // len(claims)
                return {"display_name": name, "rank": rank, "elapsed_ms": step * len(claims),
                        "claims": [{"cards": c, "t_ms": step * (i + 1)} for i, c in enumerate(claims)]}
            return {"date": day(), "number": NUMBER, "seed": SEED,
                    "me": run("JuniperLynx", 3, 153, 0), "them": run("MossyOwl", 1, 130, 1)}
        if path == "/api/solo/games":
            return {"game_id": "s", "seed": SEED, "rules_version": 1}
        if path == "/api/solo/leaderboard":
            return {"period": query.get("period", ["daily"])[0], "entries": [entry(n, s) for n, s in DAILY]}
        if path == "/api/solo/personal_bests":
            return {k: entry("JuniperLynx", s, player=ME)
                    for k, s in (("daily", 170), ("weekly", 150), ("monthly", 140), ("all_time", 128))}
        if path == "/api/archive":
            rows = [{"date": day(i), "puzzle": summary("puzzle", i, p, ps), "daily": summary("daily", i, d, ds)}
                    for i, (p, ps, d, ds) in enumerate(ARCHIVE, 1)]
            return {"page": 1, "pages": 1, "rows": rows}
        if path.startswith("/api/archive/"):
            kind, number = path.split("/")[3:5]
            back = NUMBER - int(number)
            p, ps, d, ds = ARCHIVE[back - 1]
            return {"kind": kind, "number": int(number), "date": day(back), "cards": BOARD, "seed": SEED,
                    "sets": sets_in(BOARD), "stats": stats(p if kind == "puzzle" else d), "total": 13,
                    "leaderboard": [{"rank": i, "display_name": n, "elapsed_ms": s * 1000}
                                    for i, (n, s) in enumerate(PUZZLE, 1)]}
        return {"ok": True} if method != "GET" else None


API = Api()


class Handler(BaseHTTPRequestHandler):
    def respond(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        url = urlparse(self.path)
        body = API.answer(self.command, url.path, parse_qs(url.query))
        data = json.dumps(body if body is not None else {"error": "not_found"}).encode()
        self.send_response(200 if body is not None else 404)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Player-Id", ME)
        self.send_header("X-Player-Key", "k")
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PATCH = do_DELETE = respond

    def log_message(self, *args):
        pass


SCENES = {
    "01-puzzle": ["-AutoStartPuzzle", "-ScreenshotPicks"],
    "02-start": [],
    "03-daily-deal": ["-StartTab", "daily", "-AutoStartDaily", "-ScreenshotPicks"],
    "04-results": [],
    "05-daily-results": ["-StartTab", "daily"],
    "06-archive": ["-OpenArchive"],
}
EXTRA = {
    "practice": ["-StartTab", "practice"],
    "settings": ["-OpenSettings"],
    "compare": ["-StartTab", "daily", "-ScreenshotCompare"],
    "archive-play": ["-OpenArchive", "-ScreenshotArchivePlay"],
}


def simctl(*args, **kwargs):
    return subprocess.run(["xcrun", "simctl", *args], check=True, capture_output=True, text=True, **kwargs).stdout


def rotate(udid, orientation):
    """Turn the simulated device. iPadOS refuses an app's own request to rotate."""
    if udid == "booted":
        devices = json.loads(simctl("list", "devices", "booted", "-j"))["devices"]
        udid = next((d["udid"] for group in devices.values() for d in group), udid)
    done = subprocess.run(["xcrun", "devicectl", "device", "orientation", "set", "--device", udid, orientation],
                          capture_output=True, text=True)
    return done.returncode == 0


# App Store Connect rejects PNGs with an alpha channel, which simctl always writes.
DROP_ALPHA = """
ObjC.import('AppKit');
function run(argv) {
  var image = $.NSBitmapImageRep.imageRepWithContentsOfFile(argv[0]);
  var w = image.pixelsWide, h = image.pixelsHigh;
  var flat = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(
    null, w, h, 8, 3, false, false, $.NSDeviceRGBColorSpace, 0, 32);
  $.NSGraphicsContext.saveGraphicsState;
  $.NSGraphicsContext.setCurrentContext($.NSGraphicsContext.graphicsContextWithBitmapImageRep(flat));
  image.drawInRect($.NSMakeRect(0, 0, w, h));
  $.NSGraphicsContext.restoreGraphicsState;
  if (!flat.representationUsingTypeProperties(4, $()).writeToFileAtomically(argv[0], true)) throw 'write failed';
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--udid", default="booted")
    parser.add_argument("--app", required=True)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--scenes", default=",".join(SCENES), help=", ".join([*SCENES, *EXTRA]))
    parser.add_argument("--landscape", action="store_true")
    parser.add_argument("--window", help="Draw the app in a window of this size, such as 600x900")
    parser.add_argument("--size", help="Scale to WIDTHxHEIGHT, such as 2048x2732, and drop the alpha channel")
    parser.add_argument("--wait", type=float, default=6)
    parser.add_argument("--serve", metavar="SCENE", help="Only serve the API for one scene on port 8765")
    args = parser.parse_args()

    server = ThreadingHTTPServer(("127.0.0.1", 8765 if args.serve else 0), Handler)
    if args.serve:
        API.scene = args.serve
        server.serve_forever()
    threading.Thread(target=server.serve_forever, daemon=True).start()

    args.out.mkdir(parents=True, exist_ok=True)
    simctl("install", args.udid, args.app)
    simctl("ui", args.udid, "appearance", "light")
    simctl("status_bar", args.udid, "override", "--time", "9:41", "--dataNetwork", "wifi",
           "--wifiMode", "active", "--wifiBars", "3", "--batteryState", "charged", "--batteryLevel", "100")
    cache = Path(simctl("get_app_container", args.udid, BUNDLE, "data").strip()) / "Library/Caches/SetDailyCache"
    env = {**os.environ, "SIMCTL_CHILD_SETDAILY_API_BASE_URL": f"http://127.0.0.1:{server.server_port}"}

    extra, suffix = [], ""
    rotated = rotate(args.udid, "landscapeLeft" if args.landscape else "portrait")
    if args.landscape:
        if not rotated:
            extra.append("-ScreenshotLandscape")  # Older Xcode: ask from inside the app.
        suffix += "-landscape"
    if args.window:
        extra += ["-ScreenshotWindow", args.window]
        suffix += f"-{args.window}"

    for scene in args.scenes.split(","):
        API.scene = scene
        subprocess.run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], capture_output=True)
        shutil.rmtree(cache, ignore_errors=True)
        simctl("launch", args.udid, BUNDLE, *{**SCENES, **EXTRA}[scene], *extra, env=env)
        time.sleep(args.wait)
        shot = args.out / f"{scene}{suffix}.png"
        simctl("io", args.udid, "screenshot", str(shot))
        if args.size:
            width, height = args.size.split("x")
            subprocess.run(["sips", "-z", height, width, str(shot)], check=True, capture_output=True)
            subprocess.run(["osascript", "-l", "JavaScript", "-e", DROP_ALPHA, str(shot.resolve())],
                           check=True, capture_output=True)
        print(shot, flush=True)


if __name__ == "__main__":
    main()
