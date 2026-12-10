"""GET /calibrate: each sensor a keeper put beside a better one, corrected against it while the line is closer.

Mounted by app/packs.py::routers() and answered 404 while PACKS_ENABLED lists packs and not this one; with
CALIBRATE_PAIRS blank (the pack's switch) it answers state "off" with no rows, and still lists the sensors a pair
could be named for. In no `share:` list. Nothing is
stored but that one setting: the line, the checks and the verdict are worked out here, on each call, by
calibrate_core.py. The route only reads.
"""
from __future__ import annotations

import importlib.util
import os
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

from fastapi import APIRouter

import packs
import settings
import sources
from db import q

router = APIRouter()

_spec = importlib.util.spec_from_file_location("planetai_pack_calibrate_core", Path(__file__).with_name("calibrate_core.py"))
core = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(core)  # type: ignore[union-attr]

SENSORS = "SELECT sensor_id, source, name, lat, lon, indoor, kind, meta FROM sensors WHERE sensor_id = ANY(%s)"
ROLES = "SELECT source, metric, unit FROM channel_roles WHERE role = 'ambient' AND comparable"
NEAR = """SELECT DISTINCT s.sensor_id, s.source, s.name, s.lat, s.lon, s.indoor, st.metric
  FROM sensors s JOIN stats st ON st.sensor_id = s.sensor_id
  WHERE s.kind = 'sensor' AND s.lat IS NOT NULL AND s.lon IS NOT NULL"""
# an hour whose readings never moved gives that reading itself, not avg()'s float of it: a channel stuck on 0.1 must
# read 0.1 in every hour for calibrate_core._stuck to see one value
HOURLY = """SELECT sensor_id, bucket, CASE WHEN min = max THEN max ELSE mean END AS mean FROM readings_1h
  WHERE sensor_id = ANY(%s) AND metric = %s AND bucket >= %s AND bucket < %s"""


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _r(v):
    return None if v is None else round(float(v), 2)


def _midnight(d: date) -> datetime:
    return datetime.combine(d, time(), timezone.utc)


def _metres(a, b):
    if a and b and None not in (a["lat"], a["lon"], b["lat"], b["lon"]):
        return sources.metres(a["lat"], a["lon"], b["lat"], b["lon"])
    return None


def _sensors(roles, station_sources, taken):
    """Every outdoor sensor of this node with its nearest sensor or station sharing a metric, however far. The page
    offers a pair only within core.PICK_METRES; further off it says how far, and that one of the two has to move."""
    by = {}
    for r in q(NEAR):
        if (r["source"], r["metric"]) in roles:
            by.setdefault(r["sensor_id"], []).append(r)
    out = []
    for x, xs in sorted(by.items()):
        a = xs[0]
        # outdoors only: 40 m indoors is another room, and a position cannot tell rooms apart (node #1, 24 Nov 2026)
        if a["source"] in station_sources or a["indoor"]:
            continue
        mine = {r["metric"] for r in xs}
        # ponytail: pm25 first because it is the only metric this was measured on; a row per metric if that changes
        metric = "pm25" if "pm25" in mine else sorted(mine)[0]
        if (x, metric) in taken:
            continue
        near = None
        for y, ys in by.items():
            b = ys[0]
            # a station's indoor flag is the archive's guess, so only two of the node's own sensors are held to it
            if y == x or metric not in {r["metric"] for r in ys} or (b["indoor"] and b["source"] not in station_sources):
                continue
            m = _metres(a, b)
            if near is None or m < near["metres"]:
                near = {"id": y, "name": b["name"], "metres": m, "station": b["source"] in station_sources}
        if near:
            near["metres"] = round(near["metres"])
        out.append({"id": x, "name": a["name"], "metric": metric, "near": near})
    return out


# ponytail: worked out on every call; hold it for the hour if a node names dozens of pairs
@router.get("/calibrate")
def calibrate():
    text = (settings.get("CALIBRATE_PAIRS", "") or "").strip()
    roles = {(r["source"], r["metric"]): r["unit"] for r in q(ROLES)}
    station_sources = {p["source"] for p in packs.stations()}
    if not text:
        return {"state": "off", "rows": [], "sensors": _sensors(roles, station_sources, set()), "pick_metres": core.PICK_METRES}
    now, tz = _now(), os.getenv("NODE_TZ") or "UTC"
    entries = core.parse_pairs(text, now.astimezone(ZoneInfo(tz)).date())
    ids = sorted({i for e in entries if e["pair"] for i in (e["pair"].sensor, e["pair"].reference)})
    have = {r["sensor_id"]: r for r in q(SENSORS, ids)} if ids else {}
    rows, taken = [], set()
    for e in entries:
        p = e["pair"]
        if p is None:
            rows.append({"entry": e["entry"], "shown": False, "why": {"reason": "malformed", "problem": e["problem"]}})
            continue
        s, ref = have.get(p.sensor), have.get(p.reference)
        taken |= {(p.sensor, p.metric), (p.reference, p.metric)}   # the reference is the better one: never offered to correct
        metres = _metres(s, ref)
        meta = (ref or {}).get("meta")
        meta = meta if isinstance(meta, dict) else {}
        row = {"entry": e["entry"], "sensor": {"id": p.sensor, "name": (s or {}).get("name")},
               "reference": {"id": p.reference, "name": (ref or {}).get("name"),
                             "own": bool(ref) and ref["source"] not in station_sources,
                             "network": meta.get("network"), "official": meta.get("official"), "from_index": meta.get("from_index")},
               "metric": p.metric, "unit": roles.get((s["source"], p.metric)) if s else None,
               "metres": None if metres is None else round(metres), "since": p.since.isoformat(),
               "until": p.until.isoformat() if p.until else None,
               "measured": None, "corrected": None, "hour": None, "line": None, "paired_hours": 0, "last_paired": None,
               "checked": None, "shown": False, "why": None, "stuck": None}
        why = core.refuse(p, s, ref, station_sources, roles, metres)
        if why:
            row["why"] = {"reason": "refused", **why}
            if why["test"] == "no-channel":
                row["why"]["source"] = (s if why["side"] == "sensor" else ref)["source"]
            rows.append(row)
            continue
        # finished hours only: the still-filling one is never read. paired() clips the pairs to until, so the
        # sensor's own newest finished hour is "measured" whatever until says
        end = now.replace(minute=0, second=0, microsecond=0)
        start = max(_midnight(p.since - timedelta(days=1)), end - timedelta(days=core.READ_DAYS))
        x, y = {}, {}
        for h in q(HOURLY, [p.sensor, p.reference], p.metric, start, end):
            if h["mean"] is not None:
                (x if h["sensor_id"] == p.sensor else y)[datetime.fromisoformat(h["bucket"])] = h["mean"]
        w = core.work(p, x, y, now, tz)
        if x:
            newest = max(x)
            row["measured"], row["hour"] = _r(x[newest]), newest.isoformat()
        if w["line"]:
            row["line"] = {"a": _r(w["line"]["a"]), "b": _r(w["line"]["b"]), "hours": w["line"]["hours"]}
        if w["checked"]:
            row["checked"] = {"days": w["checked"]["days"], "measured": _r(w["checked"]["measured"]),
                              "corrected": _r(w["checked"]["corrected"])}
        row.update(paired_hours=w["paired_hours"], shown=w["shown"], stuck=w["stuck"],
                   last_paired=w["last_paired"].isoformat() if w["last_paired"] else None,
                   why=w["why"] and {k: v.isoformat() if isinstance(v, date) else v for k, v in w["why"].items()})
        if w["shown"] and x:
            row["corrected"] = _r(core.correct(w["line"]["a"], w["line"]["b"], x[max(x)], w["floor0"]))
        rows.append(row)
    return {"state": "ok", "rows": rows, "sensors": _sensors(roles, station_sources, taken), "pick_metres": core.PICK_METRES}
