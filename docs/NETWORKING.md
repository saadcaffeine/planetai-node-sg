# Networking
<!-- checked: v0.93.0 -->

Three layers connect a node, each with one job.

| layer | for | command |
|---|---|---|
| Tailscale | reaching the node from anywhere; nodes reaching each other | `planetai mesh` |
| Meshtastic (LoRa) | sensors and alerts where there is no WiFi | `planetai meshtastic` |
| Reticulum (LXMF) | encrypted messages when the internet is gone | `planetai reticulum` |

## Tailscale

`planetai mesh` installs the client (with Homebrew on a Mac) and joins the tailnet under the node's name, asking
you once to approve it in a browser. The node then answers as `<name>.<tailnet>.ts.net` from any of your devices,
with no port open on any router. `planetai mesh status` shows the tailnet; `planetai mesh down` leaves it. When a
district node exists, `PARENT_API_URL` is its tailnet hostname.
A child signs what it pushes with its node's key, and the parent pins the child's name to that key the first time it
hears from it ([Sharing](site/sharing.md)).

On Linux it turns on Tailscale SSH, so `ssh <name>` needs no keys; on a Mac it is ordinary `ssh` over the tailnet,
with Remote Login on. Where a third-party coordinator is ruled out, self-hosted Headscale replaces only the login
server.

## Meshtastic

One gateway radio with WiFi uplinks the mesh to a broker on the node, field radios carry sensors on batteries, and a
shelf radio paired to a phone receives alerts with no internet. A LoRa frame is about 200 bytes, a few a minute,
enough for telemetry and one-line alerts. Everything about the radios is on [Radios](MESHTASTIC.md).

## Reticulum

The bridge container gives the node an LXMF address. It lives in its own repository, [`fabcity/planetai-reticulum`](https://github.com/fabcity/planetai-reticulum), which
`planetai reticulum` fetches at a pinned commit and builds on the node. On a private node an `act` alert ends with the answers it takes, `↩ done 45 · not now 45`, and an answer sent from Sideband, `done <id>`, records an action; a community node asks nobody to act, so its alerts carry no answers and it answers none. Alerts go
to `RETICULUM_ALERT_DESTINATIONS`. With `RETICULUM_PRESENCE=1` it also announces the node's name, id, version, kind
and its H3 cell rounded to `RETICULUM_PRESENCE_RES` (3 by default, never finer than 6), every half hour and again within a minute of any of them changing. It runs over TCP; an RNode
LoRa interface is a commented block in its `config.tpl`, which becomes `config/reticulum/config`. `rns` and `lxmf` are pinned and are under the Reticulum License,
which is not an open licence: [docs/decisions/2026-10-23-reticulum-licence.md](decisions/2026-10-23-reticulum-licence.md).

Nodes hear each other through a hub ([SPEC_hub](SPEC_hub.md)). `planetai reticulum` asks whether to dial the Fab City
hub, node #1. The last question of `planetai setup`, "Let other PLANETAI nodes see this node?", is the same choice, with
no as the default there. On yes it writes a `[[Fab City hub]]` block into `config/reticulum/config`: a
`PipeInterface` running `openssl s_client` to `fabalabbali.tail71245c.ts.net:443`, because Tailscale Funnel carries
the hub's port 4242 and takes only TLS. Nothing opens on the dialling node's router. The hub's own bridge has
`enable_transport = Yes`, and `curl localhost:4243/health` on any node lists its interfaces and whether each is up.
`planetai doctor` fails its hub line when presence is on and the node dials no hub. With the bridge running,
`planetai hello` sends this node's entry to the programme's inbox over Reticulum, with no GitHub account, and sends
nothing until you type yes.

## What connects to what

```
sensors (WiFi)  ──HTTP──▶ node ◀──MQTT── gateway radio ◀──LoRa── field radios, shelf radio
                          │
                          ├──Telegram──▶ phones          (internet)
                          ├──LoRa (via gateway)──▶ shelf radio    (no internet needed)
                          ├──LXMF──▶ Sideband           (no internet needed)
                          ├──MQTT discovery──▶ Home Assistant
                          └──Tailscale──▶ you, other nodes, a district
```

Raw readings never leave the house on any of these. Home Assistant, on your own network, gets each sensor's latest
value, a parent gets hourly means, and alerts go to the people who act on them.
