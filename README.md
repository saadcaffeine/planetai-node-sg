<p align="center">
  <img src=".github/dashboard.webp" alt="The Now view of node #1, bayu-ungasan in Bali: air at 12 µg/m³ in the house, level with the street, under the WHO line; the resolution ruler at H3 resolution 8; the cell the node stands in and the 18 around it on a Sentinel-2 image" width="100%">
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-20388D?style=flat-square"></a>
  <a href="CHANGELOG.md"><img alt="Version 0.82" src="https://img.shields.io/badge/version-0.82-171717?style=flat-square"></a>
  <img alt="Node #1 live" src="https://img.shields.io/badge/node%20%231-live%20in%20Bali-00A057?style=flat-square">
  <img alt="Containers: 2" src="https://img.shields.io/badge/containers-2-171717?style=flat-square">
  <img alt="Clouds required: 0" src="https://img.shields.io/badge/clouds%20required-0-171717?style=flat-square">
  <a href="https://planetai.fab.city/node0/"><img alt="Landing page" src="https://img.shields.io/badge/planetai.fab.city-node0-20388D?style=flat-square"></a>
</p>

# PlanetAI Singapore node

> **This is a community fork of [fabcity/planetai-node](https://github.com/fabcity/planetai-node)**, run as `singapore-node` (upstream v0.93.0) by [@saadcaffeine](https://github.com/saadcaffeine). The `singapore-node` branch carries the Singapore work on top of upstream; everything under the next heading is upstream's own README, unchanged.

**What it adds**

- **Singapore data packs**, now wild packs kept outside this branch, in [saadcaffeine/planetai-singapore-packs](https://github.com/saadcaffeine/planetai-singapore-packs) and [fabcity/planetai-wild-packs](https://github.com/fabcity/planetai-wild-packs): NEA weather, air, UV, heat stress and dengue clusters (`singapore-nea`); beach water quality (`singapore-beach`); 24 h fire and smoke from NASA FIRMS (`fire-smoke`); and Smart Life room sensors through the Tuya Cloud API (`tuya-indoor`).
- **Dashboard work:** the classic layout stays at `/` (upstream's doors at `?layout=doors`) because the Singapore wall lives there: a faded island outline with Marina Bay and the reservoirs cut out, the Johor and Riau shores, beach, fire and haze rows, "Seen it" and "I did this" for alerts.
- **Core fixes found running it:** a pack's adapter keeps its state between polls (without it a pack that pages through feeds never gets past the first few), a secondary room that is drawn but is not the house's number, mesh texts forwarded to Telegram.
- **The write-up:** [`docs/SINGAPORE_NODE.md`](docs/SINGAPORE_NODE.md) is the setup guide, the dashboard change log, the data credits and the to-do list, including what is still to be sent upstream.

**Running on Windows with Docker Desktop**

Upstream supports Windows only through WSL2. This node runs natively on Windows instead, with Docker Desktop for the containers and Git for Windows (Git Bash) for the `planetai` CLI, and the branch carries what that took. If you are setting up a PlanetAI node on a Windows PC, these may save you a few evenings:

- [`planetai.ps1`](planetai.ps1), a PowerShell front door: `.\planetai.ps1 <command>` runs any `planetai` command through Git Bash with the settings it needs, and adds `backup-schedule`, which puts the nightly backup in Task Scheduler (Git Bash has no cron, so on Windows it never ran).
- Fixes for paths Windows programs cannot read (`/tmp/...` handed to `curl.exe` and Windows Python, GNU `tar` taking `C:` for a host name), which had stopped the Reticulum bridge from updating and `planetai hello` from opening its pull request.
- A list of what still breaks on Windows and why, with the fix for each: line endings in scripts that run inside Linux containers, a Docker volume path Git Bash rewrites, services and the LAN address that only know macOS and Linux.

All of it is in [`docs/WINDOWS.md`](docs/WINDOWS.md). The parts that cost Linux and macOS nothing are being proposed upstream.

**Run it**

```bash
git clone -b singapore-node https://github.com/saadcaffeine/planetai-node-sg
cd planetai-node-sg
docker compose up -d --build app
```

On Windows, from PowerShell in that folder: `.\planetai.ps1 start`, then `.\planetai.ps1 help`. Then follow [`docs/SINGAPORE_NODE.md`](docs/SINGAPORE_NODE.md): it lists the settings for `.env` (including the NEA key) and how to install the Singapore packs. For the FIRMS fire key and the act token, `planetai ui` prints the tokens it generates. Land outlines: URA Master Plan 2014 (Singapore Open Data Licence), geoBoundaries gbOpen (CC BY 4.0) and Natural Earth (public domain). Licence: Apache-2.0, as upstream.

---

# planetai-node

**Hyperlocal compute and intelligence for distributed production.** A node is one computer per place, on
hardware the place already owns. It reads what measures that place, from a particle sensor on the wall to a satellite
overhead, tells the people there in plain sentences what to do about it, records what they did, and measures whether
it worked. Its purpose is fixed: clean air, water and soil for the people and the other living things around each
node. Raw readings stay on the machine; only summaries travel.

> **Beta.** `main` is the beta channel: every update is signed, and a node refuses one that does not verify. It is still
> an experiment, and installing a node makes you part of it: things will break, some will surprise you, and what you
> report decides what gets fixed first. Write to **info@fab.city** with what broke, what helped, what did not.

```bash
curl -fsSL https://planetai.fab.city/install | bash
```

Four questions, two minutes, running. Then `planetai telegram` for the alerts and `planetai ui` for the dashboard.
Six steps, one sitting: [planetai.fab.city/docs/quickstart](https://planetai.fab.city/docs/quickstart/), each step
linking to the page that goes deeper. The terminal walk-through is [`docs/START_HERE.md`](docs/START_HERE.md).

## What it is

Twenty years of fab labs and makerspaces built a distributed infrastructure for making things, and since 2014 the
cities of the Fab City pledge have committed to producing half of what they consume by 2054. What that
infrastructure never had is computing of its own: a machine at each place that reads the place, works out what it
needs, and says why it should be made there rather than shipped in. A node is that machine.

The rule it runs on is Fab City's rule for production, applied to data: DIDO, data in, data out. Raw readings stay on
the machine; only summaries travel, to a parent node if you name one, to the [Fab City Index](https://index.fab.city),
and to the models that need ground truth. Today a node reads air and heat from sensors, land and coast from public and
satellite sources; water and soil have no pack yet, and no node has handed a job to a workshop yet. Programme:
[planetai.fab.city](https://planetai.fab.city/) · documentation: [planetai.fab.city/docs](https://planetai.fab.city/docs/).

## What it does

- **Connects every scale.** Sensors on WiFi (Smart Citizen, and Xiaomi purifiers through a wild pack, AirGradient and
  PurpleAir through their packs), radios over LoRa where there is no WiFi (Meshtastic),
  public stations nearby, the city's open-data portal, Copernicus atmosphere and ocean models, Earth Engine's view of the
  land. One schema from the house to the planet.
- **Turns awareness into action.** Alerts say what is happening, what it means, what to do. Then the node measures
  whether anything changed: ρ, the share of act-level alerts somebody answered, a number the Index never had.
- **Shows the place.** A dashboard that leads with whatever the node puts first, as a number and a sentence, then the day
  as an annotated chart, every source with a note, the sea, the land, the weather. Five doors: Now, Place, Data, Node
  and Wall, with Set up behind the gear (Set up › Rooms names the room each sensor is in); the Wall walks out from the
  house through four scales by itself. `?layout=mobile` is the phone page, `?layout=classic` the earlier six-view
  dashboard. Paper or dark.
- **Answers questions.** Ask the node from the dashboard's pane, or from a bot on your Telegram. Both run a small model on
  your own machine by default, read the node and explain it; point them at a bigger model on your network when you have
  one. Every answer says which model gave it and where that model runs, and nothing goes online unless somebody here
  chooses it.
- **Remembers what worked.** Once a day it compares what happened after the alerts somebody answered with the ones
  nobody did, learns what is usual here, and keeps a diary by day, week, month and year that the morning message
  carries (`LEARN_PUSH`). None of it leaves the machine.
- **Keeps the household's pictures and things.** A photo sent to the bot or added on the page is kept on storage the
  household picks and, once `EYES_MODEL` names one, described by an image model on this machine; with the household's yes, a plant or
  animal is named by GBIF and marked introduced or invasive from GRIIS. The things a home keeps are counted privately;
  only what it would lend or give is published (`/offers`).
- **Keeps the data where it was made.** Local database, nightly backups a NAS can collect, an open daily export you decide
  where to send. A screen without the token reads "Room A" and "Sensor 1", never the house's own names.
- **Grows by folders.** Air, heat, coast, land, place (what is around you, from OpenStreetMap, in PostGIS), fires (NASA
  FIRMS), the ground's heat from orbit (Landsat and MODIS) and open-data packs ship, and Bali Air Dispatch's stations as a pack of their own: 19 core packs. Water, energy, noise,
  classroom CO₂ are a folder of rules each, written by whoever needs them, for their place.

Node #1, `bayu-ungasan`, has run in Kuta Selatan, Bali, since 2 September 2026 (above). Node #2 has run in Menorca since
10 September.

## Read next

The documentation site is **[planetai.fab.city/docs](https://planetai.fab.city/docs/)** — the same pages, with a
sidebar, search and the API reference, built from this repository by `tools/build_docs.py`. The files themselves:

```
docs/     getting a node running   START_HERE · PLATFORMS · REVIVE_A_LAPTOP · MAC_MINI · UPDATING · STORAGE · ARM64
          when it goes wrong       TROUBLESHOOTING
          what it can tell you     USE_CASES · sensors · DOMAINS · COVERAGE · PREFILL · GUI · MODELS
          extending it             PACKS · PACK_IDEAS · DEVELOPING · SOURCES · SINGAPORE_NODE · WINDOWS
          what is still owed       NEXT_RELEASE
          radios and reachability  NETWORKING · MESHTASTIC
          extending it             PACKS · PACK_IDEAS · SOURCES · DEVELOPING
          testing a beta           BETA_TESTER_GUIDE · FAB26_EXPERIMENT
          releasing it             WORKFLOW · NEXT_RELEASE · SIGNING
          specs, each with status  SPEC_custody · SPEC_identity · SPEC_rho · SPEC_discovery · SPEC_decide · SPEC_alerts · SPEC_dashboard_events · SPEC_event_led_state · SPEC_dashboard_figures · SPEC_language · SPEC_journeys · SPEC_mobile · SPEC_hello · SPEC_hub · SPEC_eyes · SPEC_species · SPEC_inventory · SPEC_learn · SPEC_fablab · SPEC_radio · SPEC_place_microgis · SPEC_terrain · SPEC_sensors · SPEC_next_days · superpowers/specs/2026-11-04-place-light-gis-design
          proposed, then decided   proposals/ · decisions/
          the documentation site   site/ (planetai.fab.city/docs)
          the page's design rounds design/ (not shipped to nodes)
          history                  archive/ (handoffs, reviews, plans: what was true then, not now)
SECURITY.md       reporting a vulnerability, and the key a node checks an update against
AGENTS.md         for an AI agent operating the node
ARCHITECTURE.md   how it is built; SPEC.md   what was left out and when it returns; PRODUCT.md   who pays for what
```

## Who runs this

One person maintains it today, with a second holding access and a proposed scope — `MAINTAINERS.md`.
`GOVERNANCE.md` says who has to agree to what, and why the installer and `init.sql` need two people.

## Bring your own agent

A node is a thing you operate, and most people who install one will do it with an agent beside them. This
repository is written for that: `AGENTS.md` opens with a table that routes an agent to one of eight skills
in `skills/`, and `make lint` fails if a skill names a command or a path that does not exist. Paste this
to your agent and nothing else:

> You are helping me with a PLANETAI node — an open-source program that turns a spare computer in my home
> or lab into a hyperlocal environmental monitor. Start by reading
> https://raw.githubusercontent.com/fabcity/planetai-node/main/AGENTS.md — its first section is a table
> that routes you to the right skill for what I am asking, and the rest of it is what you must not break.
> Read that skill before you tell me to run anything. Never ask me for the contents of my `.env` file, and
> never suggest exposing the node to the internet; the answer to reaching it from elsewhere is Tailscale.

`llms.txt` indexes every document here for an agent arriving from outside, and `.mcp.json` wires a clone of
this repository to a running node — the URL and the token come from your shell, so nothing secret is in the
file. `planetai agent` on the node prints the three facts you need for any other client.

## Layout

```
app/       main.py · sources.py · index.py · issues/ · packs.py · settings.py · ask.py · agent.py · agent_loop.py · report.py ·
           learn.py · fundamentals.py · static/
bin/       planetai, the command line
packs/     air-quality · heat · insight · trust · cold-start · open-data-health · coast · earth-engine · earth · place ·
           nearby · season · forecast · make · thingdata · fire · surface-heat · example-cooking-hours
config/    rules.yml · channels.yml · mosquitto · reticulum
tools/     the checks, hooks, bundle and release scripts, radio.py + radio_profiles/ (planetai radio), nas/, remote-model.sh
tests/     offline suites
presets/   bali · barcelona · boston · santiago · delhi · menorca
```

## Licence

Apache 2.0 today; AGPL-3.0-or-later once every contributor has consented
([docs/decisions/2026-09-25-licence.md](docs/decisions/2026-09-25-licence.md)). Fab City Foundation, 2026. Beta; feedback
to info@fab.city.
