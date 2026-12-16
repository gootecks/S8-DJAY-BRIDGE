"""Interactive loopback fixture for #220. See rig-replay.md before using --rig."""

import argparse
import asyncio
import json
import os
import sys
import tempfile
import time
from contextlib import closing
from datetime import UTC
from pathlib import Path
from uuid import uuid4

from djaykit.osc.mix import Mixes
from djaykit.osc.motion import Motion
from djaykit.osc.recorder import Store
from djaykit.osc.resolver import Resolver
from djaykit.osc.stream import _parse_tag
from djaykit.store import db
from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

TRACKS = [
    {"id": key, "title": title, "artist": "Replay", "duration_sec": 300}
    for key, title in [
        ("anchor", "Glass Horizon"),
        ("club", "Paper Comet"),
        ("other", "Replacement"),
    ]
]
LIBRARY = Resolver(TRACKS)
ROWS = [
    {
        "track_id": "club",
        "title": "Paper Comet",
        "source": "local",
        "availability": "available",
        "played_after": 2,
        "similarity": 0.85,
    },
    {
        "track_id": "radio",
        "title": "Paper Comet",
        "source": "soundcloud",
        "availability": "unknown",
        "key_step": 0,
    },
    {
        "track_id": "last",
        "title": "Night Ferry",
        "source": "local",
        "availability": "available",
        "intro_bars": 16,
    },
]
# Paired first beats from practice-20261211-180658, deck bars 83–85 and 67–69.
TIMES = [(229.60802, 176.53426), (232.39455, 179.19696), (235.18658, 181.8649)]
STEPS = {"coach": 0, "advance": 1, "wrap": 2, "missing": 2}


def coach_frames():
    frames = {}
    for deck in json.loads(Path(__file__).with_name("rig-replay-coach.json").read_text()):
        number = deck["deck"]
        for step, offset in STEPS.items():
            fields = deck["coach"].copy()
            fields["bar"] += offset
            fields["bar_in"] += offset
            fields["bars_to_next"] -= offset
            if step == "missing":
                for key in ("next", "bars_to_next", "audible", "line_fader"):
                    del fields[key]
                # Keep the ordinary transport state (B paused) for the boundary check.
                frames[step, number] = {"coach": fields}
            else:
                frames[step, number] = {**deck, "coach": fields}
    return frames


COACH_FRAMES = coach_frames()


class Replay:
    def __init__(self, store, sidecar):
        self.mixes = Mixes(store)
        self.motion = Motion(None)
        self.sidecar = sidecar
        self.published = None
        self.step = "tags"
        self.generation = 1
        self.clients = set()

    def track(self, deck):
        if deck == 1:
            if self.step == "eject":
                return None
            if self.step == "replace":
                return TRACKS[2]
        return TRACKS[deck - 1]

    def identity(self, deck):
        track = self.track(deck)
        if track is None:
            return None, 0
        match, score = LIBRARY.resolve(
            track["title"], track["artist"], track["duration_sec"]
        )
        return match["id"], score

    def frame(self, kind, **fields):
        return json.dumps(self.motion.frame(kind, time.monotonic(), **fields))

    def deck(self, number, with_coach):
        track = self.track(number)
        playing = number == 1 and self.step not in ("pause", "tags")
        fields = {
            "deck": number,
            "transition": "snapshot",
            "observation_age_ms": 0,
            "change_age_ms": 0,
            "load_generation": self.generation if number == 1 else 1,
            "loaded": bool(track),
            "playing": playing if track else None,
            "state": ("playing" if playing else "paused") if track else "unloaded",
            "playing_source": "observed" if track else None,
            "phase": None,
            "time": None,
            "title": track and track["title"],
            "artist": track and track["artist"],
            "duration": track and track["duration_sec"],
            "track_id": self.identity(number)[0],
            "identity": "resolved" if track else "missing",
            "loop_active": None,
            "loop_in": None,
            "loop_out": None,
        }
        if self.step in STEPS:
            fields["time"] = TIMES[STEPS[self.step]][number - 1]
            fields.update(COACH_FRAMES[self.step, number])
            if not with_coach:
                del fields["coach"]
        return self.frame("deck", **fields)

    def rows(self):
        for row in self.mixes.store.con.execute(
            "SELECT id, at, track_a, track_b FROM osc_tags ORDER BY id"
        ):
            print(*row)

    async def handle(self, ws):
        if ws.request.path != "/v2" or self.step == "disconnect":
            await ws.close()
            return
        with_coach = ws.request.headers.get("X-DJ-Rig-Coach") == "1"
        self.clients.add(ws)
        print("Connected; Coach:", with_coach)
        try:
            await ws.send(self.frame("source", state="receiving", observation_age_ms=0))
            while self.step != "disconnect":
                if self.step != "stop":
                    for deck in (1, 2):
                        if deck == 1 and self.step == "stale":
                            continue
                        await ws.send(self.deck(deck, with_coach))
                try:
                    payload = await asyncio.wait_for(ws.recv(), 0.1)
                except TimeoutError:
                    continue
                request = _parse_tag(payload, 2)
                if request and self.step == "tags":
                    tag = self.mixes.tag(time.time(), request, self)
                    self.mixes.store.con.commit()
                    self.rows()
                    await ws.send(
                        self.frame(
                            "tag_ack",
                            request_id=request,
                            tag_id=tag,
                            at=self.mixes.tag_time(tag),
                        )
                    )
        except ConnectionClosed:
            pass
        finally:
            self.clients.remove(ws)
            print("Disconnected")

    def export(self, reorder):
        rows = [ROWS[1], ROWS[2], ROWS[0]] if reorder else ROWS
        doc = {
            "schema": "next-up/1",
            "revision": uuid4().hex,
            "references": [{"track_id": "anchor", "rows": rows}],
        }
        self.sidecar.parent.mkdir(parents=True, exist_ok=True)
        data = json.dumps(doc).encode()
        with tempfile.TemporaryDirectory(dir=self.sidecar.parent) as staging:
            new = Path(staging) / "next-up.json"
            new.write_bytes(data)
            if self.published is None:
                os.link(new, self.sidecar)  # Never overwrite an existing export.
            else:
                self.check_owner()
                os.replace(new, self.sidecar)
            self.published = data

    def check_owner(self):
        if self.sidecar.is_symlink() or self.sidecar.read_bytes() != self.published:
            self.published = None
            raise RuntimeError("Sidecar changed externally; leaving it alone")

    def withdraw(self):
        if self.published is not None:
            self.check_owner()
            self.sidecar.unlink()
            self.published = None

    async def command(self, step):
        if step == "rows":
            self.rows()
            return
        if step in ("rank", "reorder"):
            self.export(step == "reorder")
        elif step == "withdraw":
            self.withdraw()
        elif step not in STEPS and step not in (
            "tags",
            "disconnect",
            "replace",
            "pause",
            "eject",
            "stale",
            "stop",
        ):
            print("Unknown command:", step)
            return
        before = self.track(1)
        self.step = step
        if self.track(1) != before:
            self.generation += 1
        if step == "disconnect":
            for ws in list(self.clients):
                await ws.close()
        print("State:", step)


async def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--rig", action="store_true", help="use DJ Rig's port and sidecar path"
    )
    args = parser.parse_args()
    folder = Path(tempfile.mkdtemp(prefix="rig-replay-"))
    sidecar = (
        Path.home() / "Library/Application Support/DJRig" if args.rig else folder
    ) / "next-up.json"
    print("Replay directory:", folder)
    with closing(db.connect(folder / "tags.db")) as con:
        replay = Replay(Store(con, UTC, "replay", time.time(), echo=False), sidecar)
        async with serve(
            replay.handle,
            "127.0.0.1",
            10002 if args.rig else 0,
            origins=[None],
            max_size=4096,
            close_timeout=0.5,
        ) as server:
            print(
                "Listening:",
                server.sockets[0].getsockname()[1],
                "State: tags",
                flush=True,
            )
            try:
                while line := await asyncio.to_thread(sys.stdin.readline):
                    if line.strip() == "quit":
                        break
                    await replay.command(line.strip())
            finally:
                replay.withdraw()
                replay.mixes.store.end(time.time())
                con.commit()


if __name__ == "__main__":
    asyncio.run(main())
