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

# Pull stateful Pi databases (Spoolman, Moonraker, Krig, mmu_vars) to laptop backup dir
backup-state host="voron.home.arpa" user="pi" dest="~/Backups/voron-state":
    #!/usr/bin/env bash
    set -euo pipefail
    DEST_DIR="$(eval echo "{{dest}}")"
    STAMP="$(date +%Y-%m-%d_%H%M%S)"
    SNAP="$DEST_DIR/$STAMP"
    mkdir -p "$SNAP"
    # Use sqlite3 .backup remotely when available for crash-safe snapshots
    ssh {{user}}@{{host}} '
        set -euo pipefail
        mkdir -p /tmp/voron-state-snap
        for pair in \
            "$HOME/.local/share/spoolman/spoolman.db:spoolman.db" \
            "$HOME/printer_data/database/moonraker-sql.db:moonraker-sql.db" \
            "$HOME/printer_data/krig_data/krig.db:krig.db"; do
            src="${pair%%:*}"; dst="/tmp/voron-state-snap/${pair##*:}"
            if [ -f "$src" ]; then
                if command -v sqlite3 >/dev/null 2>&1; then
                    sqlite3 "$src" ".backup '\''$dst'\''"
                else
                    cp -a "$src" "$dst"
                fi
            fi
        done
        [ -f "$HOME/Spoolman/.env" ] && cp -a "$HOME/Spoolman/.env" /tmp/voron-state-snap/spoolman.env
        [ -f "$HOME/printer_data/config/mmu/mmu_vars.cfg" ] && cp -a "$HOME/printer_data/config/mmu/mmu_vars.cfg" /tmp/voron-state-snap/mmu_vars.cfg
    '
    rsync -a {{user}}@{{host}}:/tmp/voron-state-snap/ "$SNAP/"
    ssh {{user}}@{{host}} 'rm -rf /tmp/voron-state-snap'
    ln -sfn "$SNAP" "$DEST_DIR/latest"
    echo "State snapshot saved to $SNAP (latest -> $DEST_DIR/latest)"

# Restore stateful databases from laptop backup dir onto a freshly bootstrapped Pi
restore-state host="voron.home.arpa" user="pi" src="~/Backups/voron-state/latest":
    #!/usr/bin/env bash
    set -euo pipefail
    SRC_DIR="$(eval echo "{{src}}")"
    if [ ! -d "$SRC_DIR" ]; then
        echo "Backup directory not found: $SRC_DIR" >&2
        exit 1
    fi
    ssh {{user}}@{{host}} 'sudo systemctl stop Spoolman moonraker || true; mkdir -p ~/.local/share/spoolman ~/printer_data/database ~/printer_data/krig_data'
    [ -f "$SRC_DIR/spoolman.db" ]      && scp "$SRC_DIR/spoolman.db"      {{user}}@{{host}}:~/.local/share/spoolman/spoolman.db
    [ -f "$SRC_DIR/spoolman.env" ]     && scp "$SRC_DIR/spoolman.env"     {{user}}@{{host}}:~/Spoolman/.env
    [ -f "$SRC_DIR/moonraker-sql.db" ] && scp "$SRC_DIR/moonraker-sql.db" {{user}}@{{host}}:~/printer_data/database/moonraker-sql.db
    [ -f "$SRC_DIR/krig.db" ]          && scp "$SRC_DIR/krig.db"          {{user}}@{{host}}:~/printer_data/krig_data/krig.db
    [ -f "$SRC_DIR/mmu_vars.cfg" ]     && scp "$SRC_DIR/mmu_vars.cfg"     {{user}}@{{host}}:~/printer_data/config/mmu/mmu_vars.cfg
    ssh {{user}}@{{host}} 'sudo systemctl start Spoolman moonraker'
    echo "Restored state from $SRC_DIR and restarted Spoolman & Moonraker."

# Flash-and-go: inject cloud-init user-data & network-config onto a freshly flashed Pi OS Trixie bootfs
prepare-sd bootfs="/run/media/joe/bootfs":
    #!/usr/bin/env bash
    set -euo pipefail
    BOOT="{{bootfs}}"
    if [ ! -d "$BOOT" ] || [ ! -f "$BOOT/config.txt" ]; then
        echo "Expected a mounted Raspberry Pi OS bootfs partition at: $BOOT" >&2
        echo "Pass bootfs=/path/to/bootfs if mounted elsewhere." >&2
        exit 1
    fi

    # Optional local secrets file (never committed): WIFI_SSID, WIFI_PASSWORD, WIFI_COUNTRY, SSH_PUBKEY_FILE
    ENV_FILE="$HOME/.config/voron-bootstrap.env"
    if [ -f "$ENV_FILE" ]; then
        # shellcheck disable=SC1090
        source "$ENV_FILE"
    fi

    # Resolve SSH public key
    PUBKEY_FILE="${SSH_PUBKEY_FILE:-}"
    if [ -z "$PUBKEY_FILE" ]; then
        for cand in "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_rsa.pub"; do
            if [ -f "$cand" ]; then PUBKEY_FILE="$cand"; break; fi
        done
    fi
    if [ -z "$PUBKEY_FILE" ] || [ ! -f "$PUBKEY_FILE" ]; then
        echo "No SSH public key found. Set SSH_PUBKEY_FILE in $ENV_FILE." >&2
        exit 1
    fi
    SSH_PUBKEY="$(cat "$PUBKEY_FILE")"
    TIMEZONE="${TIMEZONE:-$(timedatectl show -p Timezone --value 2>/dev/null || echo UTC)}"

    # Render user-data
    sed \
        -e "s|__SSH_PUBKEY__|${SSH_PUBKEY}|g" \
        -e "s|__TIMEZONE__|${TIMEZONE}|g" \
        bootstrap/cloud-init/user-data.tmpl > "$BOOT/user-data"

    # Ensure meta-data exists for NoCloud
    [ -f "$BOOT/meta-data" ] || printf 'instance-id: voron-pi4\nlocal-hostname: voron\n' > "$BOOT/meta-data"

    # Optionally render network-config if Wi-Fi credentials are configured
    if [ -n "${WIFI_SSID:-}" ] && [ -n "${WIFI_PASSWORD:-}" ]; then
        WIFI_COUNTRY="${WIFI_COUNTRY:-US}"
        sed \
            -e "s|__WIFI_SSID__|${WIFI_SSID}|g" \
            -e "s|__WIFI_PASSWORD__|${WIFI_PASSWORD}|g" \
            -e "s|__WIFI_COUNTRY__|${WIFI_COUNTRY}|g" \
            bootstrap/cloud-init/network-config.tmpl > "$BOOT/network-config"
        echo "Wrote $BOOT/network-config (Ethernet + Wi-Fi '$WIFI_SSID')."
    else
        echo "No WIFI_SSID/WIFI_PASSWORD set in $ENV_FILE — leaving network-config untouched (Ethernet DHCP / Imager settings)."
    fi

    sync
    echo "Wrote $BOOT/user-data (key: $PUBKEY_FILE, tz: $TIMEZONE)."
    echo "Safely eject the SD card, boot the Pi, and wait ~5-10 min for auto-bootstrap + reboot."
    echo "Then run: just restore-state"


