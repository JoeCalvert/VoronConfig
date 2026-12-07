# Mainline Klipper Compatibility Archive

This folder preserves macros and notes for reverting from **Kalico** back to upstream **Klipper** if ever needed.

## What uses Kalico-only features right now

1. **Native sensorless homing** (`config/hardware/axes_xy.cfg` + `config/hardware/probe.cfg`)
   - Kalico uses `homing_retract_dist: 15`, `homing_retract_speed: 20` (with implicit `use_sensorless_homing: True`), `home_current: 0.75`, and `current_change_dwell_time: 0.2`.
   - **To revert:** move `archive/klipper_compat/sensorless_homing.cfg` back into `macros/motion/`, remove `home_current` / `current_change_dwell_time` / `homing_retract_speed`, set `homing_retract_dist: 0`, and uncomment `home_gcode_pre_x/y` + `home_gcode_post_x/y` in `config/hardware/probe.cfg`.

2. **Adaptive QGL hop height** (`config/software/qgl.cfg`)
   - Kalico adds `adaptive_horizontal_move_z: True` and `min_horizontal_move_z: 2`.
   - **To revert:** remove those two lines from `[quad_gantry_level]` and restore the two-pass `FAST_QGL` macro.

3. **Live nozzle diameter** (`macros/print/start_print.cfg` → `NOZZLE_SET`)
   - Calls Kalico's `SET_NOZZLE_DIAMETER DIAMETER={d}`.
   - **To revert:** remove the `SET_NOZZLE_DIAMETER` line from `NOZZLE_SET`.

4. **Non-saving adaptive bed mesh** (`macros/print/start_print.cfg` → `_START_PRINT_PROBE`)
   - Uses `BED_MESH_CALIBRATE ADAPTIVE=1 SAVE=0`.
   - **To revert:** remove `SAVE=0`.
