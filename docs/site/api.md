# HTTP API
<!-- checked: v0.93.0 -->

Every node exposes the same API on port 8080. The dashboard, the `planetai` command, the MCP tools, a NAS pulling backups, Home Assistant and a parent node are all clients of it, and none of them has a private path in. A request carries a token as `Authorization: Bearer <token>` or carries nothing, and the `SHARE_LEVEL` setting decides what a request with nothing may read.

The port is published on every interface of the host (`APP_PORT`, default 8080); Postgres listens on `127.0.0.1:5432` only. The node speaks plain HTTP, the tailnet encrypts the hop, and the [sharing page](sharing.md) says what to do on a network that is not a tailnet. Answers are JSON unless a route says otherwise. A request that asks for gzip, as every browser does, gets JSON, scripts and styles above 1 kB compressed; `/mcp`, the `/ask` stream, the backups and the images are sent as they are.

## Access rules

A request is trusted when it comes from loopback or carries a household token: `ADMIN_TOKEN`, `BACKUP_TOKEN` or `ACT_TOKEN`. An untrusted request is checked against the allowlist for the current `SHARE_LEVEL` and gets 403 when its path is not on it. The handler then makes its own token check, if it has one. Each route below names its class.

| Class | Who is answered |
|---|---|
| `public` | Anyone, at every `SHARE_LEVEL`. |
| `open` | Loopback or a household token; anyone else only at `SHARE_LEVEL=open`. |
| `token` | Loopback or a household token. |
| `admin` | `ADMIN_TOKEN` only, from loopback too. |
| `pull` | `ADMIN_TOKEN` or `BACKUP_TOKEN`, the read-only token for a NAS. |
| `act` | Loopback with no token; from anywhere else `ACT_TOKEN` or `ADMIN_TOKEN`. |
| `children` | `AGGREGATE_TOKEN`, which a parent gives its children. It opens `POST /aggregates`, `POST /events`, `POST /place/maps/received` and `POST /place/photos/received` and nothing else. |

The `off` allowlist, the default, is `/`, `/ui`, `/workbench`, `/tester`, `/health`, `/llms.txt`, `/settings`, `/export`, `/presence`, `/nodes`, `/offers` and anything under `/static/`. The `open` allowlist adds `/stats`, `/sensors`, `/observations`, `/alerts`, `/series`, `/sparks`, `/rho`, `/cells`, `/packs`, `/packs/all`, `/trust`, `/nearby`, `/forecast`, `/index/place`, `/energy`, `/earth`, `/earth/change.png`, `/earth/year.png`, `/earth/wall.png`, `/earth/frame.png`, `/report/latest`, `/readings`, `/reach`, `/shape`, `/effect`, `/history`, `/exports`, `/sources`, `/ask`, `/ask/status`, `/docs/search`, `/geo/cell`, `/learned/place`, `/wall`, `/weekly`, and anything under `/exports/`, `/issues`, `/sources/` or `/ground/`. The pack routes among them (`/offers`, `/nearby`, `/forecast`, `/index/place`, `/energy`, `/supply` and the `/earth` paths) are put there by their pack's `pack.yaml` (`share:`). Any other value counts as `off`. The lists match the path whatever the method, so at `open` an anonymous `POST /readings` reaches the handler and gets 401. A path with no route also gets 403.

Tokens travel in the `Authorization` header only, never in a query string, and are compared in constant time. `ADMIN_TOKEN` is in `.env`, the other three in settings, and `planetai ui` prints them. An optional `X-Agent` header names the caller; `PUT /settings` writes it to the ledger.

Loopback is the socket's peer address, never a header: `X-Forwarded-For` is not read, so a proxy in front of the node does not make its clients loopback. Inside Docker that is the node's own MCP tools and a shell in the container. A browser on the machine hosting the node arrives from the Docker bridge and is treated like any other client on the network.

An untrusted caller gets less, in four ways:

- Room names: each local sensor's `room`, `name` and `source_name` become `Room A`, `Room B`, `Sensor 1` and so on, in every field and sentence. Alert sentences written under older names are left out: `/alerts` answers `text: null` and `buttons: null`, and so do the alert texts in `/issues`.
- Positions: nothing finer than the node's resolution-8 cell: `/health` and `/export` carry its centre, the household's own sensors in `/sensors`, `/stats` and `/issues` stand there (a child's at its own cell's centre), and other sensors are rounded to 3 decimals. `/earth` gives the cell's centre too, and cuts its pictures and numbers around it. `/forecast` carries the exact point and is `open`, while `/place/geojson` and most `/geo/` routes are `token`.
- Private values: a channel a pack declares `private`, such as the counts of what a home keeps, is in `/readings`, `/history`, `/series`, `/sparks` and `/observations` only for `ADMIN_TOKEN`, and in `/stats` for `ADMIN_TOKEN`, `ACT_TOKEN` or loopback. A request carrying `X-Agent` never gets one.
- Who answered: the `actor` and `note` of every answer in `/issues` are null.
- Indoor sensors on a community node: a request with no token and not from this machine never reads a room. Every JSON answer drops the indoor sensors, and the node answers 503 `{"error": "the node is starting; try again in a moment"}`, `/health` aside, until it has read its indoor sensors once. At `SHARE_LEVEL=open` such a request also reads `GET /place/reading` and `GET /supply`, which a house keeps to its own screens.

Timestamps are ISO 8601 with an offset: `NODE_TZ` for what comes from the database, UTC for what the node stamps itself (`last_poll`, `generated`, `as_of`, `observed_at`).

## Errors

The middlewares answer `{"error": "..."}`. A share-level 403 names the level and the path, and says the fix when there is one:

```json
{"error": "this node is set to SHARE_LEVEL=off, so /alerts answers only this machine or a request carrying a token. Set SHARE_LEVEL to open in the dashboard's Set up view to let anything on your network read it."}
```

For a path no level opens it ends "No share level opens this one, so it always needs a token from anywhere but the node itself." `/mcp` without the admin token is 401 `{"error": "the agent surface needs Authorization: Bearer <ADMIN_TOKEN>"}`.

Some routes are a pack's, served from `packs/<id>/routes.py`: `/forecast` (forecast), `/nearby` (nearby), `/index/place` (index), `/energy` (energy), `/predict` (predict), `/earth`, `/earth/change.png`, `/earth/year.png` and `/earth/wall.png` (earth), `/earth/frame.png` (earth-engine), `/hydro` (hydro), `/supply` (supply), `/calibrate` (calibrate), every `/captures` route and `/species` (eyes), and `/things` and `/offers` (things). While its pack is off on the node, such a route answers 404 `{"detail": "the <pack> pack is off on this node"}`.

Handlers answer `{"detail": "..."}`. The token checks:

| Check | Token not set on the node | Wrong or missing in the request |
|---|---|---|
| `admin` | 403 ``ADMIN_TOKEN is not set in .env; run `planetai ui` to create one`` | 401 `bad or missing admin token` |
| `pull` | 403 `no BACKUP_TOKEN or ADMIN_TOKEN set on this node` | 401 `bad or missing token` |
| `act` | 403 ``no ACT_TOKEN or ADMIN_TOKEN set on this node; run `planetai ui` to create one`` | 401 `closing a loop from off this machine needs Authorization: Bearer <ACT_TOKEN>` |
| `children` | 403 `this node accepts no children: set AGGREGATE_TOKEN in .env and give it to them` | 401 `bad or missing Authorization: Bearer <AGGREGATE_TOKEN>` |

## Status

The routes a screen asks first, to know whether the node is up and which version and cell it is.

### GET /health
Access: public

What every screen in the house polls. Answers at every `SHARE_LEVEL` and never makes an outbound request of its own.

Returns `ok` (true once a poll has run), `node`, `node_id` (the short hash of this node's key, null without `NODE_KEY`), `node_key` (its public key, base64), `version`, `schema`, `uptime_s`, `lat`, `lon`, `position` (`cell` or `point`), `city`, `place` (`PLACE_NAME`, the node's name when it is empty), `kind` (`NODE_KIND`, `home` when unset), `polls`, `last_poll`, `last_error`, `ingested`, `errors` (each loop's last error), `locale`, `tz`, `cell` (`{id, res, edge_m, caption}`, null before setup), `docs`, `mcp` and `llms`. With their features on it adds `mesh` (`MQTT_HOST`), `direct` (`MQTT_HOST` with the smartcitizen pack on), `reticulum` (`RETICULUM_URL`), `parent` (`PARENT_API_URL`: `{node, at, sensors}`, the node this one's hourly means went to, when, and how many sensors; `node` is the parent's own name, given only to a reader this node trusts and null before the first push) and `release` (`{latest, current, newer, checked, asked}` from the hourly check, with `UPDATE_CHECK=on`). `schema` starts with `unreachable` when the database refuses the app, usually a wrong password after a reinstall; `planetai doctor` says why.

```json
{"ok": true, "node": "bayu-ungasan", "node_id": "cc5gqlek2e2rhfy6", "version": "v0.93.0", "schema": "0.69", "uptime_s": 86121,
 "lat": -8.825, "lon": 115.159, "position": "cell", "city": "bali", "polls": 287,
 "last_poll": "2026-10-20T08:35:02+00:00", "errors": {}, "locale": "id", "tz": "Asia/Makassar",
 "cell": {"id": "...", "res": 8}, "docs": "https://planetai.fab.city/docs/", "mcp": "/mcp", "llms": "/llms.txt"}
```

### GET /health/sources
Access: token

The sources every node needs, each running or not, and for each that is not, the one thing to do. `planetai doctor`, Set up and the MCP `health_check` all show it. The rows are `own-sensors`, `alerts` (Telegram), `nearby-stations`, `weather`, `satellite-air`, `backup` and `map`. `?backup_age=` passes the minutes since the newest dump where the backups really are (`-1` for none), as `planetai doctor` measures it on the host.

Returns `{ok, missing, sources: [{id, name, state, ok, minutes, age, detail, fix, setup, command, why}]}`. `state` is `ok`, `missing`, `quiet` (nothing inside its window), `waiting` (no poll finished yet), `na` or `elsewhere` (backups the container cannot see). A row with `ok: false` carries a `fix`, the Set up section it is in (`setup`) and the `planetai` command that does it.

### GET /llms.txt
Access: public

Plain text for an agent handed the node's address: the purpose, the version, the read routes, `/mcp` and what it needs, and the documentation's URLs. It says nothing about the house.

### GET /presence
Access: public

What the node announces about itself on Reticulum, read by the bridge container, which has no token. `{"enabled": false}` unless `RETICULUM_PRESENCE=1`, then `{enabled: true, node, cell, res, version, kind, id}`, with `cell` coarsened to `RETICULUM_PRESENCE_RES` (default 3, never finer than 6).

### GET /nodes
Access: public

The nodes the programme lists, from `registry.json` on the repository's `main`, read every hour. Returns `{read, from, nodes, error?}`, and each node has `name`, `id` (when it is listed with a key), `place`, `scale`, `operator`, `since`, `cell` and `ll` (`[lon, lat]` to one decimal). `UPDATE_CHECK=off` reads nothing and serves an empty list.

### GET /machine
Access: token

The machine under the node, read from `/proc` and `/sys`: `arch`, `system`, `cores`, `load`, `cpu_busy_pct`, `memory`, `container_memory`, `temperatures`, `uptime_s`, `python` and `database`. On macOS that is the container engine's virtual machine, and `seen_as` says so.

### GET /storage
Access: token

How much room the node takes: `database_bytes`, `readings`, `readings_last_7_days`, `bytes_per_reading`, `growth_bytes_per_day`, `out_bytes`, `exports_bytes`, `backups` (with `keep_days` from `BACKUP_KEEP`), `disk` and `days_left`, the free space less what backups will take, divided by the daily growth. Nothing is pruned, so the readings are what grows.

## Pages and files

The dashboard and the files it loads, sent with `cache-control: no-cache` so a screen follows the new version after `planetai update`.

### GET /
Access: public

The dashboard, the same as `/ui`.

### GET /ui
Access: public

The dashboard: the five doors by default, the older dashboard with `?layout=classic`, the phone page with `?layout=mobile` (or `walk`). All of them read the same routes with the same token.

### GET /workbench
Access: public

On a community or district node, the sensors workbench; on a private node (`home` or `business`) it redirects to `planetai.fab.city/sensors/` (308). It is a reduced copy of `planetai.fab.city/sensors/` that the dashboard shows as the Data door's Workbench tab (`/#data/workbench`, with `/flash`, `/test` or `/network` after it for one view). It flashes the Bayu and the Meshtastic radios, tests a board over USB, and draws the network this node hears from its `/health`, `/sensors`, `/readings` and `/nodes`, asking for the token when a read is refused. It runs with no internet: the flasher comes from `/static/vendor/esp-web-tools/`, and the firmware from the node's own copy under `/static/firmware/`, which the node refreshes every six hours while it is online. Until the first copy is made, the firmware comes from where the site reads it. Opened on its own, as the site's Connect button opens it, the page goes to `/#data/workbench` at the same view. Browsers only open a USB port where they count the page as secure, so flashing and USB tests work at `http://localhost:8080/` on the node machine. From another laptop on the LAN they work once that laptop's Chrome trusts the node's address: open `chrome://flags/#unsafely-treat-insecure-origin-as-secure`, paste the address exactly as the browser shows it (`http://192.168.1.20:8080`), choose Enabled and relaunch. The page shows this step with its own address filled in. Why this and not https: `docs/decisions/2026-10-27-serial-on-the-lan.md`. 404 when the build does not ship it.

### GET /tester
Access: public

The old address of the sensor bench. It redirects to `/workbench` (308).

### GET /static/{name}
Access: public

The files the dashboard cannot inline, by name only; any other name is 404 `no such asset`. The names are `node-ground.svg`, `jetbrains-mono-latin.woff2`, `FunnelSans-VariableFont_wght.ttf`, `Figtree-VariableFont_wght.ttf`, `Figtree-Italic-VariableFont_wght.ttf`, `dashboard.js`, `dashboard.css`, `d3.min.js`, `plot.umd.min.js`, `planetai-theme.css`, `tokens.css`, `signs.svg`, `kilometre-cells.json`, `learn.json`, `maplibre-gl.js`, `maplibre-gl.css`, `deck.gl.min.js`, `qrcode.js`, `mobile.html`, `mobile.js`, `walk.js`, `world-land-110m.json`, `docs_site.json`, and `board-catalog.json`, and `doors-<name>.js` for `load`, `nodegeo`, `core`, `fig`, `now`, `cake`, `draw`, `sheet`, `placemap`, `place`, `data`, `flow`, `wallmap`, `wall`, `node` and `setup`. `node-ground.svg` is drawn from `NODE_LAT` and `NODE_LON` when they are set, and `?variant=paper` draws it in the paper register.

### GET /static/vendor/esp-web-tools/{name}
Access: public

ESP Web Tools 10.4.0 (Apache-2.0), the workbench's flasher, kept in the node so it flashes offline. A private node answers 404. A flat file name in that one folder; anything else is 404.

### GET /static/firmware/{path:path}
Access: public

On a community or district node (a private node answers 404), the node's copy of the firmware the workbench flashes: `meshtastic/` as `planetai.fab.city/sensors/firmware/meshtastic/` publishes it, each binary checked against that release's `SHA256SUMS`, and `bayu/` as Making Sense Bali publishes it. Refreshed every six hours while a community node is online (a private node keeps no copy, and `UPDATE_CHECK=off` stops it everywhere), and an old build is deleted once nothing names it. A path outside the copy is 404.

### GET /static/fonts/jetbrains-mono-latin.woff2
Access: public

The mono font, at the fixed path `planetai-theme.css` asks for.

## Sensors and readings

These routes read what the node has measured, from the sensor list down to raw readings and hourly means.

### GET /sensors
Access: open

Every sensor this node reads, its position, and where its numbers come from: `sensor_id`, `source`, `name`, `room`, `source_name`, `lat`, `lon`, `indoor`, `local`, `custody`, `kind`, `scale`, `cadence`, `meta`. An untrusted caller gets no `room` or `source_name`, a lab or a station only where every point of the node's res-8 cell would have kept it, with a lab's `distance_km` measured from the cell's middle, and `meta` cut to `licence`, `attribution`, `model`, `dataset`, `network`, `note` and `corrected`. A `model` or `map` row stands, for that caller, at the centre of its own res-8 cell, which for a row taken at the node's own point is the point `/health` publishes. A `facility` row, a fab lab, keeps its public description too. An untrusted caller reads a child's sensors as `home-1/outdoor-1`, named `a home nearby · outdoor 1`, never the child's name or a kit number, and `/observations` names them the same way.

### PATCH /sensors/{sid}
Access: admin

Names the room a sensor is in: `{"room": "Kids"}`, at most 40 characters, or `null` to get the platform's own name back. The room becomes the sensor's `name` everywhere, the platform's name stays in `source_name`, and alerts already sent keep their words. Returns `{ok, sensor: {sensor_id, name, room, source_name}}`.

### GET /readings
Access: open

Raw readings, newest first, as `{ts, sensor_id, metric, value}`. Filters `?sensor_id=` and `?metric=`; `?limit=` 1 to 10000, default 200.

### POST /readings
Access: admin

A phone or a DIY pod on the LAN posts raw readings. The sensor becomes a local sensor, so its values can fire act-level alerts and enter live cells, and that is why this needs the admin token.

```json
{"sensor": {"sensor_id": "phone-abc", "source": "mobile", "name": "kitchen phone",
            "lat": -8.827, "lon": 115.157, "indoor": true, "meta": {}},
 "readings": [{"ts": "2026-10-20T08:30:00+00:00", "metric": "pm25", "value": 12.3}]}
```

Only `sensor.sensor_id` is required. `source` defaults to `contributor`, `indoor` to false, `ts` to now, and a duplicate `(sensor_id, metric, ts)` is ignored. Returns `{"accepted": <n>}`.

### GET /stats
Access: open

Rolling statistics per sensor and metric over 24 hours, for sensors only: `last`, `last_ts`, `silent_minutes`, `mean_15m`, `mean_1h` and `mean_24h`, with the sensor's `indoor`, `local`, `kind`, `scale`, `lat`, `lon` and `name`. Local first; slow sources are in `/observations`.

### GET /observations
Access: open

The latest value of each slow source and metric, up to now (a forecast hour still ahead is not one), such as a city statistic, a model point or a survey: `sensor_id`, `metric`, `value`, `ts`, `name`, `kind`, `scale`, `local`, `cadence`, `meta`. A reader without a token gets `meta` cut as `/sensors` cuts it. The distances a pack keeps here are measured from the middle of the node's res-8 cell: whole km for fires, stations, labs and the sea, the nearest 100 m for `nearest_*_m` and `river_m`.

### GET /trust
Access: open

One row per local sensor for the trust card: `{sensor_id, name, coverage_7d, frozen_channels, age_hours}`. `coverage_7d` is the share of the last 168 hours it reported in, and `frozen_channels` is how many of its channels the core rule `trust/channel_dead` names right now, from that rule's own SQL (a full day flat while the kit still talks, see [Alerts](alerts.md#trust)).

### GET /history
Access: open

Every reading of one metric from one sensor, oldest first, for series that are not hourly. `?sensor_id=` and `?metric=` are required, `?limit=` 1 to 5000 (default 500). Returns `[{ts, value}]`.

### GET /series
Access: open

Hourly means as aligned arrays: local indoor, everything outdoor, and the model (`cams-point`). `?metric=` (default `pm25`) and `?hours=` 1 to 168 (default 24). Returns `{metric, hours, buckets, indoor, outdoor, model}`, null where there is no data.

### GET /sparks
Access: open

Hourly means per sensor, on the same buckets and parameters as `/series`. Returns `{hours: [bucket, ...], series: {sensor_id: [mean or null, ...]}}`.

### GET /weekly
Access: open

The weekly sensor report, the same as the one in Grafana, for the Report tab in Data. `?metric=` (the node's own
when left out, `pm25` first), `?sensors=` up to twelve ids separated by commas, `?bad=` and `?high=` the two lines
(PM2.5 starts at 15 and 55, PM10 at 45 and 150: the WHO guideline and where ISPU turns unhealthy; any other metric at 15
and 55), `?weeks=` 1 to 12 (8), `?wk=` the start of the week to summarise (the last complete week when left out or
not in the window), `?lang=` `en` or `id`. Every answer has `{metric, metrics, sensors: [{id, label, source}], picked,
bad, high, weeks, words, full_day, t0, t1, week_starts, wk, wk_complete, shareable, index, area, node, parts}`.
`index` is the metric's ISPU breakpoints (PM2.5 and PM10) or null; `shareable` is true for a complete week of PM2.5 or
PM10, and `unit` is the metric's unit where the node knows it (` µg/m³` for those two). `parts` is empty until a sensor is picked; then it holds `weeks`, `badweeks`, `daily`, `baddays`, `hours` and
`days`, each as `{cols, rows}`, and the answer adds `summary` (each sensor's seven days of the chosen week, counted, bad,
band and edge, its bad days, days counted, verdict, highest hour and worst day, and an overview) and `bad_source`
(`who` when the bad line is the WHO's guideline for the metric, else `reader`). Without `ADMIN_TOKEN` only outdoor sensors are offered, by their
names, and a sensor that is not offered gets 400 with the same answer whether it exists or not.

### GET /reach
Access: open

How far back the node's own record goes, per kind of source: `[{kind, oldest, newest, buckets, sources, days}]`, from `readings_1h`.

### GET /shape
Access: open

The day this place usually has: one mean per local hour of day, over the whole record, indoor apart from outdoor. Only this node's own sensors (`local`) count.

`?metric=` (default `pm25`). Returns `{metric, days, first, last, hours, windows}`, each hour `{hour, indoor, outdoor, n}`. `windows` says what the record can support: `day` from 7 days, `week` from 14, `month` from 60, `year` from 365.

> **Careful.** At `SHARE_LEVEL=open` anyone on the network reads this house's indoor hours here.

## Issues

The one document a client draws. A page, a Telegram handler or a wall screen reads `/issues` and does no arithmetic of its own. The whole `/issues` prefix is on the `open` list and not on `off`, because it carries 15-minute means and alert texts.

### GET /issues
Access: open

Every issue this node declares, computed: state, values by distance, the line, attribution, a sentence in each locale, open alerts and series. Nothing in it came from a model. The order is `NODE_ISSUES`, and an issue the node does not watch appears with `watched: false`.

Returns `{schema: "issues-v0", order, undeclared, dropped, headline, as_of, lead, headline_rule, distances, labels, issues, stations, stations_silent, metrics, asks, digest, mesh, geometry, sections, events}`. The full key set is in `app/issues/engine.py`.

- `headline` is the issue of an open alert event, or else the one with the highest state; `lead.by` says which step picked it (`event`, `state`, `moved` or `order`).
- Each issue carries `state`, `reason`, `name`, `metric`, `unit`, `line`, `stack`, `series`, `buckets`, `readouts`, `provenance`, `trend`, `open_asks`, `sentence`, `title` and `tagline` (by locale), `asking` (what the house is asked about it now), `hero` (what the page draws when it leads), `about`, and `usual` with `usual_absent`.
- `stations` is every station with a position: its `read` (the 15-minute mean per metric) and its hourly `series`, both only for the metrics in `metrics`, at two decimals.
- `asks` is the act ledger: `acts` (every act-level alert, first line, with its `level`), `actions`, `levels` and `where`.
- `digest` holds a sentence per stage and locale, the ask pane's `prompts` and the `simple` paragraph.
- `sections` are the readouts enabled packs declare under `sections:`, such as the shipped `fire` and `surface-heat`.
- `events` is the alert events (see [Alerts](alerts.md)): the engine (`rules`, `shadow` or `events`), the button labels, the `open` events with `asking`, the `recent` ones and `sent_24h`.

### GET /issues/days
Access: open

Each issue hour by hour over several local days, by the same engine. `?days=` 1 to 90 (default 7) and `?locale=` `en`, `id` or `es`. For each issue: `distance`, `series` (room, yard, ring and region), `hours` (a title and tagline per hour), `provenance`, `per_day` (`date`, `over`, `read`, `of`) and `line`, plus the `events` of the window. Wire format `days-v0`.

### GET /issues/fixtures
Access: open

The snapshots this node ships: `{"fixtures": ["name", ...]}`.

### GET /issues/fixtures/{name}
Access: open

One shipped snapshot recomputed at the hour it was captured, which the dashboard reads with `?fixture=<name>`. 404 lists the names.

## Alerts and answers

The node asks and a person answers. Every client uses the same two routes, `GET /alerts` and `POST /actions`. Each answer is a row in the `actions` ledger, and ρ is counted from it.

### GET /alerts
Access: open

Alerts newest first, with the id `planetai act <id>` needs: `[{id, ts, rule_id, sensor_id, level, text, buttons, acted_at}]`. `buttons` is null, or the rows of buttons the rule asked with (`{text, value, stage, ask}` each, `text` and `ask` by locale). `?limit=` 0 to 1000 (default 50) and `?since_hours=` up to 2160 (0 is no bound). `acted_at` is the time of the first `acknowledged` or `acted` answer. A reader without a token gets every alert with `text` and `buttons` null.

### GET /actions
Access: token

Every answer a person gave, newest first: `[{ts, alert_id, stage, actor, note, choice}]`, where `choice` is the value of the button pressed, or null. `?limit=` up to 5000 (default 500), `?stage=` one stage (`settings` gives the node's own settings rows), and `?events=1` adds the answers to alert events with their `event_id`.

> **Careful.** The handler checks no token of its own, so `BACKUP_TOKEN` and `ACT_TOKEN` read the household's notes too.

### POST /actions
Access: act

A person closes the loop. From loopback it needs no token; from anywhere else `ACT_TOKEN` or `ADMIN_TOKEN`, so someone in the house can answer without the admin key and a NAS's token cannot write ρ.

```json
{"alert_id": 12, "stage": "acted", "actor": "ibu wayan", "note": "closed windows"}
```

| `stage` | What the row does |
|---|---|
| `acknowledged` | Somebody saw it. Counts for ρ |
| `acted` | Somebody did the thing. Counts for ρ and closes the alert |
| `decided` | Somebody said what they would do. Moves nothing |

An alert event is answered with `event_id` in place of `alert_id`: `{"event_id": 3, "stage": "dismissed", "actor": "made", "note": "ran the AC instead"}`. Done is `acted`, Not now `acknowledged`, Doesn't fit `dismissed`. Any other stage, or both ids, is 400, and an unknown alert or event is 404. A community node records no answer: a button, an event or any stage but `decided` is 409 `This is a community node: it sends feeds, and nobody answers its alerts here.`

An alert that asked with buttons takes `{"alert_id": 12, "choice": "good", "actor": "ibu wayan", "note": ""}`, where `choice` is the `value` of one of its buttons. The button sets the stage, and a `stage` sent beside it is ignored. A `choice` the alert did not offer is 400, and an alert older than 72 hours is 409 `this question has closed`. Each person's choice on an alert is one row: a repeat press writes nothing, and a later note from the same person replaces the earlier one. The node derives `measured` itself (see [`/rho`](#get-rho)). With `DECISION_REQUIRED=1`, an `acted` post is 409 until the alert has a `decided` row. `actor` is cut to 80 characters and `note` to 500. Returns `{"ok": true}`.

### POST /test-alert
Access: admin

Fires one act-level alert now through every channel, as `planetai test-alert` does. Returns `{"ok": true, "alert_id": <id>}`.

## Whether it worked

Only the node holds both the alert and the answer, so ρ is measured here.

### GET /rho
Access: open

The share of act-level alerts in the last 30 days that got an `acknowledged` or `acted` answer within 24 hours, over this node's alerts and its children's. See [rho](rho.md). Returns `{window_days, days_ago, alerts_act, acted, rho, median_minutes, funnel}`. `funnel` counts this node's own alerts by stage (`asked`, `acknowledged`, `acted`, `measured`), where an `acted` alert whose rule stayed silent for the next 48 hours counts as `measured`.

### GET /effect
Access: open

Per rule, how many acts were followed by the condition stopping, and how long recovery took. `?days=` up to 3650 (default 365). Returns `{window_hours: 48, days, rules: [{rule_id, acted, cleared, watch, hours, measured, already}]}`. `hours` is elapsed time and says nothing about cause.

## Reports

### GET /report/latest
Access: open

The last report the node wrote, sent or held: `{schema: "report-v0", id, ts, due_local, window_hours, depth, rung, text, sent, held_quiet, fallback_reason, note}`. Before the first, every key but `schema` and `note` is null. A reader without a token gets `text` null for a report written before the one-time cut recorded in `data_cuts`, or while none is recorded.

### GET /report/bundle
Access: pull

Every number the node has about a window, the document a report is written from. `?hours=` up to 168 (0, the default, means `REPORT_EVERY`). Returns `meta`, `series`, `observations`, `now`, `alerts`, `open_act`, `sensors_quiet`, `rho`, `previous`, `cells`, `rules`, `facility`, `health` and a key per pack that adds a block.

### POST /report/now
Access: admin

Writes and sends a report now; the next scheduled one still happens. Returns `{id, text, depth, rung, sent}`.

## Context

What surrounds the node's own numbers: other people's stations, the forecast, the satellite record, the buildings around the address.

### GET /nearby
Access: open

The ring of other people's stations around this node, from what is stored, so the page never waits on someone else's server. The stations come from every enabled pack that declares `stations:` (here `bali-air-dispatch`, within `BAD_RADIUS_KM`) and reported in the last 24 hours. Returns `{ring, stations, lowest, p25, median, p75, highest, nearest_km, mine, mine_sensors, radius_km, attribution, mine_minus_ring}`, each `ring` row with its `km`, `pm25` and `reporting`. Every `km` is whole km from the middle of the node's res-8 cell. `?audit=1` also asks each pack's archive for a verdict per station. A reader without a token gets only the stations every point of the node's cell would keep, each at three decimals, with the ring's figures worked out from those, and `?audit=1` answers it 403.

### GET /calibrate
Access: token

Each sensor a keeper put beside a better one in `CALIBRATE_PAIRS`, and whether the corrected number is shown. Returns `{state, rows, could}`. `state` is `off` while the setting is blank, with `rows` and `could` empty, and `ok` otherwise. Each row has `entry`, `sensor` and `reference` (`id`, `name`; the reference also has `own`, and `network`, `official` and `from_index` when it is a station), `metric`, `unit`, `metres` (null when either side has no coordinates), `since`, `until`, `measured` and `hour` (the sensor's latest finished hourly mean), `corrected`, `line` (`a`, `b`, `hours`), `paired_hours`, `last_paired`, `checked` (`days`, and the mean distance of the `measured` and the `corrected` hours over them), `shown`, `why` and `stuck` (`sensor` or `reference` while that side of an open pair has read one value for 24 hourly readings in a row, else null; such hours are not paired). `corrected` is filled only while `shown` is true. Otherwise `why.reason` is `refused` (with `test`: `unknown`, `not-a-sensor`, `sensor-is-station`, `no-channel` with the `source` that declares none, `indoor-outdoor` or `apart` with `metres`, and `side` when one side is at fault), `young`, `flat`, `measured-closer`, `not-a-tenth`, `withdrawn` (with `since`, the last day the two read together) or `no-hours`. An entry that does not parse is a row with only `entry`, `shown` and `why` (`malformed`, with `problem`). `could` lists pairs of this node's own outdoor sensors within 50 m of each other that nobody has named. Nothing is stored: it is worked out again on each call, it writes nothing, and a node that leaves the pack out of `PACKS_ENABLED` answers 404. [Corrections](calibrate.md) says what the numbers mean.

### GET /index/place
Access: open

What the Fab City Index says about the place this node belongs to (`INDEX_PLACE`), from the copy the `index` pack read once a day, so the page never waits on index.fab.city. Returns `{chosen, place, read, score, indicators, links, registry}`. The route answers whenever the `index` pack is loaded, so with `INDEX_PLACE` empty it is a 200 with `chosen` empty and `place` null, and a node that leaves the pack out of `PACKS_ENABLED` answers 404. A slug the Index does not track gives a `place` of null and a `read.error` of `not an Index place: <slug>`. `read` is `{at, ok, error, tried}`: `at` is the date of the Index's own file, `tried` is the node's last attempt, and a failed read keeps the last file and says why in `error`. `score` is the file's own, with `fci` empty and `fci_range` set while no cell is measured. `indicators` are each `{label, unit, latest: {year, value}, source}`. `registry` says which source registry was counted, `from` `live` or `pinned`, and `filed_here` is how many of its sources name this place. Nothing is stored for a place other than `chosen`. A field of the stored file that is not the shape the Index sent before is left out.

### GET /forecast
Access: open

Official and model weather for this point, from `forecast-bmkg`, `forecast-om`, `forecast-cams`, `forecast-marine` and `forecast-gap`. `?hours=` 1 to 72 (default 24). Returns `{point, sources, hours, attribution, far_from_node, days, lines, openmeteo, schema}`, where `far_from_node` lists any source more than 10 km away (the sea is left out), `days` and `lines` are what [Next days](next-days.md) draws, and `schema` is `forecast-v0`. Without a token `point` is the middle of the node's res-8 cell (null before the node has a place) and each source's `km_from_node` is whole kilometres from that middle, so `far_from_node` is judged from it too; this machine and a token get the node's own point and distances from it.

### GET /predict
Access: token

This node's own ambient series, forecast by the model the `predict` pack runs in its container, beside how often that beat repeating yesterday. Returns `{state, model: {name, revision, adapted}, origin, rows}`. `state` is `ok`, `off` (`PREDICT_MODEL` is blank, so no container is asked), `no-answer` (the container does not answer), `no-model` (none is pulled) or `young` (no series to show yet). `adapted` is always false. Each row is `{sensor, indoor, metric, unit, today, tomorrow, why}`, where `today` and `tomorrow` are `{low, high, model, naive, days, shown}`: `model` and `naive` are the mean absolute error of the model and of yesterday repeated over the `days` scored, the last 28 at most, a day counting with at least 12 measured hours; both are null when no day is scored. `low` and `high` are null unless the day is shown, which takes today's forecast, at least 7 scored days and `model` strictly below `naive`. `why` is null when a day is shown, otherwise `{reason: "naive-closer"}`, `{reason: "young", have, need}`, `{reason: "sparse"}` (old enough, but too many hours missing to forecast from) or `{reason: "waiting"}` (today's forecast is not made yet). In no share list: it answers only a node token or this machine. 404 when `PACKS_ENABLED` lists packs and `predict` is not one of them.

### GET /energy
Access: open

The synchronous grid behind this node's cells, as the `energy` pack last computed it: `{grid, kind, method, months, share: {low, high, value, now, stale, as_of}, bar, sources, today: {sun_kwh_m2, roof_kwh, use_kwh, measured, panel_kw}, household, attribution, counts: {plants, substations}, cells}`. `sources` lists the nearest substation, each plant of at least 1 MW and each link, on this grid only. Without the admin or act token (and for `X-Agent`) each source's `km` is whole kilometres from the middle of the node's res-8 cell, as `/wall` measures it, the substation is the one nearest that middle (none while the pack's result was computed for another res-8 cell, until its next poll), the sources are ranked by their distance from it before it is made whole, a source with no point has no `km`, sources carry no `lat`/`lon`, and `cells` is null; with it they are as measured and `cells` holds the node's seven res-8 cells with their outlines and the MW made in each. `household`, the house's latest W from Home Assistant, needs `ADMIN_TOKEN` itself. `today.sun_kwh_m2` is null when the forecast pack has no Open-Meteo sun for today, and then there is no roof. 404 while the `energy` pack is off.

### GET /supply
Access: open (on a house's own WiFi at `SHARE_LEVEL=open`; anyone at that level on a community node)

Where this place's water comes from, as its keeper states it beside the water works on the public map: `{state, sources, works, counts, radius_km, attribution, fetched_at, hint}`. `state` is `none`, `stated` (sources, no works), `mapped` (works, no valid source) or `both`. A source is `{id, name, kind, holds, origin}`, where `origin` is null or `{how, name, km, basin}` and `how` is `stated` for a point the keeper typed (its `name` is null) or `mapped` for a water work found by its name, the one nearest the middle of the node's res-8 cell where several share it. `basin` is `same` when the origin lies in the basin that holds the middle of that cell, `other` in another basin the hydro pack holds, `beyond` outside them all, and null without the hydro pack or a cell centre. An entry that did not parse is `{entry, problem}` and only the keeper sees it. A work is `{kind, name, operator, km}`, nearest first, at most 40. `attribution` holds the map credit when works are kept and `Water supply as stated by the keeper of this node` when a valid source is stated. `hint` is `not stated: set SUPPLY_SOURCES on Set up` when nothing is stated, else null. Empty until the pack has fetched, never an error. 404 while the `supply` pack is off.

Who gets which points. With the admin or act token, or from this machine, each `km` is measured from the node's own point with one decimal, and every work and origin carries its `lat` and `lon`; a request carrying `X-Agent` gets the answer below even with a token, and so does any request with `?reader=1`, which is how the printed report asks. Anyone else gets each `km` from the middle of the node's res-8 cell, as `/wall` measures it, in whole kilometres (null while the node has no place). On a community node that reader still gets the `lat` and `lon` of mapped works and mapped origins, never the point of a typed origin, which has no name either. On a house the points of works and origins go to the keeper alone. The keeper also sees an entry that did not parse, and when no entry parses `hint` is `not read: see the entries`. The pack reads the map around the middle of that cell, and its `supply_origin_km` figure on `/readings` is in whole kilometres from it, one a day. With no cell centre it reads no map and finds no named origin.

### GET /earth
Access: open

What the earth packs hold for this node's square: `{node, enabled, years, bytes, latest, changes, frames, dir, imagery, png, lat, lon, radius_m, attribution, hint}`, from the AlphaEarth years, the land-change comparisons and the Sentinel-2 or Landsat frames. Empty until `planetai run earth fetch`, never an error; `hint` names the next command. Without the admin or act token (and for `X-Agent`), `lat`/`lon` are the res-8 cell's centre with `position: "cell"`, and each comparison is computed again over a smaller square centred on that cell, 1 km in from each side of the cached one, with its own `bounds`, `px` and numbers and no `lat`, `lon` or `node_rc`. With the token they are the square as it was read, `position: "point"`.

### GET /hydro
Access: token

What the hydro pack kept for this node's square: `{lat, lon, radius_km, region, fetched_at, release, attribution, nearest, largest, basin, rivers, basins, node, sentence, largest_sentence}`. `rivers` and `basins` are GeoJSON FeatureCollections (HydroRIVERS reaches with their distance to the node, level-12 basins with `here` on the node's own), `basin` holds the node's basin at levels 12 and 4. Before `planetai run hydro fetch` it returns `{node, rivers: null, basins: null, hint, attribution}`, never an error. Token-only, like `/place/geojson`: the nearest river's distance gives away the point.

### GET /earth/change.png
Access: open

A land-change map, `?pair=YYYY_YYYY` (default the latest). 404 `no such land-change map: planetai run earth change`. Without the admin or act token it is cut to the square `/earth` describes for that reader, with no ring at the node's point.

### GET /earth/year.png
Access: open

One year drawn from the embeddings in grey, `?year=` required. 404 `no frame for <year>: planetai run earth frames`. Without the admin or act token it is cut the same way, with no ring.

### GET /earth/wall.png
Access: open

The Wall's land-change image, for the pair `/wall` picks (the newest year-over-year pair, else the newest): the pixels that changed, inside the community's res-7 cells that fit a square centred on the node's res-8 cell, transparent elsewhere, with no ring and no scale bar. `/wall`'s `change.corners` place it, and `/wall` asks for it as `/earth/wall.png?pair=<a>_<b>`, so a new pair is a new URL; the route serves that pair's image and never another's, so a comparison that lands between the two reads cannot put a new image in the old corners. Without `pair` it serves the pair `/wall` picks. Either way it answers 204, as `/wall` shows no `change`, unless the pair's `wall` names the node's res-8 cell now (a crop from before crops named their cell is not served). It answers `Cache-Control: no-cache`, on a 204 too. 204 until `planetai run earth change` has drawn it for that pair. A pair computed before this image existed gets it on the next plain `planetai run earth change`, no `--force` needed. The pair's JSON then holds `wall`, `{bounds, ha, cell}`, or null when no community cell fits the square, a tile edge clipped the square read, or the node has no place, and then this route answers 204. A pair whose crop was cut round another res-8 cell than the node's now, or whose image is missing, is computed again on the next plain run, and `/wall` shows no `change` until it is.

### GET /earth/frame.png
Access: open

One year of real imagery, `?year=` required and `?source=` `sentinel` (default) or `landsat`. 404 names the years the node has.

### GET /place/geojson
Access: token

The buildings, uses, green and roads the place pack stored within `PLACE_RADIUS_M`, plus satellite footprints (`sat`), as `{type: "FeatureCollection", features, diag, center, radius_m}`. `?kinds=` (default `building,poi,green,road,sat`) and `?tolerance=` in degrees. Token only, because these are the exact footprints around the address.

## Maps and cells

H3 cells and the node's own map tiles, so a browser map computes no H3 and asks nobody else. Every `/geo/` route but `/geo/cell` is `token`, since a fine cell or a ring centred on the node gives away its point.

### GET /geo/grid
Access: token

The cells covering `?bbox=west,south,east,north` at `?res=`, one ring wider, and the node's own cell: `{res, may_leave, edge_m, node, cells_ll}`. A box of more than 2,500 cells is 422.

### GET /geo/cell
Access: open

One cell's facts, by `?id=` or by `?lat=`, `?lon=` and `?res=`. `?children=` adds finer rings and `?polar=1` distances and bearings from the node. Returns `{id, res, area_m2, edge_m, parent, may_leave, is_node, cells_from_node, ring}`; an untrusted caller gets none of the fields relative to the node.

### GET /geo/measure
Access: token

Great-circle metres along `?path=lon,lat;lon,lat;…` (2 to 200 points), with `?from_node=` and `?each=`. Returns `{legs_m, total_m, points}`.

### GET /geo/planet
Access: token

Every cell on the planet at `?res=` 0, 1 or 2 (default 2), as `{res, cells_ll}`.

### GET /geo/rings
Access: token

Circles round the node, `?km=` up to eight distances (default `2,5,15`). Returns `{rings: [{km, ring}]}`.

### GET /place/cells
Access: act

The node's seven resolution-8 cells, the one it stands in and the six touching it, each `home`, `held`, `claimed` or `open`. Returns `{home, res, cells: [{cell, state, ring}], held, of, community_ready}`. `ring` is a `cells_ll` row, the id and then the corners as latitude, longitude. `held` counts home and the held cells, `of` is 7, and `community_ready` is true when four or more are held. A claimed cell is `held` while one of the node's own sensors has a reading in it from the last 24 hours, worked out on every read and never stored. The first time a node reads its cells it claims, as `adopted`, each neighbour where one of its `local` sensors stood within 500 m of it. On no allowlist, so at every `SHARE_LEVEL` only loopback, `ACT_TOKEN` and `ADMIN_TOKEN` are answered, and `BACKUP_TOKEN` gets 401 `The node's cells need the household's token.` 404 when the node has no place yet.

### POST /place/cells/{cell}/claim
Access: act

Claims one of the six cells touching the node's, `?actor=<who>`, and returns the same body as `GET /place/cells`. The claim is the `keeper`'s, or `agent:<name>` with `X-Agent`, and it is a `place` row in `actions` with `choice` `claimed`; `X-Agent` wins over `?actor=`. A sensor in the cell counts as `local` from its next poll. 400 for the node's own cell or one that does not touch it, 409 when the cell is already the node's.

### DELETE /place/cells/{cell}/claim
Access: act

Releases a claimed or held cell, `?actor=<who>`, with a `place` row in `actions` whose `choice` is `released`, and returns the same body as `GET /place/cells`. Its sensors stop counting as `local` at their next poll. 400 for the node's own cell, 404 when the cell is not claimed.

### GET /place/reading
Access: act

The Place report's reading: what kind of place this is, and what is worth doing here. A community node at `SHARE_LEVEL=open` answers it to anyone, with `can_write` false; a house never does. Returns `{facts_at, rules, written, written_at, by, state, refused, credits, can_write}`. `rules` is the node's own reading, worked out on every read: `{sections: [{id, heading, lines}], avenues: [{title, why, first_step, layer, action, signal, with}], blind: [{what, command, facts}]}`. An avenue's `layer` is one of the seven layers of the Fab City Full Stack, and its `action` is `Map and research`, `Experiment` or `Rethink`. `written` is the last text a model wrote that held, `{sections: {id: paragraph}, avenues}`, with `by` as `{model, where}`; with none, `written` is null and `by` is `"node"`. `state` is `none`, `writing`, `written` or `refused`, with the reason in `refused`. `credits` is the attribution of each pack the reading rests on. `can_write` is true for the admin token when a model on the house's network can write. Distances are whole kilometres and nothing in the answer is closer than the res-8 cell. Same access as `GET /place/cells`.

### POST /place/reading
Access: admin

Asks a model on the house's network for the fuller text. Answers 202 with `{state: "writing", id}` at once and writes in the background, and `GET /place/reading` says when the text is written or refused. A second call while one is writing returns the same `id`. 409 with a sentence when no model on the house's network can write it. An online model is never asked, and neither is the small local one. The text is kept only when it has the five sections, four to six avenues in the frame, each resting on a figure, no person named, no quantity in words, no figure the node does not hold, no grade the findings do not give (dense, sparse, unplanned, unmet) and no section that repeats the node's own reading.

### POST /area
Access: act

What the node can say about an area. The body is one of `{"cells": [...]}`, H3 ids at resolution 5 to 10, `{"polygon": <GeoJSON Polygon or MultiPolygon>}` in longitude, latitude, or `{"mark_id": <n>}`, an area drawn on one of the household's own maps (not an agent's or a child's). The node covers it at resolution 8, up to 500 cells, about 370 km². Returns `{cells, res, own, peers, open}`.

- `own` is the node's own sensors in the selection, read only in its home and held cells: `{cells, sensors, metrics, unplaced, children_unplaced}`. A sensor with no point is counted in `unplaced` and never put in a cell.
- `peers` is the sensors of neighbouring nodes (`kind = 'peer'`) with a point in the selection, `{sensors, metrics, unplaced}`. Nothing writes `peer` rows yet, so today it is empty.
- `metrics` maps each metric to `{latest, latest_at, mean_24h, n}`, from readings of the last 24 hours and never a forecast hour. A block with nothing carries `why`, a sentence.
- `open` has one entry for each pack with an `area` hook: `{pack, source, licence, rows, as_of}` and sometimes a `note`, or `{pack, off: true, why}` when the pack is off on this node, `{pack, off: false, why}` when it has nothing for the area, or `{pack, error}`. `hydro` gives the rivers and level-12 basins it keeps that touch the area, with no call out. `eyes`, with `SPECIES_MATCH=on`, gives GBIF's open record counts per species, sending GBIF the area's outline and caching it a day. `forecast`, with `FORECAST_OPENMETEO=1`, gives Open-Meteo's next 24 hours at the area's centre, sending only that point and caching it an hour.

A request with `X-Agent` gets no pack's private channels. Same access as `GET /place/cells`. 400 with a sentence for a selection the node cannot cover or one over 500 cells, 404 for a `mark_id` that is not one of the household's drawn areas.

### GET /place/maps
Access: act

The household's maps, which `BACKUP_TOKEN` does not open (401 `Maps need the household's token.`), each with how many drawings it holds, and the six drawing colours: `{maps: [{id, name, owner, agent, shared, held, share_error, from_node, marks, updated_at}], palette}`. A map with `from_node` set came from a child node and is read-only here. `share_error` says why a shared map has not gone up, and `held` is true while a drawing on the house keeps it here.

### GET /place/maps/{map_id}/marks
Access: act

A map's drawings as the Place screen draws them: `{marks: [{id, map_id, kind, colour, label, note, capture_id, length_m, area_m2, drawn_by, alert_id, event_id, updated_at, geometry}]}`, `geometry` as GeoJSON in WGS84 and the measures PostGIS's. Any map may be read, an agent's or a child's too. Reading writes nothing to the ledger.

### POST /place/maps
Access: act

A new map, `{"name": "Garden plan", "owner"?: "Tomas", "actor": "Tomas"}`. Returns `{map}`.

### PATCH /place/maps/{map_id}
Access: act

Rename it, change its owner, or share it: `{"shared": true, "confirm": "exact"}`. Without `confirm` the answer is 409 with `detail` `{"code": "share_warning", "text": …}`, the warning the page shows before the second press. With no `PARENT_API_URL` it is 409 too, with only a sentence. `{"shared": false}` takes it back off the node upstream. 403 for an agent's map or one from a child.

### DELETE /place/maps/{map_id}
Access: act

`?confirm=<the map's name>&actor=<who>`. The map goes with its drawings, and from the node upstream too if it was shared.

### GET /place/maps/{map_id:int}.{ext}
Access: act

The map as `.geojson`, `.kml` or `.dxf` (R12, in metres of the UTM zone the node stands in), as a file named `<node>-<map>-<date>`.

### POST /place/maps/{map_id}/marks
Access: act

A drawing, as a GeoJSON Feature whose `properties` are `{kind: marker | line | area | note, label?, note?, colour?: 1-6, image?}`. Returns `{mark}`, measured by PostGIS. On a shared map, a drawing on the house's own res-10 cell also returns `warn` and holds the map until it is shared again.

### PATCH /place/marks/{mark_id}
Access: act

Any of `geometry`, `label`, `note`, `colour`, `image`, and `issue` with `words` to tie the drawing to an open issue as its acted step. Tying it again to the same issue keeps the act's time. Returns `{mark}`, and `warn` when a new geometry on a shared map touches the house's own res-10 cell.

### DELETE /place/marks/{mark_id}
Access: act

`?actor=<who>`. A tie to an issue stays in the ledger.

### POST /place/marks/{mark_id}/ask
Access: act

On a parent, ask a child for the photo on one of its drawings: `{"actor": "Ana"}`. Returns `{ask}`, whose `state` is `asked`, `sent`, `no` or `gone`. There is one ask per photo. Asking again while it waits, or after the photo came, changes nothing, and after a No or a `gone` it opens again. 409 for a drawing of this node's own, or one with no photo. The child hears it in the answer to its next hourly push.

### GET /place/marks/{mark_id}/photo
Access: act

On a parent, the file a child sent for the photo on this drawing. 404 until somebody at the child presses Send, and again once the photo is no longer on a map the child shares.

### GET /place/photos/asks
Access: act

On a child, what the node upstream asked for and nobody here has answered: `{asks: [{id, node, asked_by, asked_at, capture_id, drawings: [{mark, label, kind, map}]}]}`. Only a photo on a drawing in a map shared right now is listed.

### POST /place/photos/asks/{ask_id}
Access: act

On a child, the answer: `{"answer": "send" | "no", "actor": "Tomas"}`. Only a person answers, so a request with `X-Agent` gets 403. The answer goes up within the minute, once, with the file on a Send. 409 when it is answered already or the photo is no longer shared.

### GET /ground/meta
Access: open

Which of the node's map layers (`vector`, `drone`, `imagery`, glyphs, wind) are in `out/ground/`, with source, licence, size and the command that fetches each.

### GET /ground/{layer}/{z}/{x}/{y}
Access: open

One tile of the node's own map: `vector` (OpenStreetMap, gzipped), `drone` (OpenAerialMap) or `imagery` (Sentinel-2). 204 where there is no tile.

### GET /ground/glyphs/{font}/{span}
Access: open

Label fonts for the vector map, as MapLibre asks for them: `/ground/glyphs/Noto Sans Regular/0-255.pbf`.

### GET /ground/wind
Access: open

The forecast pack's Open-Meteo wind field over the node's square, hourly for the next day: `{source, licence, attribution, fetched, n, km, lats, lons, times, speed_kmh, from_deg, at_node}`. `speed_kmh[t][row][column]` runs south to north and west to east, and `from_deg` is where the wind comes from. 204 with `FORECAST_OPENMETEO=0`.


### GET /wall
Access: open

Everything the Wall's map draws, in one read: `{home, centre, house, own, scales, hours, stations, island, roofs, lab, rivers, basin, river, grid, change}`. `home` is the node's res-8 cell and `centre` its middle, `[lon, lat]`. `house` is false on a `community` or `district` node (`NODE_KIND`), and `own` is the size the node is, `community`, `city` for a district, or `base`, and the Wall opens there.

- `scales`: the three node sizes, base, community and city, each `{k, res, km2, cells}`: the res-8 cell the node stands in and the six touching it, then the same at res 7 and res 6. Each cell is `{id, own, ring}`: `own` is true on the cell that holds the node, and `ring` is closed, its first point repeated at the end.
- `hours`: the 24 hours `/issues` draws, as `buckets`, and for each hour the Open-Meteo wind (`wind_kmh`, `wind_from`) and the sea's wave direction and swell (`wave_from`, `swell_m`, `swell_s`). A direction is where it comes from, in degrees. `buckets` holds only the hours the node has rows for, so an hour with no row at all is missing from it, and the next value belongs to the hour after: read the timestamps, never count one slot per elapsed hour. A null is an hour that is in `buckets` with no reading of that series.
- `stations`: the outdoor stations the station packs read (their `stations: source:`), each `{lat, lon, pm25}` with 24 hourly PM2.5 values. A Meshtastic radio or the household's own kit away from home is not one.
- `island`: Bali Air Dispatch's island-wide list as it reads now, `{at, items}`, each item `{lat, lon, pm25, at, network, official, place}`. Null when the list is over 3 hours old, and a station over 3 hours old is left out.
- `roofs`: `{osm_in_cells, mapped_radius_m}`, the OpenStreetMap buildings counted within that radius of the cell's middle, in whole 100 m (the place pack). The radius is the place pack's last fetch less the farthest a point of the cell can be from its middle, so it is the same wherever in the cell the house stands and wherever in the cell the fetch was made; null when that fetch was made from outside the house's cell, or did not record where it was made (the place pack fetches again when it finds one).
- `lab`: the nearest fab lab, `{name, lat, lon, km}` (the make pack).
- `rivers`, `basin` and `river` (the hydro pack): the reaches that touch the city size's frame as GeoJSON, each with `m3s` and `order`; the basin that holds the cell's middle, a GeoJSON feature with `sub_area` and `up_area` in km²; and `{nearest_km, nearest_m3s, largest_km, largest_m3s}`, the nearest reach and the one that carries most.
- `grid`: `{fossil_low_pct, substation_km, plants, sun}` from the energy pack. `substation_km` is null while the pack's result was computed for another res-8 cell, until its next poll. `plants` are the plants of 1 MW or more within 30 km, each `{name, fuel, mw, lat, lon, km, large}`, nearest first; `large` is the energy pack's own cut, 100 MW or more. `sun` is `{kwh_m2, roof_kwh, panel_kw}`: the sun on each square metre of the cell today, what a panel of the size the house set would make with it, and that size. It is null when the pack has no `today`.
- `change`: the newest land-change pair the Wall may show, `{a, b, ha, corners, png}`, where `png` is `/earth/wall.png?pair=<a>_<b>` and `corners` its four corners, `[lon, lat]` from the north-west round (the earth pack, after `planetai run earth change`).

Each of `island`, `roofs`, `lab`, `rivers`, `basin`, `river`, `grid` and `change` is null while its pack is off or has nothing yet, and a pack file the route cannot read costs only its own block.

It answers without a token, so nothing in it is finer than the res-8 cell. Distances are whole km from the cell's middle. Only public places carry a point, at 3 decimals. A station is kept only where the station packs' own radius and separation would keep it wherever in the cell the house stands, so a station near the house is never in the list. The rivers and the basin are chosen round the cell's middle, the roofs are counted round it, and the land-change image is placed by the Wall's own crop, never by the earth pack's square round the house. 409 before the node has a place.

## Images and things

A capture is one picture with the facts a reading has: when, which cell, who, with what. The file lives in `CAPTURES_DIR`, the row in the database. These routes are on no allowlist and `BACKUP_TOKEN` opens none of them, and no picture goes into an export, an aggregate or a parent push. The file is cleaned of EXIF and GPS on arrival.

### POST /captures
Access: act

Adds one picture as a multipart form: `photo` (jpeg, png, heic or webp, up to 40 MB), and optionally `kind` (`microscope`, `phone`, `camera`, `drone` or `balloon`), `lat` and `lon` or a resolution-10 `cell`, `note`, `taken_at`, `actor`, and `describe=1`. GPS in the picture wins over `lat` and `lon`; with neither, the capture stands in the node's own cell. A picture already there answers `duplicate: true` and writes nothing. Returns `{"ok": true, "capture": <row>}`; 503 when `CAPTURES_DIR` is missing or not writable.

### GET /captures
Access: act

The images, newest first, each with `at`, the point a map draws it at. `?cell=` at any resolution, `?kind=`, `?limit=` up to 500 (default 50).

### PATCH /captures/{cid}
Access: act

Changes an image's `note`, `kind` or `meta`. `{"confirm": true, "actor": "<name>"}` confirms the model's findings and `{"findings": [...]}` replaces them with a person's list; both are 409 before the image is described.

### POST /captures/{cid}/describe
Access: act

Asks the image model (`EYES_MODEL`, in this machine's Ollama) about one image now and keeps its `analysis`: a summary and `findings` by class. The model is told never to describe or count people. With `SPECIES_MATCH=on` a plant or animal gets GBIF's `taxon` and whether the country's GRIIS checklist lists it as introduced. 409 when no image model is set, 503 when Ollama does not answer.

### DELETE /captures/{cid}
Access: admin

Deletes an image and its file, from loopback or with `ADMIN_TOKEN`. Returns `{"ok": true, "deleted": <id>}`.

### GET /captures/{cid}/file
Access: act

The picture itself; `?w=` up to 1024 answers a JPEG thumbnail.

### GET /species
Access: act

The species people here confirmed in images, per taxon, most counted first: `{cell, species: [{key, name, rank, class, count, images, cells}]}`. `?cell=` narrows it to one cell.

### GET /things
Access: admin

What this home keeps: `{things, classes, choices, summary: {things, idle, repair, offered}}`. Each thing has `class`, `name`, `count`, `used` (`weekly`, `monthly`, `yearly`, `never`), `condition` (`works`, `needs_repair`, `broken`), `offer` (`no`, `lend`, `give`), `capture_id` and `note`.

### POST /things
Access: admin

Adds a thing; `class` and `name` are required. Every change to the things rewrites `stock.<class>`, `idle.<class>` and `repair.<class>` as `private` readings on the `things:<node>` sensor, and nothing sends those. Returns `{"ok": true, "thing": <row>}`.

### PATCH /things/{tid}
Access: admin

Changes a thing's fields. Returns `{"ok": true, "thing": <row>}`.

### DELETE /things/{tid}
Access: admin

Deletes a thing.

### GET /offers
Access: public

What this home chose to lend or give: `{node, cell, contact, offers: [{id, class, name, condition, offer, count, ask}]}`, never a note, a photo or a place finer than the resolution-8 cell. `contact` and `ask` open the node's Telegram bot ([the bot](bot.md)). The offers are also in the daily export.

## What the node learned

None of this changes a rule or a setting. An agent, a request with `X-Agent`, reads the house's learnings only while every model stays home: `AGENT_PREFER=private` and no model at an address
outside your network.

### GET /learned
Access: admin

`{learnings, digests, checked}`. A learning's `kind` is `worked` (per act-level rule, acted against unanswered, net of the street, with a `verdict`), `usual` (the house's and the street's usual hours) or `asks` (how often a rule asks and is answered, with a `suggest`). Each has a `status`, a `statement` the node wrote from its `numbers`, and `for_whom`. Checked again once a day.

### GET /learned/place
Access: open

The holding `usual` learnings of scope `place`, the outdoor sensors' usual hours, for the doors' Wall. It holds nothing about the house.

### GET /learned/search
Access: admin

The diary and the learnings, searched: `?q=` words, `?scale=` `day`, `week`, `month` or `year`, `?limit=` up to 50 (default 12). Returns `{q, results}`. The node writes one digest for each completed day, week, month and year.

### GET /household
Access: admin

Who is in the house, as the household said: `older` (over 65), `under5`, `lungs`, `pregnant` and `outdoor` (works outdoors), each true or false. It sets `for_whom` in `/learned` and adds one line to a matching heat or air alert on Telegram. It changes no threshold.

### PUT /household
Access: admin

`{"people": {...}}`, with only those keys and only true or false. An agent may not write it.

## The Index contract

What the node computes for the Fab City Index, and what the network has registered as measurable.

### GET /cells
Access: open

The Index cells this node can compute, in the `fci-cells-v0` row shape. Domain cells come from the packs' `cells.yml`, and a pack cannot claim `live` before its `min_buckets` of hourly data exist. A `Governance|<Scale>` row appears after an act-level alert in the last 30 days, `partial` while fewer than 5 were answered.

```json
{"city": "bali", "cell": "Environmental|Community", "value": 18.4,
 "unit": "µg/m³ PM2.5 (24h mean, sensors in this node's custody)",
 "source": "planetai-node · pack:air-quality", "observed_at": "2026-10-20T08:35:02+00:00",
 "state": "live", "notes": "...", "registered": 2, "adapter": true, "reviewed": 2, "candidate": 1, "capable": 2}
```

`state` is `live`, `partial` or `mock`, and nothing downstream upgrades it. The last five fields are the registry's counts for the cell (see `/sources`).

### GET /sources
Access: open

The network's registry of what can be measured, a pinned copy of `awesome-fabcity-data` in `data/sources/`; at v0.93.0, pin `aae7fd7` with 304 entries. Filters `?pillar=`, `?scale=`, `?cell=`, `?pilot=`, `?wired=` and `?status=`, combined with AND. Returns `{registry, counts, count, sources}`, where `counts` gives every cell its `capable`, `reviewed` and `candidate` numbers (12, 17 and 66 over 19 cells at this pin). See [the source registry](sources.md). 503 when the registry is missing.

### GET /sources/{pillar}/{scale}/{slug}
Access: open

One registry entry, such as `economic/community/fablabs-io`.

### GET /packs
Access: open

The packs this node has loaded: each `pack.yaml` as parsed, with `id`, `path` and `kind` (`data` or `code`).

### GET /packs/all
Access: open

Every pack this node could run: each pack folder on its disk and each pack on the wild list that is not, under
`packs`, with `tier` (`core` or `wild`), `installed`, `on` (in `PACKS_ENABLED`, or that list is empty), `loaded`, and
`why` when it is not loaded (`switched off`, a code pack waiting, a `requires:` it does not meet, `not installed`).
Wild packs carry `source`, `commit`, `added` and `status`. `list` says whether the wild list was read (once an hour).

### GET /packs/preview?id=
Access: admin token

What installing a listed wild pack would bring, read from its `pack.yaml` at the commit it would be installed at:
`author`, `status`, `source`, `commit`, `code_url`, `kind`, `metrics`, `needs`, `pip`, `settings`, and `loads_here`
(null, or why it would not load). Writes nothing.

### POST /packs/install
Access: admin token; refused to a request carrying `X-Agent`

`{"id": "<listed id>", "commit": "<the commit /packs/preview returned>"}`. Writes one request to `out/requests/` for
`planetai packs pending` on the host, which installs that commit only if the wild list still gives it, then restarts
the app. 409 while another install runs, or when the pack is here already. `GET /packs/install` (admin token) says how
it is going: `idle`, `waiting` (with `stuck` after three minutes), `running`, `done` or `failed`, with the node's `line`.

## Federation

A child sends its parent hourly means and alert timestamps. Raw readings do not travel this way. See [federation](federation.md).

Both pushes are signed with the child's key, in four headers beside the token: `X-Node-Id`, `X-Node-Key` (the public
key, base64), `X-Node-Ts` (unix seconds) and `X-Node-Signature`, an Ed25519 signature over
`planetai-node-v1\n<route>\n<ts>\n<sha256 of the body, hex>`. The parent checks the token first, then the signature,
then pins the child's name to its key on first contact. A signature that does not verify, or a timestamp more than
10 minutes from the parent's clock, answers 401. A name pinned to another key, a key pinned under another name, or a
name that `registry.json` lists under another ID answers 409, and the `detail` says what to run. An unsigned push is
accepted under a name that has never signed, and refused with 401 under one that has.

### GET /aggregates
Access: token

This node's hourly means, newest first, without `private` channels: `[{bucket, sensor_id, metric, mean, min, max, n}]`. `?hours=` up to 2160 (default 24).

### POST /aggregates
Access: children

A child pushes the hourly means of its own outdoor sensors, and of its rooms only with `PARENT_INDOOR=on`, each row saying whether it is indoors.

```json
{"schema": "aggregates-v0", "node": "bayu-ungasan", "scale": "community",
 "rows": [{"bucket": "2026-10-20T07:00:00+00:00", "sensor_id": "sc-1234", "metric": "pm25",
           "mean": 18.4, "min": 12.0, "max": 25.1, "n": 12, "indoor": false}]}
```

The parent keeps each mean as one reading of sensor `<node>/<sensor_id>`, of kind `child`. Returns `{"accepted": <n>, "node": <this node's name>, "photo_asks": [...]}`, the photos this node asked that child for, each `{id, image, node, by, at}`. A parent cannot reach a home node, so this is how an ask goes down.

### POST /place/maps/received
Access: children

A child sends a map its household shared, whole, at most once a minute after each change, and a `delete` when it is unshared or deleted.

```json
{"schema": "planetai.place.map/v0", "node": "bayu-ungasan", "map_id": 7, "op": "put",
 "geojson": {"type": "FeatureCollection", "map": "Garden plan", "owner": "cc5gqlek2e2rhfy6", "features": [...]}}
```

The parent keeps it under the child's name and map id, its drawings replaced on each `put`, and lists it read-only in `GET /place/maps`. A drawing with a photo carries `image`, the child's number for it, and `photo`, `{kind, note, meta, taken}`, with `taken` the day it was taken. Where it was taken and who took it do not travel. The parent keeps both as the drawing's `photo`, and the file comes only on an ask. The map's `owner` is the child node, never a person: its ID when the push is signed (as `/aggregates` is, and pinned the same way), its name when it is not. A drawing carries no `drawn_by`. A map holds 2,000 drawings and 20,000 points at most (413), a drawing 1,000 points (422), and a colour is 1 to 6 (422). Returns `{"ok": true, "marks": <n>}` for a `put` and `{"ok": true}` for a `delete`. A photo that is no longer on any map of that child's closes its ask, and the file the child sent for it is deleted.

### POST /place/photos/received
Access: children

A child's answer to an ask, signed as a shared map is: `{schema: "planetai.place.photo/v0", node, ask, image, answer, picture}`, with `answer` one of `sent`, `no` or `gone`, and `picture` the file as base64 with a `sent` (null otherwise). The ask has to be that child's, for that photo, still waiting (404, 409). The picture is opened and written again with no metadata. It is a JPEG, PNG or WebP of 25 MB at most. Returns `{"ok": true, "state": …}`.

### POST /events
Access: children

A child pushes one row per alert it raised, timestamps only: `alert_id`, `rule`, `level`, `kind`, `raised_at`, `responded_at`, `acted_at`, `measured_at`. No text, actor or sensor travels. The parent counts them in its ρ. Returns `{"accepted": <n>}`.

### GET /children
Access: token

The children this node has pinned, by name: `[{name, node_id, public_key, first_seen, last_seen}]`. `node_id` and
`public_key` are null for a child that still pushes unsigned. Set up › Sharing and `planetai children` show it.

### DELETE /children/{name}
Access: token

Forgets a child's pin, after it lost its key and came back as a new node. Its readings and events stay, and its next
push is pinned to the key it signs with. 404 when no child of that name is pinned. `planetai children forget <name>`.

## Open data and backups

### GET /export
Access: public

One day of this node as open data under CC BY 4.0, for `?day=YYYY-MM-DD`: hourly means, the Index cells, the first line of each alert (null for an alert raised before the one-time cut recorded in `data_cuts`, and for every alert while none is recorded), ρ and, with the things pack on, the offers. Never raw readings, `private` channels, secrets or readings of a source whose licence is non-commercial, and the node's own sensors are named by role (`indoor-1`), a child's as a home nearby (`home-1/outdoor-1`). `backup.sh` writes it every night to `exports/<node>/YYYY-MM-DD.json`.

```json
{"schema": "export-v0", "node": "bayu-ungasan", "lat": -8.825, "lon": 115.159, "day": "2026-10-19",
 "version": "v0.93.0", "licence": "CC BY 4.0",
 "hourly": [{"t": "2026-10-19T00:00:00+08:00", "sensor": "indoor-1", "metric": "pm25", "mean": 11.2, "n": 12}],
 "alerts": [], "cells": [], "rho": {}, "offers": []}
```

### GET /exports
Access: open

The daily exports on disk: `[{node, name, bytes}]`.

### GET /exports/{node}/{name}
Access: open

One export file.

### GET /backups
Access: pull

The database dumps, newest first, so a NAS can fetch the ones it lacks: `[{name, bytes, mtime}]`.

### GET /backups/{name}
Access: pull

One dump as `application/gzip`.

## Settings

### GET /settings
Access: public

Every runtime setting with its group, label, help and value, the bootstrap keys, and the keys the installed packs declare. Secrets are always masked, and without the admin token so is every value outside the public set (`settings.PUBLIC`). At `SHARE_LEVEL=off` an untrusted caller sees only `UI_LAYOUT` and `SHARE_LEVEL`. Returns `{unlocked, runtime, bootstrap}`; each row has `key`, `group`, `label`, `secret`, `restart`, `help`, `value`, `set`, `source`, `choices`, `default`, `outward` and `runs_code`, and a pack's key also has `pack`.

### PUT /settings
Access: admin

`{"KEY": "value", ...}` sets runtime settings and pack keys, in effect within about 20 seconds; a blank value goes back to `.env`. An unknown key or a value outside its choices is 400. Each call writes a `settings` row to the ledger under the `X-Agent` name (default `gui`). Returns `{changed, by, effective_within_s}`.

### GET /settings/phone
Access: admin

`{"act": <ACT_TOKEN>}`, which Set up draws as the QR code a phone unlocks with.

### GET /settings/raw
Access: admin

Every setting unmasked, for the node's own processes; `BACKUP_TOKEN` does not open it. Never call it from a browser.

## The agent surface

### /mcp
Access: admin

The MCP server over streamable HTTP at exactly `/mcp`, with `Authorization: Bearer <ADMIN_TOKEN>` on every call. Its tools call the API back on `http://127.0.0.1:8080`, as loopback. They are `status`, `health_check`, `sensors`, `context`, `readings`, `report_latest`, `report_now`, `report_bundle`, `learned`, `history`, `alerts`, `act`, `settings_get`, `settings_set`, `packs`, `cells`, `issues`, `series`, `export_day`, `run_pack_script` and `maintenance`. `act` refuses an empty note or a placeholder such as `done`. The [MCP page](mcp.md) describes each.

## Subscribers

A community node's bot keeps its subscribers here: a chat id, the feeds picked and a language, nothing else. Every route but the counts is a `POST` with the chat id in a JSON body `{"chat": "<id>"}`, never in a path or query string, and every route answers 409 `{"error": ...}` on a private node.

### POST /subscribers/start
Access: admin

Adds the chat, with the weekly report ticked, or finds it already there. Returns the subscribe card: `{text, keyboard, lang}`, where `keyboard` is rows of `{text, callback_data}` and a ticked feed starts with a check mark.

### POST /subscribers/toggle
Access: admin

`{"chat", "what"}` where `what` is a feed (`weekly`, `air`, `heat`, `waves`, `fire`, `rain`) or `lang:en` or `lang:id`. Flips the feed or sets the language and returns the card. Anything else leaves the row as it was.

### POST /subscribers/stop
Access: admin

Deletes the chat's row. Returns `{text}`, the goodbye in the chat's language.

### POST /subscribers/card
Access: admin

The card for a chat, or 404 when it is not a subscriber.

### POST /subscribers/now
Access: admin

The newest line of each feed the chat picked, from today, or a fixed line. Returns `{text}`.

### POST /subscribers/week
Access: admin

The latest weekly message in the chat's language, or a fixed line before the first Monday. Returns `{text}`.

### GET /subscribers/counts
Access: admin

`{total, feeds: {weekly, air, heat, waves, fire, rain}}`, how many subscribers there are and how many picked each feed. No chat id.

## The ask pane

The dashboard's pane asks the model in Set up → Model about what the page shows, and keeps nothing it was asked or answered. It changes nothing either: a write comes back as a proposal for the person to press. See [Ask](ask.md).

### GET /ask/status
Access: open

Which model the pane asks first, where it runs and whether it answers: `{model, rung, where, host, running, why, rungs, leaves, tools, stored}`. `leaves` is true when an online model is in the order. 404 when no model is set up, with the tag `planetai agent local` would pull.

### POST /ask
Access: open

One answer, streamed as `text/event-stream`. Takes `{messages, view, mode, focus?, prompt?}`, at most 24 messages. The node builds the model's context from `/issues` with no coordinate, sensor name or id in it, and `prompt: wall` builds the Wall's public context instead and offers the model no tools, so it answers from that context without thinking. The model reads `learned` only for the admin or act token or this machine. The events are `token`, `tools`, `retry`, `proposal`, `done` and `error`. 404 when no model is set up.

### GET /docs/search
Access: open

This documentation searched without a model, `?q=` of 2 to 200 characters: the whole query as a phrase first, then the sections that hold most of its words, a rare word weighing more than a common one. Returns at most 20 `{page, anchor, title, snippet}`.

## Wire formats

Each document that travels between nodes names its format in `schema`: `issues-v0`, `export-v0`, `report-v0`, `aggregates-v0`, `events-v0`, `days-v0`, `forecast-v0`, `planetai.place.map/v0` and `planetai.place.photo/v0`. A receiver never refuses on it: an unknown value is logged once and the fields it knows are read.

## What the node calls out

| To | When | What travels |
|---|---|---|
| `POST {PARENT_API_URL}/aggregates` | Hourly, with a parent set | The last 2 hours of hourly means of its own outdoor sensors, and of its rooms only with `PARENT_INDOOR=on`, with `PARENT_TOKEN` |
| `POST {PARENT_API_URL}/events` | Hourly, after an alert in the last 36 hours | Alert timestamps, a room's only with `PARENT_INDOOR=on` |
| `POST {PARENT_API_URL}/place/maps/received` | Within a minute of a change to a map the household shared | The map's drawings, at their exact place, with their labels, notes and measures, and each photo's kind, note, words and day |
| `POST {PARENT_API_URL}/place/photos/received` | Within a minute of somebody here answering an ask for a photo | The answer, and with a Send the photo's file, which lost its GPS when it came into this node |
| Telegram | Each alert at or above `ALERT_LEVEL`, each report, once per newer release, and `getMe` once a day for the bot's name | The message, with `TELEGRAM_BOT_TOKEN` |
| `planetai.fab.city/node0/get/VERSION` | Hourly, unless `UPDATE_CHECK=off` | Nothing about the house |
| GitHub's `registry.json` | Hourly, unless `UPDATE_CHECK=off` | Nothing about the house |
| GBIF | With `SPECIES_MATCH=on` and the eyes pack on: each new scientific name, and weekly the country's checklist and the record counts for the seven cells; and each area pulled on Place, at most once a day per area | A name, a country, seven cells, an area's outline |
| Open-Meteo | With `FORECAST_OPENMETEO=1` and the forecast pack on, each area pulled on Place, at most once an hour per area | The area's centre |
| `POST {RETICULUM_URL}/send` | Each act-level alert | The alert text |
| MQTT | Each act-level alert (`MESH_ALERTS=1`), Home Assistant discovery (`HA_DISCOVERY=1`) | The alert's first line, discovery and state topics |

The sources the node polls are on the [sensors page](sensors.md).

## Where this leads

The [schema page](schema.md) says what each table and view holds. [Federation](federation.md) points a child at a parent, and [MCP](mcp.md) puts an agent on the node.
