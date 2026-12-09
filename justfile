# VoronConfig — two-way git sync between laptop and ~/printer_data/config on the Pi

default:
    @just --list

# Two-way sync: commit any live Pi edits, rebase locally, push to Pi & GitHub, validate, and restart Kalico
sync host="voron.home.arpa" user="pi":
    #!/usr/bin/env bash
    set -euo pipefail
    REMOTE="{{user}}@{{host}}:printer_data/config"
    # 1. Auto-commit any live edits made in Fluidd / SAVE_CONFIG / HelixScreen on the Pi
    ssh {{user}}@{{host}} '
        cd ~/printer_data/config
        if [ -n "$(git status --porcelain)" ]; then
            git add -A
            git commit -m "chore(pi): live printer config edits"
        fi
    '
    # 2. Pull any live Pi commits into the local branch (rebase so nothing is overwritten)
    git fetch "$REMOTE" main
    git rebase FETCH_HEAD
    # 3. Push unified history to both the Pi (updates live working tree) and GitHub
    git push "$REMOTE" main
    git push origin main
    # 4. Validate config on the Pi and trigger a clean FIRMWARE_RESTART (so CAN MCUs reset cleanly)
    ssh {{user}}@{{host}} '
        cd ~/printer_data/config
        ~/klippy-env/bin/python3 tools/klipper_load_check.py --klipper ~/klipper
        curl -sf -X POST http://localhost:7125/printer/firmware_restart >/dev/null || sudo systemctl restart klipper
    '

# Fast macro-only sync: push & call Kalico RELOAD_GCODE_MACROS (zero Klipper restarts!)
reload host="voron.home.arpa" user="pi":
    #!/usr/bin/env bash
    set -euo pipefail
    REMOTE="{{user}}@{{host}}:printer_data/config"
    git push "$REMOTE" main
    git push origin main
    ssh {{user}}@{{host}} '
        curl -sf -X POST "http://localhost:7125/printer/gcode/script?script=RELOAD_GCODE_MACROS" >/dev/null
        echo "Macros reloaded live (no restart)."
    '

# Alias for sync
deploy host="voron.home.arpa" user="pi":
    @just sync {{host}} {{user}}

# Pull any live edits from the Pi without pushing or restarting
pull-live host="voron.home.arpa" user="pi":
    #!/usr/bin/env bash
    set -euo pipefail
    REMOTE="{{user}}@{{host}}:printer_data/config"
    ssh {{user}}@{{host}} '
        cd ~/printer_data/config
        if [ -n "$(git status --porcelain)" ]; then
            git add -A
            git commit -m "chore(pi): live printer config edits"
        fi
    '
    git fetch "$REMOTE" main
    git rebase FETCH_HEAD
