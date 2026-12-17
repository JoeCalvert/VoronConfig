# Voron Pi 4 — Clean Bootstrap From Scratch

Rebuild the Voron Raspberry Pi 4 cleanly onto a fresh SD card (or USB SSD) without dragging along years of old backups, unused repos, or legacy KlipperScreen/Debian crud.

## 1. Flash OS (Zero-Touch Networking & SSH)

Use **Raspberry Pi Imager**:
1. **OS:** Raspberry Pi OS Lite (64-bit) (Debian Trixie/Bookworm)
2. **OS Customisation** (gear icon / Edit Settings):
   - **Hostname:** `voron`
   - **Username:** `pi`
   - **Wi-Fi:** Pre-fill your SSID, password, and country *(or leave blank if using Ethernet — you can also manage Wi-Fi later directly on the printer's HelixScreen display via NetworkManager)*
   - **SSH:** Enable SSH with your laptop's public key
3. Flash, boot the Pi, and SSH in: `ssh pi@voron.local` (or `pi@voron.home.arpa`).

> **Tip (No-SD-card-wear option):** Your Pi 4 bootloader already has USB boot enabled (`BOOT_ORDER=0xf41`), so you can flash the exact same image to a small USB SSD/flash drive if the microSD slot or card gives trouble.

## 2. Run the Bootstrap Script

```bash
sudo apt-get update && sudo apt-get install -y git
git clone https://github.com/JoeCalvert/VoronConfig.git ~/printer_data/config
bash ~/printer_data/config/bootstrap/install.sh
sudo reboot
```

You can also run a single phase at any time:
```bash
bash ~/printer_data/config/bootstrap/install.sh --only system
bash ~/printer_data/config/bootstrap/install.sh --only addons
```

## 3. Restore Stateful Databases (From Your Laptop)

From `VoronConfig` on your laptop:
```bash
just restore-state
```
This restores `spoolman.db`, `moonraker-sql.db`, `krig.db`, and `mmu_vars.cfg` from your latest local backup (`~/Backups/voron-state/`), then restarts Spoolman and Moonraker.

## 4. Ongoing State Backups

Run periodically from your laptop (or via a systemd user timer):
```bash
just backup-state
```
This pulls the live SQLite databases (`spoolman.db`, `moonraker-sql.db`, `krig.db`) and runtime `mmu_vars.cfg` over SSH so an SD card failure never loses filament inventory or print history.

## What `bootstrap/install.sh` Configures

- **System & timeout fixes:**
  - `klipper.service.d/override.conf` (`CPUAffinity=2-3`)
  - `systemd-networkd` CANBus (`10-can.link` `TransmitQueueLength=128`, `25-can.network` `BitRate=1000000`, `RequiredForOnline=no`)
  - `ModemManager.service` masked
  - `tmpfs` (200 MB) for `~/printer_data/logs/`
  - `/boot/firmware/config.txt` (`vc4-kms-v3d`, `hdmi_drive=2`, `disable-bt`, `uart4`, `arm_boost=1`, `gpu_mem=256`)
- **Core stack:** Kalico (`KalicoCrew/kalico` at `~/klipper`), Moonraker, Fluidd, Crowsnest
- **Addons:** Beacon, TMC Autotune, Klippain Shake&Tune, LED Effect, Voron Klipper Extensions, Happy-Hare, Katapult + UKAM
- **UI & Sidecars:** HelixScreen, Spoolman (port `7912`), Krig user service (port `7135`)
