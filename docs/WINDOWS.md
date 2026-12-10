# Running a node on Windows with Docker Desktop

Upstream supports Windows through WSL2 only (`tools/preflight.sh`). The Singapore node runs natively instead: Docker
Desktop for the containers, and Git for Windows (Git Bash) for the `planetai` CLI, which is a bash script. Nothing in
`bin/planetai` recognises Git Bash (`uname -s` there says `MINGW64_NT-…`), so every branch for the operating system
falls through to its Linux or default case. This page is what that took, written for anyone setting up a node the
same way. Found and fixed on this node in December 2026, at upstream v0.93.0.

## What you need

- Windows 10 22H2 or 11, with 8 GB of memory or more
- Docker Desktop, running whenever the node should be
- Git for Windows (it brings Git Bash, `curl`, `tar`, `ssh-keygen`, `openssl`, `sha256sum`)
- Python 3 on the PATH (the CLI runs small Python snippets on the host)
- `gh`, logged in, if you want `planetai hello` to open its pull request on GitHub

## `planetai.ps1`: the PowerShell front door

PowerShell does not run commands from the current folder, and `bin/planetai` needs bash, so typing `planetai hello`
fails. Use the wrapper from the `planetai-node` folder:

```powershell
.\planetai.ps1 help                   # what it does natively and what it passes on
.\planetai.ps1 status                 # native: containers and /health
.\planetai.ps1 hello                  # passed to bin/planetai through Git Bash
.\planetai.ps1 cli doctor             # the full CLI's version of a command the wrapper also does natively
.\planetai.ps1 update                 # update.sh through Git Bash; on a branch other than main it does not pull
.\planetai.ps1 backup-schedule        # the nightly backup in Task Scheduler (on | off | status)
```

A command the wrapper does not handle itself goes to `bin/planetai`, so every CLI command works, `radio`, `packs`,
`reticulum` and `telegram` among them. Before handing over, the wrapper:

- sets `MSYS_NO_PATHCONV=1`, so Git Bash does not rewrite container paths such as `/app/...` into `C:\...`;
- points `TMPDIR` at the `C:/...` form of Git Bash's temp folder, so the Windows programs the CLI calls (`curl.exe`,
  `python.exe`, `docker.exe`) can open the temp files it makes;
- uses `python` when Git Bash has no working `python3` (often only the Microsoft Store placeholder);
- sets `PYTHONUTF8=1`, so Windows Python prints the CLI's ticks and arrows instead of failing on cp1252;
- quotes each argument for bash, so a name with spaces arrives whole.

## Fixed on this branch

| What broke | Why | Fix |
|---|---|---|
| The nightly backup never ran | it is a cron line, and Git Bash has no cron; `backups/` only held the dumps `update.sh` takes | `.\planetai.ps1 backup-schedule`: `backup.sh` daily at 03:17 in Task Scheduler, catching up after sleep |
| The Reticulum bridge stayed on an old build, so `planetai hello` over Reticulum failed | `curl.exe` could not write `/tmp/.../r.tgz` (curl error 23) | `TMPDIR` in its `C:/` form (wrapper) |
| …then the archive would not open | GNU `tar` reads `C:/...` as host `C:` ("Cannot connect to C: resolve failed") | `tar xzf - < file` in `bin/planetai` (bridge and `packs add`) |
| `planetai hello` could not write `registry.json` | Windows Python cannot open `/tmp/...` | `cygpath -m` in `bin/planetai` |
| `planetai hello` stopped after forking | a fork renamed since it was made is cloned under its own name | `hello` takes the folder the clone made (also a bug on Linux and macOS) |
| Running Git commands from Linux tools showed every file changed | Git for Windows checks files out with CRLF (`core.autocrlf=true`) | run git with `-c core.autocrlf=true` from WSL or a container; nothing to change on Windows |

## Still broken on Windows

Found by reading the CLI against this node's logs. None of these is fixed here yet; each says what you would see.

1. **The broker password, from plain Git Bash.** `planetai meshtastic`, `broker` and `homeassistant` write the
   password with `docker run -v "$PWD/config/mosquitto:/m"`. Git Bash turns `/m` into `M:\`, and Docker answers
   "invalid volume specification … ;M:\". Run them through `planetai.ps1`, which turns that rewriting off. The fix
   upstream would take the host path from `pwd -W` and set `MSYS_NO_PATHCONV=1` on that one call.
2. **Scripts that run inside Linux containers have CRLF line endings.** There is no `.gitattributes`, so on Windows
   `config/grafana/role.sh` is checked out with CRLF, and Alpine's `sh` fails on `set -eu\r`: with the `grafana`
   profile on, Grafana's database login is never made. Fix: a `.gitattributes` with `*.sh text eol=lf`,
   `bin/planetai text eol=lf` and `config/** text eol=lf`. (`mosquitto.conf` is CRLF too, and mosquitto does not mind.)
3. **`planetai radio`** runs `python3 "$HOME_DIR/tools/radio.py"`, an absolute `/c/Users/...` path that Windows Python
   cannot open with path rewriting off. Fix: `tools/radio.py` (the CLI is already in that folder) or `cygpath -m`.
4. **`planetai radio gateway --install`** knows launchd and systemd only. On Windows it writes a systemd unit, `systemctl`
   fails, and it prints Linux instructions. A radio set up as a WiFi gateway does not need it.
5. **The LAN address** comes from `ip route` or `hostname -I`, and Git Bash has neither, so commands that print where to
   point a gateway or Home Assistant show `<this machine LAN IP>` or a blank. Find it with `ipconfig`.
6. **`planetai mesh`** has no Windows way to install Tailscale and calls `sudo`. Install Tailscale for Windows by hand.
7. **"Open the dashboard"** uses `open` or `xdg-open` and falls back to printing the address.
8. **Installing or updating from a release tarball** (not a git checkout) hits the same `tar` problem as the bridge did.
   This node is a git checkout, so it has not.
9. **`planetai doctor` says "nightly backup scheduled" fails** even with `backup-schedule` on, because it reads only
   `crontab -l`. Use `.\planetai.ps1 backup-schedule status`.

## Checked and fine

`.env` stays LF, and `planetai config set` edits it correctly. Release signatures verify (Git Bash's own `ssh-keygen`
reads either kind of path). `df`, `du`, `sha256sum` and `openssl` are there. Prompts work through the wrapper. pyserial
lists the radio as a COM port. `backup.sh` uses relative paths throughout.

## Sent upstream

Changes that cost Linux and macOS nothing go to fabcity/planetai-node as small pull requests from `main`: the pack loader
that keeps an adapter's state between polls, and the `hello` fixes for a renamed fork and Windows paths. The `tar` fix
and items 1 to 5 above are next.
