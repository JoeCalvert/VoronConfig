# VoronConfig — two-way git sync between laptop and ~/printer_data/config on the Pi

default:
    @just --list

# Two-way sync: commit any live Fluidd/SAVE_CONFIG edits on the Pi, rebase locally, push to Pi & GitHub, validate, and restart Klipper
sync host="voron.home.arpa" user="pi":
    #!/usr/bin/env bash
    set -euo pipefail
    REMOTE="{{user}}@{{host}}:printer_data/config"
    # 1. Auto-commit any live edits made in Fluidd / SAVE_CONFIG on the Pi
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
    # 4. Validate config on the Pi and restart Klipper
    ssh {{user}}@{{host}} '
        cd ~/printer_data/config
        python3 tools/check_deps.py
        ~/klippy-env/bin/python3 tools/klipper_load_check.py --klipper ~/klipper
        sudo systemctl restart klipper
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
