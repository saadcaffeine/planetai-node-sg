"""GET /calibrate: off, the gates, a pair that is shown, a bad entry that costs only itself, a refusal, a station
reference, and that the route only reads.

Run: PACKS_DIR=packs PYTHONPATH=app python3 tests/test_calibrate_routes.py
The mounted module (what app/packs.py::routers() loaded) has `q` and `_now` replaced: the answers come from fake rows
shaped as db.q returns them (a datetime as its ISO string). Nothing here opens a database.
"""
import os
import time
from datetime import datetime, timedelta, timezone

os.environ.update(PACKS_DIR="packs", ADMIN_TOKEN="admin-tok", NODE_LAT="-8.8", NODE_LON="115.1",
                  DATABASE_URL="postgresql://unused/never-connected")
os.environ.pop("NODE_TZ", None)

try:
    from fastapi.testclient import TestClient
except ImportError:
    print("calibrate routes: skipped (pip install -r app/requirements.txt)")
    raise SystemExit(0)

import settings  # noqa: E402
ROWS = {"PACKS_ENABLED": "", "SHARE_LEVEL": "open", "CALIBRATE_PAIRS": ""}
settings._cache = {"at": time.time() + 1e9, "rows": ROWS}

import main  # noqa: E402
import packs  # noqa: E402

RT = packs.ROUTES["calibrate"]
NOW = datetime(2026, 11, 22, 12, tzinfo=timezone.utc)
RT._now = lambda: NOW
SEEN, ARGS = [], []
M = 1 / 111320                                   # a degree of latitude is 111320 m: this many degrees is a metre


def sensor(sid, source="own", dm=0.0, lat=-8.8, indoor=False, meta=None):
    return {"sensor_id": sid, "source": source, "name": sid.upper(), "lat": None if lat is None else lat + dm * M,
            "lon": None if lat is None else 115.1, "indoor": indoor, "kind": "sensor", "meta": meta or {}}


DB = {"a": sensor("a"), "b": sensor("b", dm=30), "far": sensor("far", dm=812), "nocoord": sensor("nocoord", lat=None),
      "st": sensor("st", source="baliairdispatch", dm=20, meta={"network": "AQICN", "official": True, "from_index": True}),
      "mute": sensor("mute", source="mute", dm=10), "c": sensor("c", dm=500), "d": sensor("d", dm=520),
      "lst": sensor("lst", dm=25, meta=["not", "a", "dict"]),
      "r1": sensor("r1", dm=900, indoor=True), "r2": sensor("r2", dm=910, indoor=True)}   # two rooms, 10 m apart
ROLE = [{"source": s, "metric": "pm25", "unit": "µg/m³"} for s in ("own", "baliairdispatch")] + [{"source": "own", "metric": "humidity", "unit": "%"}]
STATS = [{"sensor_id": i, "source": "own", "name": i.upper(), "lat": DB[i]["lat"], "lon": DB[i]["lon"], "indoor": DB[i]["indoor"],
          "metric": m} for i in ("a", "b", "c", "d", "r1", "r2") for m in ("humidity", "pm25")]   # humidity sorts first
X = lambda h: 5 + (h * 7) % 11                   # noqa: E731  a sensor that moves, so a line can be fitted
HOURS = [NOW - timedelta(hours=h) for h in range(1, 30 * 24)]


FROZEN = []   # the hour the reference froze at, while a test wants one


def q(sql, *args):
    SEEN.append(sql)
    s = " ".join(sql.split())
    if "FROM sensors WHERE sensor_id" in s:
        return [DB[i] for i in args[0] if i in DB]
    if "FROM channel_roles" in s:
        return ROLE
    if "FROM sensors s JOIN stats" in s:
        return STATS
    if "FROM readings_1h" in s:
        ids, _, start, end = args
        ARGS.append((start, end))
        assert end <= NOW and (end - start) <= timedelta(days=RT.core.READ_DAYS) + timedelta(seconds=1), (start, end)
        out = []
        for i, t in enumerate(HOURS):
            if start <= t < end:
                v = X(i)
                for sid in ids:
                    stuck = FROZEN and sid != ids[0] and t >= FROZEN[0]
                    out.append({"sensor_id": sid, "bucket": t.isoformat(), "mean": 12.0 if stuck else v if sid == ids[0] else 2 + 1.5 * v})
        return out
    raise AssertionError(s)


RT.q = q
c = TestClient(main.app)
H = {"Authorization": "Bearer admin-tok"}
get = lambda: c.get("/calibrate", headers=H)     # noqa: E731

# ---- off: nothing asked
r = get()
OFF = {"state": "off", "rows": [], "pick_metres": 10, "sensors": [{"id": "a", "name": "A", "metric": "pm25", "near": {"id": "b", "name": "B", "metres": 30, "station": False}}, {"id": "b", "name": "B", "metric": "pm25", "near": {"id": "a", "name": "A", "metres": 30, "station": False}},
                                                             {"id": "c", "name": "C", "metric": "pm25", "near": {"id": "d", "name": "D", "metres": 20, "station": False}}, {"id": "d", "name": "D", "metric": "pm25", "near": {"id": "c", "name": "C", "metres": 20, "station": False}}]}
assert r.status_code == 200 and r.json() == OFF, r.text
assert not any("readings" in s for s in SEEN), "off reads no hour"
print("  a blank key answers off, reads no hour, and lists each outdoor sensor with its nearest (no rooms)")

# ---- the gates
ROWS["CALIBRATE_PAIRS"] = "a b pm25 2026-10-01"
ROWS["PACKS_ENABLED"] = "forecast"
assert get().status_code == 404, "the pack left out of PACKS_ENABLED is a 404"
ROWS["PACKS_ENABLED"] = ""
assert c.get("/calibrate").status_code in (401, 403), "in no share list: a household on open does not get it"
print("  404 while the pack is left out, and not on any share list")

# ---- one good pair
r = get()
assert r.status_code == 200, r.text
j = r.json()
assert j["state"] == "ok" and len(j["rows"]) == 1, j
row = j["rows"][0]
assert row["shown"] is True and row["why"] is None, row
assert row["corrected"] == round(2 + 1.5 * row["measured"], 2), row
assert row["reference"] == {"id": "b", "name": "B", "own": True, "network": None, "official": None, "from_index": None}
assert row["metres"] == 30 and row["line"]["b"] == 1.5 and row["line"]["a"] == 2.0 and row["unit"] == "µg/m³", row
assert row["sensor"] == {"id": "a", "name": "A"} and row["since"] == "2026-10-01" and row["until"] is None
assert row["checked"]["corrected"] == 0.0 and row["checked"]["measured"] > 0 and row["paired_hours"] > 168, row
assert row["hour"] and row["last_paired"] and j["sensors"] == [{"id": "c", "name": "C", "metric": "pm25", "near": {"id": "d", "name": "D", "metres": 20, "station": False}}, {"id": "d", "name": "D", "metric": "pm25", "near": {"id": "c", "name": "C", "metres": 20, "station": False}}], j["sensors"]
assert j["pick_metres"] == 10
print("  one good pair: the line, the checks, the corrected number; a and b leave the list, c and d stay (pm25, not humidity)")

# ---- the hours read stop at the start of the current hour, whatever `until` says
RT._now = lambda: NOW + timedelta(minutes=30)
del ARGS[:]
row = get().json()["rows"][0]
assert ARGS and all(end == NOW for _, end in ARGS), ("the still-filling hour is never read", ARGS)
ROWS["CALIBRATE_PAIRS"] = "a b pm25 2026-10-01 2026-11-18"
row = get().json()["rows"][0]
assert row["shown"] is True and row["hour"] == (NOW - timedelta(hours=1)).isoformat(), row
assert row["last_paired"] < "2026-11-19", row
RT._now = lambda: NOW
print("  hours are read up to the start of the current hour, and an until inside the 7 days still shows the newest finished hour")

# ---- a reference stuck on one value for two days: kept on the line from before, and the row says which side
ROWS["CALIBRATE_PAIRS"] = "a b pm25 2026-10-01"
FROZEN.append(NOW - timedelta(hours=48))
row = get().json()["rows"][0]
del FROZEN[:]
assert row["stuck"] == "reference" and row["shown"] is True and row["line"]["a"] == 2.0 and row["line"]["b"] == 1.5, row
assert row["last_paired"] == (NOW - timedelta(hours=49)).isoformat(), row
assert get().json()["rows"][0]["stuck"] is None
assert "CASE WHEN min = max THEN max ELSE mean END AS mean" in " ".join(RT.HOURLY.split()), "an hour that never moved reads its own value"
print("  a reference stuck for two days stops being paired where it froze, and the row names the side")

# ---- a reference whose meta is not a dict
ROWS["CALIBRATE_PAIRS"] = "a lst pm25 2026-10-01"
r = get()
assert r.status_code == 200 and r.json()["rows"][0]["reference"]["network"] is None \
    and r.json()["rows"][0]["reference"]["official"] is None and r.json()["rows"][0]["reference"]["from_index"] is None, r.text
print("  a meta that is not a dict reads as empty")

# ---- a bad entry costs only itself
ROWS["CALIBRATE_PAIRS"] = "a b pm25 2026-10-01; nonsense; a b pm25 2026-10-02"
r = get()
rows = r.json()["rows"]
assert r.status_code == 200 and len(rows) == 3, r.text
assert rows[0]["shown"] is True
assert rows[1] == {"entry": "nonsense", "shown": False, "why": {"reason": "malformed", "problem": "fields"}}, rows[1]
assert rows[2] == {"entry": "a b pm25 2026-10-02", "shown": False, "why": {"reason": "malformed", "problem": "duplicate"}}, rows[2]
print("  a malformed entry and a duplicate are rows of their own, in order, and the first still answers")

# ---- a refusal reads no hours
ROWS["CALIBRATE_PAIRS"] = "a far pm25 2026-10-01"
del SEEN[:]
row = get().json()["rows"][0]
assert row["why"] == {"reason": "refused", "test": "apart", "metres": 812} and row["shown"] is False and row["metres"] == 812, row
assert not [s for s in SEEN if "readings_1h" in s], "a refused pair asks for no hours"
print("  sensors 812 m apart are refused before any hour is read")

# ---- a source with no pm25 channel names itself
ROWS["CALIBRATE_PAIRS"] = "mute a pm25 2026-10-01; a ghost pm25 2026-10-01"
rows = get().json()["rows"]
assert rows[0]["why"] == {"reason": "refused", "test": "no-channel", "side": "sensor", "source": "mute"}, rows[0]
assert rows[1]["why"] == {"reason": "refused", "test": "unknown", "side": "reference"} and rows[1]["reference"]["own"] is False \
    and rows[1]["reference"]["name"] is None and rows[1]["reference"]["network"] is None, rows[1]
print("  a refusal for a missing channel carries the source, a mistyped id has no name or network")

# ---- a station as the reference, a sensor with no coordinates
ROWS["CALIBRATE_PAIRS"] = "a st pm25 2026-10-01; nocoord b pm25 2026-10-01"
rows = get().json()["rows"]
assert rows[0]["reference"] == {"id": "st", "name": "ST", "own": False, "network": "AQICN", "official": True,
                                "from_index": True}, rows[0]
assert rows[0]["shown"] is True, rows[0]
assert rows[1]["metres"] is None and rows[1]["why"] is None and rows[1]["shown"] is True, rows[1]
print("  a station reference carries its network, and a sensor with no coordinates is accepted")

# ---- the same twice, then off
ROWS["CALIBRATE_PAIRS"] = "a b pm25 2026-10-01"
assert get().json() == get().json(), "worked out on each call, the same each time"
ROWS["CALIBRATE_PAIRS"] = ""
assert get().json() == OFF
print("  the same twice, and off again as soon as the key is blank")

# ---- the route only reads
assert SEEN and all(" ".join(s.split()).startswith("SELECT") for s in SEEN), "a query that is not a SELECT"
print("calibrate routes: every check passed")
