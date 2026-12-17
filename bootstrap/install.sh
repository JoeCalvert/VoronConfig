#!/usr/bin/env bash
# Idempotent Voron Pi 4 bootstrap script.
# Run on a fresh Raspberry Pi OS Lite (64-bit) image as user `pi`:
#
#   git clone https://github.com/JoeCalvert/VoronConfig.git ~/printer_data/config
#   bash ~/printer_data/config/bootstrap/install.sh
#
# Re-running is safe; individual phases can be run with:
#   bash ~/printer_data/config/bootstrap/install.sh --only system
#   bash ~/printer_data/config/bootstrap/install.sh --only addons

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYS_DIR="$SCRIPT_DIR/system"
CONFIG_DIR="${HOME}/printer_data/config"
USER_NAME="${USER:-pi}"

ONLY_PHASE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --only) ONLY_PHASE="${2:-}"; shift 2 ;;
        -h|--help)
            echo "Usage: $0 [--only system|core|addons|helixscreen|spoolman|config]"
            exit 0
            ;;
        *) echo "Unknown argument: $1" >&2; exit 1 ;;
    esac
done

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

should_run() {
    [[ -z "$ONLY_PHASE" || "$ONLY_PHASE" == "$1" ]]
}

clone_or_pull() {
    local url="$1" dir="$2" branch="${3:-}"
    if [[ -d "$dir/.git" ]]; then
        git -C "$dir" pull --ff-only || true
    else
        if [[ -n "$branch" ]]; then
            git clone -b "$branch" "$url" "$dir"
        else
            git clone "$url" "$dir"
        fi
    fi
}

# ---------------------------------------------------------------------------
# 1. OS / System tweaks (CANBus, CPU pinning, tmpfs logs, ModemManager, boot)
# ---------------------------------------------------------------------------
phase_system() {
    log "Phase 1: System packages, CANBus, CPU pinning, tmpfs logs, boot config"

    sudo apt-get update
    sudo apt-get install -y \
        git curl wget unzip jq rsync python3-venv python3-pip \
        can-utils nginx libatlas-base-dev

    # Mask ModemManager so it never probes USB serial/CAN adapters
    sudo systemctl stop ModemManager.service 2>/dev/null || true
    sudo systemctl mask ModemManager.service

    # CANBus via systemd-networkd (1 Mbps, txqueuelen 128, non-blocking boot)
    sudo install -Dm644 "$SYS_DIR/10-can.link" /etc/systemd/network/10-can.link
    sudo install -Dm644 "$SYS_DIR/25-can.network" /etc/systemd/network/25-can.network
    sudo systemctl enable systemd-networkd.service

    # Pin Klipper/Kalico to cores 2-3 to avoid UI/network jitter
    sudo install -Dm644 "$SYS_DIR/klipper-override.conf" \
        /etc/systemd/system/klipper.service.d/override.conf

    # Mount printer_data/logs on tmpfs (200M) to reduce SD wear & I/O stalls
    mkdir -p "$HOME/printer_data/logs"
    local fstab_line="tmpfs /home/${USER_NAME}/printer_data/logs/ tmpfs defaults,noatime,nosuid,nodev,noexec,mode=0755,uid=$(id -u),gid=$(id -g),size=200M 0 0"
    if ! grep -qF "/printer_data/logs/" /etc/fstab; then
        echo "$fstab_line" | sudo tee -a /etc/fstab >/dev/null
    fi

    # Append Voron Pi 4 boot config block once
    local boot_cfg="/boot/firmware/config.txt"
    if [[ -f "$boot_cfg" ]] && ! grep -qF "Voron Pi 4 boot configuration" "$boot_cfg"; then
        printf '\n' | sudo tee -a "$boot_cfg" >/dev/null
        cat "$SYS_DIR/config-voron.txt" | sudo tee -a "$boot_cfg" >/dev/null
    fi

    # Allow user systemd units (krig-watch) to run at boot without login
    sudo loginctl enable-linger "$USER_NAME"

    sudo systemctl daemon-reload
}

# ---------------------------------------------------------------------------
# 2. Core stack: Kalico (as ~/klipper), Moonraker, Fluidd, Crowsnest
# ---------------------------------------------------------------------------
phase_core() {
    log "Phase 2: Core stack (Kalico, Moonraker, Fluidd, Crowsnest)"

    mkdir -p "$HOME/printer_data"/{comms,config,database,gcodes,logs,systemd}

    # Kalico (installed at ~/klipper so all addons/scripts work seamlessly)
    clone_or_pull https://github.com/KalicoCrew/kalico.git "$HOME/klipper" main
    if [[ ! -d "$HOME/klippy-env" ]]; then
        "$HOME/klipper/scripts/install-debian.sh"
    fi

    # Moonraker
    clone_or_pull https://github.com/Arksine/moonraker.git "$HOME/moonraker" master
    if [[ ! -d "$HOME/moonraker-env" ]]; then
        "$HOME/moonraker/scripts/install-moonraker.sh"
    fi

    # Fluidd web UI
    if [[ ! -d "$HOME/fluidd" ]]; then
        mkdir -p "$HOME/fluidd"
        curl -sSL https://github.com/fluidd-core/fluidd/releases/latest/download/fluidd.zip -o /tmp/fluidd.zip
        unzip -qo /tmp/fluidd.zip -d "$HOME/fluidd"
        rm -f /tmp/fluidd.zip
        echo "NOTE: Configure /etc/nginx/sites-available/fluidd (or install via KIAUH) if not using MainsailOS/FluiddPi."
    fi

    # Crowsnest (camera streamer)
    clone_or_pull https://github.com/mainsail-crew/crowsnest.git "$HOME/crowsnest" master
    if [[ ! -f /etc/systemd/system/crowsnest.service ]]; then
        (cd "$HOME/crowsnest" && sudo make install)
    fi
}

# ---------------------------------------------------------------------------
# 3. Active Klipper / Moonraker addons & MCU flashing tools
# ---------------------------------------------------------------------------
phase_addons() {
    log "Phase 3: Active Klipper/Moonraker addons"

    # Beacon Surface Scanner
    clone_or_pull https://github.com/beacon3d/beacon_klipper.git "$HOME/beacon_klipper" master
    "$HOME/beacon_klipper/install.sh"

    # Klipper TMC Autotune
    clone_or_pull https://github.com/andrewmcgr/klipper_tmc_autotune.git "$HOME/klipper_tmc_autotune" main
    "$HOME/klipper_tmc_autotune/install.sh"

    # Klippain Shake&Tune
    clone_or_pull https://github.com/Frix-x/klippain-shaketune.git "$HOME/klippain_shaketune" main
    "$HOME/klippain_shaketune/install.sh"

    # Klipper LED Effect
    clone_or_pull https://github.com/julianschill/klipper-led_effect.git "$HOME/klipper-led_effect" master
    "$HOME/klipper-led_effect/install-led_effect.sh"

    # Voron Klipper Extensions
    clone_or_pull https://github.com/voidtrance/voron-klipper-extensions.git "$HOME/voron-klipper-extensions" master
    "$HOME/voron-klipper-extensions/install-extensions.sh"

    # Happy-Hare (MMU) — run interactive installer if not yet linked
    clone_or_pull https://github.com/moggieuk/Happy-Hare.git "$HOME/Happy-Hare" main
    if [[ ! -L "$HOME/klipper/klippy/extras/mmu/__init__.py" ]]; then
        echo "NOTE: Run '~/Happy-Hare/install.sh -i' to link Happy-Hare extras & moonraker component (existing mmu/ config is already in VoronConfig)."
    fi

    # MCU flashing tools: Katapult + UKAM
    clone_or_pull https://github.com/Arksine/katapult.git "$HOME/katapult" master
    clone_or_pull https://github.com/fbeauKmi/update_klipper_and_mcus.git "$HOME/ukam" main
}

# ---------------------------------------------------------------------------
# 4. HelixScreen (replaces KlipperScreen)
# ---------------------------------------------------------------------------
phase_helixscreen() {
    log "Phase 4: HelixScreen"
    if [[ ! -x "$HOME/helixscreen/bin/helix-screen" ]]; then
        curl -sSL https://raw.githubusercontent.com/prestonbrown/helixscreen/main/scripts/install.sh | bash
    else
        echo "HelixScreen already installed."
    fi
}

# ---------------------------------------------------------------------------
# 5. Spoolman
# ---------------------------------------------------------------------------
phase_spoolman() {
    log "Phase 5: Spoolman"
    if [[ ! -d "$HOME/Spoolman" ]]; then
        local url
        url="$(curl -sSL https://api.github.com/repos/Donkie/Spoolman/releases/latest \
            | jq -r '.assets[] | select(.name == "spoolman.zip") | .browser_download_url')"
        mkdir -p "$HOME/Spoolman"
        curl -sSL "$url" -o /tmp/spoolman.zip
        unzip -qo /tmp/spoolman.zip -d "$HOME/Spoolman"
        rm -f /tmp/spoolman.zip
        (cd "$HOME/Spoolman" && bash scripts/install.sh)
    fi

    if [[ ! -f "$HOME/Spoolman/.env" ]]; then
        cp "$SYS_DIR/spoolman.env" "$HOME/Spoolman/.env"
    fi
    sudo install -Dm644 "$SYS_DIR/Spoolman.service" /etc/systemd/system/Spoolman.service
    sudo systemctl daemon-reload
    sudo systemctl enable --now Spoolman.service
}

# ---------------------------------------------------------------------------
# 6. VoronConfig git setup (enables `just sync` from laptop)
# ---------------------------------------------------------------------------
phase_config() {
    log "Phase 6: VoronConfig git working tree & Krig service"
    if [[ -d "$CONFIG_DIR/.git" ]]; then
        git -C "$CONFIG_DIR" config receive.denyCurrentBranch updateInstead
    fi

    # Install Krig user service unit (enable once ~/krig is installed)
    install -Dm644 "$SYS_DIR/krig-watch.service" \
        "$HOME/.config/systemd/user/krig-watch.service"
    systemctl --user daemon-reload || true
}

main() {
    should_run system      && phase_system
    should_run core        && phase_core
    should_run addons      && phase_addons
    should_run helixscreen && phase_helixscreen
    should_run spoolman    && phase_spoolman
    should_run config      && phase_config

    log "Bootstrap complete!"
    echo "Next steps:"
    echo "  1. Reboot so boot/config.txt, CANBus networkd, and tmpfs logs take effect."
    echo "  2. From your laptop, run: just restore-state"
    echo "  3. If Happy-Hare wasn't linked yet, run: ~/Happy-Hare/install.sh -i"
    echo "  4. Validate config: ~/klippy-env/bin/python3 ~/printer_data/config/tools/klipper_load_check.py --klipper ~/klipper"
}

main
