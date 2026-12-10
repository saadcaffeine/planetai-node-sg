"""run_rules in ALERT_ENGINE=rules, shadow and events, without importing app main (importing it starts a second MQTT
client). Parses app/main.py, takes run_rules' source, execs it against fakes. A typo must behave as rules.
Run: python3 tests/test_run_rules_modes.py
"""
import ast
import contextlib
import pathlib

src = pathlib.Path(__file__).resolve().parent.parent / "app" / "main.py"
tree = ast.parse(src.read_text())
fns = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in ("run_rules", "rule_text", "_event_keyboard")]
code = compile(ast.Module(body=fns, type_ignores=[]), "run_rules", "exec")

import sys  # noqa: E402
sys.path.insert(0, str(src.parent))
import actions  # noqa: E402 — _event_keyboard reads the wire's own button words
import buttons as buttons_mod  # noqa: E402 — run_rules reads a rule's buttons column through it
import json  # noqa: E402

# heat/old is replaced by the engine (its pack has a kinded rule); trust/other is not, and keeps sending in events mode
OLD = {"id": "heat/old", "sql": "OLD_SQL", "message": "old {x}", "level": "act"}
OTHER = {"id": "trust/other", "sql": "OTHER_SQL", "message": "other {x}", "level": "act"}
KINDED = {"id": "heat/kinded", "sql": "KINDED_SQL", "message": "k", "level": "act", "kind": "sustained"}


class Msg:
    def __init__(self, send, level="act"):
        self.send = send
        self.event = type("E", (), {"level": level, "id": 7, "issue": "heat"})()


answers = []   # what each send names for an answer on Reticulum (channels.reticulum_answers), newest run only


def run(mode, buttons=False, house=True, rules=None, enq=None):
    sqls, notified, ran, kbs = [], [], [], []
    answers.clear()

    class Cur:
        def execute(self, sql, *a):
            sqls.append(sql)

        def fetchone(self):
            return {"id": 1} if sqls[-1].startswith("INSERT") else None

    class Con:
        def cursor(self):
            return contextlib.nullcontext(Cur())

        def transaction(self):
            return contextlib.nullcontext()

    @contextlib.contextmanager
    def db():
        yield Con()

    class NS:
        pass

    packs, index, events_pg, settings, log = NS(), NS(), NS(), NS(), NS()
    packs.load_rules = lambda: rules or [OLD, OTHER, KINDED]
    packs.emit = lambda *a: None          # Home Assistant and any other hook: a pack since 22 Oct
    index.run_ro = lambda cur, sql: (sqls.append(sql), [{"sensor_id": "s", "x": 1}])[1]
    events_pg.candidates = lambda rule, rows: ["cand"]
    events_pg.run = lambda cur, cands, m, now: (ran.append((cands, m)),
                                                [(Msg(True), "engine says"), (Msg(False), "held one"), (Msg(True), None)])[1]
    settings.get = lambda k, d=None: mode if k == "ALERT_ENGINE" else d
    settings.num = lambda k, d=0: 1 if (k == "TELEGRAM_BUTTONS" and buttons) else d
    log.warning = log.info = lambda *a: None
    sent_levels = []
    g = dict(packs=packs, index=index, events_pg=events_pg, settings=settings, log=log, db=db, _act=actions,
             notify=lambda lvl, text, keyboard=None, home="", answer="": (notified.append(text), sent_levels.append(lvl),
                                                                        kbs.append(keyboard), answers.append(answer)),
             _alert_home=lambda issue: "",
             run_report=lambda cur: None, _quiet=lambda lvl: False, LOCALE=lambda: "en", _local_now=lambda: "now")
    def _enq(cur, rule, row, sid, now):
        if enq is not None:
            enq.append((rule["id"], dict(row), sid))
        return True
    g.update(feeds=type("F", (), {"enqueue": staticmethod(_enq)}), buttons=buttons_mod, json=json, placewords=type("P", (), {"is_house": staticmethod(lambda: house), "swap": staticmethod(lambda t, loc: t)}))
    exec(code, g)
    g["run_rules"]()
    return sqls, notified, ran, kbs


for mode in ("rules", "typo", "", None):
    sqls, notified, ran, kbs = run(mode)
    assert "KINDED_SQL" not in sqls, (mode, "a kinded rule's SQL ran")
    assert not ran, (mode, "event engine ran")
    assert notified == ["old 1", "other 1"], (mode, notified)
print("  rules (and a typo, empty): kinded rules never run their SQL, no event engine, every old rule sent")

sqls, notified, ran, kbs = run("shadow")
assert "KINDED_SQL" in sqls and "OLD_SQL" in sqls
assert notified == ["old 1", "other 1"], notified
assert sum(s.startswith("INSERT") for s in sqls) == 2, "only the old rules write alerts rows"
assert ran == [(["cand"], "shadow")], ran
print("  shadow: kinded rule runs, writes no alerts row, sends nothing; engine called once in shadow; old rule still sent")

sqls, notified, ran, kbs = run("events")
assert "KINDED_SQL" in sqls and "OLD_SQL" in sqls and "OTHER_SQL" in sqls
assert ran == [(["cand"], "events")], ran
assert sum(s.startswith("INSERT") for s in sqls) == 2, "both old rules still record an alerts row"
assert "old 1" not in notified, "an old rule of a pack the engine replaces is recorded, not sent"
assert notified == ["other 1", "engine says"], notified
assert kbs == [None, None], "no bot, no buttons: TELEGRAM_BUTTONS=0 sends every message bare (SPEC_alerts §7)"
assert answers == ["1", "e7"], f"a rule's message is answered by its alert id, an event's by e and its id: {answers}"
print("  events: the engine's sent messages go out (held and text-less ones do not); old heat/air rules are recorded,")
print("          not sent; rules of packs the engine does not replace send as before")

sqls, notified, ran, kbs = run("events", buttons=True)
assert notified == ["other 1", "engine says"], notified
assert kbs[0] is None, "the buttons are for event messages, not for a pack rule the engine does not replace"
assert [[(b["text"], b["callback_data"]) for b in row] for row in kbs[1]] == \
    [[("Done", "ev:7:acted"), ("Not now", "ev:7:acknowledged"), ("Doesn't fit", "ev:7:dismissed")]], \
    f"the event's message carries the wire's three words and the bot's contract: {kbs[1]}"
print("  events + bot: the engine's message rides the three buttons, the rule's own message goes bare")

sqls, notified, ran, kbs = run("events", buttons=True, house=False)
assert notified == ["other 1", "engine says"] and kbs == [None, None], f"a community node sends no buttons: {kbs}"
print("  events + bot on a community node: every message goes bare, nobody is asked to answer")

# a rule with a `feed:` block queues its line after the alerts row; `feed_only` never sends, and a private node skips it
FEED = {"id": "fire/f", "sql": "F_SQL", "message": "m {x}", "level": "act", "feed": {"name": "fire", "en": "x"}}
ONLY = {"id": "air/f_only", "sql": "O_SQL", "message": "m", "level": "act", "feed_only": True, "feed": {"name": "air", "en": "x"}}
enq = []
sqls, notified, ran, kbs = run("rules", house=False, rules=[FEED, ONLY], enq=enq)
assert [e[0] for e in enq] == ["fire/f", "air/f_only"] and enq[0][2] == "s", enq
assert notified == ["x"], f"a feed_only rule is never sent, and a community node says the feed line, not the household message: {notified}"
assert sum(s.startswith("INSERT") for s in sqls) == 2
sqls, notified, ran, kbs = run("rules", house=True, rules=[ONLY], enq=(enq := []))
assert not enq and not notified and not sqls, "a feed_only rule on a private node writes nothing and does not run"
print("  feed block: queued after the alerts row; feed_only records at info, never sends; a private node skips it")
