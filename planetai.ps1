#!/usr/bin/env pwsh
# planetai wrapper for Windows/PowerShell
# Usage: .\planetai.ps1 <command> [args]

param(
    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$Arguments
)

$command = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "help" }
$args = if ($Arguments.Count -gt 1) { $Arguments[1..($Arguments.Count-1)] -join " " } else { "" }

# The full CLI is bin/planetai, a bash script. Everything this wrapper does not do natively in PowerShell is handed to
# it through Git Bash, so `.\planetai.ps1 hello`, `radio`, `packs add ...` and the rest work from PowerShell.
# mktemp hands out /tmp/..., which Git Bash's own tools read but Windows programs do not: curl.exe (bridge and wild-pack
# downloads failed with "curl: (23) ... ERROR on write"), python.exe, docker. With MSYS_NO_PATHCONV=1 nothing converts
# it, so temp files go under the C:/... form of the same folder, which both sides read.
$tmpdirFix = 'export TMPDIR=$(cygpath -m /tmp);'

function Invoke-PlanetaiCli([string[]]$CliArgs) {
    $bash = @("$env:ProgramFiles\Git\bin\bash.exe", "${env:ProgramFiles(x86)}\Git\bin\bash.exe", "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe") |
        Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (-not $bash) { Write-Host "Git Bash not found; install Git for Windows, or run ./bin/planetai from Git Bash." -ForegroundColor Red; exit 1 }
    $env:MSYS_NO_PATHCONV = "1"
    $env:PYTHONUTF8 = "1"; $env:PYTHONIOENCODING = "utf-8"   # Windows Python prints ticks and arrows instead of crashing on cp1252
    # each argument single-quoted for bash, so names with spaces (radio provision "Roof relay") arrive whole
    $quoted = ($CliArgs | ForEach-Object { "'" + ($_ -replace "'", "'\''") + "'" }) -join " "
    $root = $PSScriptRoot -replace '\\', '/'
    # bin/planetai calls python3; on Windows that is often missing or the Microsoft Store stub, so fall back to python
    # (passed in an environment variable: Windows PowerShell 5.1 garbles double quotes inside a native argument)
    $env:PLANETAI_PY_SHIM = 'python3 -c 1 >/dev/null 2>&1 || { python3() { python "$@"; }; export -f python3; }; ' + $tmpdirFix
    & $bash -lc "eval `$PLANETAI_PY_SHIM; cd '$root' && ./bin/planetai $quoted"
    exit $LASTEXITCODE
}

# Map common planetai commands to API calls or docker exec
switch ($command) {
    "status" {
        Write-Host "=== Node Status ===" -ForegroundColor Green
        docker compose ps
        Write-Host "`n=== Node Health ===" -ForegroundColor Green
        docker exec planetai-app-1 python -c "import httpx; r = httpx.get('http://localhost:8080/health'); print(r.text)"
    }
    "backup" {
        Write-Host "Creating backup..." -ForegroundColor Green
        $timestamp = Get-Date -Format 'yyyy-MM-dd-HHmmss'
        docker exec planetai-db-1 pg_dump -U planetai planetai > "backups/planetai-$timestamp.sql"
        Write-Host "Backup created: backups/planetai-$timestamp.sql" -ForegroundColor Green
    }
    "logs" {
        docker compose logs -f app
    }
    "ui" {
        Write-Host "Dashboard: http://localhost:8080/ui" -ForegroundColor Green
        $token = Select-String -Path .env -Pattern "ADMIN_TOKEN=" | ForEach-Object { $_.ToString().Split('=')[1] }
        Write-Host "Admin Token: $token" -ForegroundColor Yellow
    }
    "config" {
        if ($args -like "list*" -or $args -eq "") {
            Write-Host "=== Current Configuration ===" -ForegroundColor Green
            Get-Content .env | Where-Object { $_ -and -not $_.StartsWith("#") } | Sort-Object
        }
        elseif ($args -like "get *") {
            $key = ($args -split " ")[1]
            Select-String -Path .env -Pattern "^$key=" | ForEach-Object { Write-Host $_.ToString() }
        }
        elseif ($args -like "set *") {
            $parts = $args -split " ", 3
            $key = $parts[1]
            $value = $parts[2]
            Write-Host "Setting $key=$value" -ForegroundColor Green
            (Get-Content .env) -replace "^$key=.*", "$key=$value" | Set-Content .env
            docker compose restart app
        }
        else {
            Write-Host "Usage: .\planetai.ps1 config [list|get KEY|set KEY VALUE]"
        }
    }
    "test-alert" {
        Write-Host "Firing test alert..." -ForegroundColor Green
        $token = Select-String -Path .env -Pattern "ADMIN_TOKEN=" | ForEach-Object { $_.ToString().Split('=')[1] }
        docker exec planetai-app-1 python -c "import httpx; r = httpx.post('http://localhost:8080/test-alert', headers={'Authorization': 'Bearer $token'}); print(r.json())"
    }
    "cells" {
        Write-Host "=== Index Cells ===" -ForegroundColor Green
        docker exec planetai-app-1 python -c "import httpx; r = httpx.get('http://localhost:8080/cells'); print(r.text)" | ConvertFrom-Json | Format-Table
    }
    "sensors" {
        Write-Host "=== Sensors ===" -ForegroundColor Green
        docker exec planetai-app-1 python -c "import httpx; r = httpx.get('http://localhost:8080/sensors'); print(r.text)" | ConvertFrom-Json | Format-Table
    }
    "restart" {
        Write-Host "Restarting node..." -ForegroundColor Green
        docker compose restart
    }
    "stop" {
        Write-Host "Stopping node..." -ForegroundColor Green
        docker compose down
    }
    "start" {
        Write-Host "Starting node..." -ForegroundColor Green
        docker compose up -d
    }
    "update" {
        # Since v0.83 the node's own update.sh backs up, migrates the schema, checks wild packs, rebuilds the app AND
        # the Reticulum bridge (fetched from fabcity/planetai-reticulum) and stamps NODE_VERSION. Run it through Git Bash.
        $bash = @("$env:ProgramFiles\Git\bin\bash.exe", "${env:ProgramFiles(x86)}\Git\bin\bash.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $bash) { Write-Host "Git Bash not found; install Git for Windows, or run ./update.sh from Git Bash." -ForegroundColor Red; exit 1 }
        Write-Host "Updating planetai-node with update.sh (Git Bash)..." -ForegroundColor Green
        $env:MSYS_NO_PATHCONV = "1"
        $env:PYTHONUTF8 = "1"; $env:PYTHONIOENCODING = "utf-8"   # Windows Python prints the checklist's tick marks instead of crashing on cp1252
        # update.sh pulls origin/<this branch>; fabcity has no singapore-node, so a node branch updates from what is here
        $branch = (git rev-parse --abbrev-ref HEAD 2>$null)
        if ($branch -and $branch -ne "main" -and "$args" -notmatch "--no-pull") { $args = "--no-pull $args".Trim(); Write-Host "On branch ${branch}: not pulling (merge upstream into the branch yourself)." -ForegroundColor Yellow }
        $env:PLANETAI_TMPDIR_FIX = $tmpdirFix
        & $bash -lc "eval `$PLANETAI_TMPDIR_FIX cd '$($PSScriptRoot -replace '\\','/')' && ./update.sh $($args -join ' ')"
        if ($LASTEXITCODE -ne 0) { Write-Host "update.sh stopped (exit $LASTEXITCODE): the node keeps the version it had." -ForegroundColor Red }
        powershell -File planetai.ps1 status
    }
    "doctor" {
        Write-Host "Running diagnostics..." -ForegroundColor Green
        Write-Host "`n1. Docker status" -ForegroundColor Cyan
        docker compose ps
        
        Write-Host "`n2. Container health" -ForegroundColor Cyan
        docker inspect planetai-db-1 --format='DB: {{.State.Health.Status}}'
        docker inspect planetai-app-1 --format='App: {{.State.Status}}'
        
        Write-Host "`n3. Node health" -ForegroundColor Cyan
        docker exec planetai-app-1 python -c "import httpx, json; r=httpx.get('http://localhost:8080/health'); h=r.json(); print('OK:', h['ok'], '| Polls:', h['polls'])"
        
        Write-Host "`n4. Sensor count" -ForegroundColor Cyan
        docker exec planetai-app-1 python -c "import httpx; r=httpx.get('http://localhost:8080/sensors'); print('Sensors:', len(r.json()))"
        
        Write-Host "`n5. Recent alerts" -ForegroundColor Cyan
        docker exec planetai-app-1 python -c "import httpx; r=httpx.get('http://localhost:8080/alerts?limit=5'); print('Recent alerts:', len(r.json()))"
        
        Write-Host "`n6. Telegram status" -ForegroundColor Cyan
        $token = Select-String -Path .env -Pattern "TELEGRAM_BOT_TOKEN=" | ForEach-Object { $_.ToString().Split('=')[1] }
        if ($token -and $token.Length -gt 5) {
            Write-Host "Bot token: Configured" -ForegroundColor Green
        } else {
            Write-Host "Bot token: Not configured" -ForegroundColor Yellow
        }
        
        Write-Host "`nDiagnostics complete!" -ForegroundColor Green
    }
    "report" {
        if ($args -eq "" -or $args -eq "latest") {
            Write-Host "=== Latest Report ===" -ForegroundColor Green
            docker exec planetai-app-1 python -c "import httpx; r=httpx.get('http://localhost:8080/report/latest'); print(r.text)"
        }
        elseif ($args -like "now*") {
            Write-Host "Sending report now..." -ForegroundColor Green
            $token = Select-String -Path .env -Pattern "ADMIN_TOKEN=" | ForEach-Object { $_.ToString().Split('=')[1] }
            docker exec planetai-app-1 python -c "import httpx; r=httpx.post('http://localhost:8080/report/now', headers={'Authorization': 'Bearer $token'}); print(r.json())"
            Write-Host "Report sent!" -ForegroundColor Green
        }
        elseif ($args -like "every *") {
            $interval = ($args -split " ")[1]
            Write-Host "Setting report interval to $interval hours" -ForegroundColor Green
            if ($interval -in @("3", "4", "6", "8", "12", "24")) {
                powershell -File planetai.ps1 config set REPORT_EVERY $interval
            } else {
                Write-Host "Invalid interval. Must be: 3, 4, 6, 8, 12, or 24 hours" -ForegroundColor Yellow
            }
        }
        elseif ($args -like "at *") {
            $hour = ($args -split " ")[1]
            Write-Host "Setting report anchor to $hour:00" -ForegroundColor Green
            if ($hour -match "^[0-9]+$" -and $hour -ge 0 -and $hour -le 23) {
                powershell -File planetai.ps1 config set REPORT_ANCHOR $hour
            } else {
                Write-Host "Invalid hour. Must be 0-23" -ForegroundColor Yellow
            }
        }
        elseif ($args -like "level*") {
            $level = ($args -split " ")[1]
            Write-Host "Setting alert level to $level" -ForegroundColor Green
            if ($level -in @("act", "warn", "info")) {
                powershell -File planetai.ps1 config set ALERT_LEVEL $level
            } else {
                Write-Host "Invalid level. Must be: act, warn, or info" -ForegroundColor Yellow
            }
        }
        else {
            Write-Host "Usage: .\.\planetai.ps1 report [latest|now|every HOURS|at HOUR|level LEVEL]" -ForegroundColor Cyan
            Write-Host "`nExamples:"
            Write-Host "  .\.\planetai.ps1 report latest      - Show latest report"
            Write-Host "  .\.\planetai.ps1 report now         - Send report immediately"
            Write-Host "  .\.\planetai.ps1 report every 6     - Set to 6-hour interval (3/4/6/8/12/24)"
            Write-Host "  .\.\planetai.ps1 report at 6        - Start reports at 6 AM"
            Write-Host "  .\.\planetai.ps1 report level warn  - Alert level: act|warn|info"
        }
    }
    "help" {
        Write-Host @"
planetai CLI wrapper for Windows

Usage: .\planetai.ps1 <command> [args]

Commands:
  status              Node health and container status
  backup              Create database backup
  logs                Follow app logs (Ctrl+C to exit)
  ui                  Show dashboard URL and admin token
  config list         View all settings
  config get KEY      View one setting
  config set KEY VAL  Change a setting (restarts app)
  test-alert          Fire a test alert to Telegram
  cells               Show Index cells
  sensors             List all sensors
  restart             Restart all containers
  stop                Stop all containers
  start               Start all containers
  update              Back up, rebuild, and restart (git pull + docker build)
  doctor              Run diagnostics and show node health
  report              View or send reports (latest|now|every HOURS|at HOUR|level LEVEL)
  backup-schedule     Nightly backup in Task Scheduler at 03:17 (on|off|status)
  help                Show this help

Through the full CLI (bin/planetai, via Git Bash):
  hello [--remove]    List this node on every node's map (opens a pull request)
  setup               Ask four things, install, start
  preflight           Check this machine before setup
  telegram            Connect a Telegram bot (finds your chat id)
  act <id> <note>     Record what you did about alert <id>
  mesh [up|status|down]   Join the tailnet
  meshtastic          Broker + gateway radio settings, waits for the first packet
  broker              Broker for a Smart Citizen Kit or DIY node
  radio ...           LoRa radios: init, render, provision, url, gateway, federate, list, doctor
  reticulum           LXMF address over TCP or LoRa
  homeassistant (ha)  Publish sensors and alerts to Home Assistant
  packs [install|add|cron|...]   Packs loaded, wild packs, install queue
  place [slug]        The Fab City Index place this node belongs to
  sources             The node's data sources
  storage [set ...]   Where data, backups and exports go
  restore <file>      Replace the database with a dump (safety backup first)
  ipfs                Publish each day's export to IPFS
  grafana [off]       Grafana panels beside the dashboard
  agent [local|stop]  Connect an AI agent / local model
  run <pack> <script> Run a script a pack ships
  children [forget N] On a parent: nodes pushing to it
  snapshot            One JSON of everything the node answers
  geocode <place>     What setup would find for a place name
  version             The version this folder is at
  remove              Take this node off the machine (asks twice)

  cli <command> ...   The full CLI's version of a command above, e.g. cli doctor, cli config, cli report last
"@ -ForegroundColor Cyan
    }
    "backup-schedule" {
        # Upstream schedules the nightly backup with cron (17 3 * * *), which Git Bash does not have, so on Windows it
        # never ran: backups/ only held the dumps update.sh takes. This registers the same job in Task Scheduler.
        # .\planetai.ps1 backup-schedule [on|off|status]
        $task = "PlanetAI nightly backup"
        $mode = if ($args) { "$args".Trim() } else { "on" }
        $existing = Get-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
        if ($mode -eq "off") {
            if ($existing) { Unregister-ScheduledTask -TaskName $task -Confirm:$false; Write-Host "Nightly backup unscheduled." -ForegroundColor Green }
            else { Write-Host "No nightly backup was scheduled." -ForegroundColor Yellow }
            break
        }
        if ($mode -eq "status") {
            if (-not $existing) { Write-Host "Not scheduled. Turn it on: .\planetai.ps1 backup-schedule" -ForegroundColor Yellow; break }
            $info = Get-ScheduledTaskInfo -TaskName $task
            Write-Host "Scheduled: daily at 03:17 (runs when the PC is next on if it was off or asleep)" -ForegroundColor Green
            Write-Host "  last run:    $($info.LastRunTime)  (result $($info.LastTaskResult); 0 is success)"
            Write-Host "  next run:    $($info.NextRunTime)"
            Write-Host "  last backup: $(Get-Content backups\LAST_OK -ErrorAction SilentlyContinue)  (UTC)"
            Write-Host "  log:         .planetai-backup.log"
            break
        }
        $bash = @("$env:ProgramFiles\Git\bin\bash.exe", "${env:ProgramFiles(x86)}\Git\bin\bash.exe", "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe") |
            Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
        if (-not $bash) { Write-Host "Git Bash not found; install Git for Windows first." -ForegroundColor Red; exit 1 }
        $root = $PSScriptRoot -replace '\\', '/'
        # no double quotes inside: Task Scheduler hands this line to bash.exe as it is
        $cmd = "export MSYS_NO_PATHCONV=1 PYTHONUTF8=1 TMPDIR=`$(cygpath -m /tmp); cd '$root' && { date; ./backup.sh; } >> .planetai-backup.log 2>&1"
        $action = New-ScheduledTaskAction -Execute $bash -Argument "-lc `"$cmd`"" -WorkingDirectory $PSScriptRoot
        $trigger = New-ScheduledTaskTrigger -Daily -At "03:17"
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopIfGoingOnBatteries -AllowStartIfOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2)
        Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Settings $settings `
            -Description "planetai-node backup.sh: database dump, yesterday's export, copies (planetai.ps1 backup-schedule)" -Force | Out-Null
        Write-Host "Nightly backup scheduled: daily at 03:17, as $env:USERNAME, while you are signed in." -ForegroundColor Green
        Write-Host "  A run missed while the PC was off or asleep starts when it is next on. Docker Desktop has to be running."
        Write-Host "  Run one now to check it:  Start-ScheduledTask -TaskName '$task'   then  .\planetai.ps1 backup-schedule status"
    }
    "hello" {
        # list this node on every node's map: shows the public entry, then opens the pull request (--remove takes it off)
        Invoke-PlanetaiCli $Arguments
    }
    "cli" {
        # the full bash CLI for a command this wrapper also handles natively: .\planetai.ps1 cli doctor
        if ($Arguments.Count -lt 2) { Invoke-PlanetaiCli @("help") } else { Invoke-PlanetaiCli $Arguments[1..($Arguments.Count-1)] }
    }
    default {
        # everything else (setup, telegram, act, mesh, meshtastic, broker, radio, reticulum, homeassistant, packs,
        # place, sources, storage, restore, ipfs, grafana, agent, run, children, snapshot, geocode, version, remove, ...)
        # goes to bin/planetai, which names the command itself if it does not know it
        Invoke-PlanetaiCli $Arguments
    }
}
