# Machine states and sequences

What the printer does in each state, in order, and where the toolhead ends up.
Happy Hare owns everything between unload and load. Our macros own job start and
end. They meet only through Happy Hare's `user_*` hooks
(`mmu/base/mmu_macro_vars.cfg`), whose handlers live in `macros/mmu_hooks/`.

Run `_JOB` in the console at any time to see both records:
- **`_SET_STATE STATE=…`** (`macros/state/machine_state.cfg`): sets toolhead LEDs, case light, and Nevermore filter.
- **`_JOB`**: tracks `phase` (`idle` → `preparing` → `prepared` → `printing` → `complete` | `cancelled` | `failed`), `start_stage`, and `chamber_temp`.

| State | Sequence | Ends at | Where |
|---|---|---|---|
| Startup | `CHECK_CONFIG` runs after 5 s; `START_PRINT` is blocked if it finds errors | | `macros/state/startup_check.cfg` |
| Homing (`G28`, `_CG28`) | X then Y, sensorless (X moves right, away from the pin, first). Z by Beacon proximity (safe at any nozzle temp). LEDs static | Z home point `(300, 300)` | `macros/motion/` |
| `PREFLIGHT_CHECK` | Updates endless-spool groups, checks each referenced tool's gate is non-empty and matches material/name. Pauses with a dialog if not (resuming skips `BLOBIFIER_CLEAN`) | | `macros/print/preflight.cfg` |
| `START_PRINT` | Home if needed. Heat bed (`M190`) and nozzle to 150 °C. If `CHAMBER > 0`: move to `(175, 175, 80)`, filter on, non-blocking warm-up + soak (target, plateau, or timeout — cancellable at any time). If `CHAMBER == 0` and bed started cold: non-blocking timed bed soak in place. Single `QUAD_GANTRY_LEVEL` (skipped if already applied), `BLOBIFIER_CLEAN` (150 °C), single `BEACON_HOME_Z_CONTACT CALIBRATE=1`, `BED_MESH_CALIBRATE ADAPTIVE=1` (anchored to `zero_reference_position: 300, 300`). Move to rear-center park `(175, 300)`, heat to print temp, apply `hot_nozzle_offset` + `Z_ADJUST` | Rear-center park `(175, 300)` | `macros/print/start_print.cfg`, `macros/accessories/heatsoak.cfg` |
| First tool load | `MMU_START_LOAD_INITIAL_TOOL`: load (or cut & unload old tool first), Blobifier purge, brush wipe | Brush exit, then first print move | Happy Hare |
| Printing | `POST_START_PRINT`: filter to working speed, lights, LEDs follow active filament colour | | `macros/print/post_start_print.cfg` |
| Toolchange / runout | Z-hop 1 mm, retract 2 mm. Servo-actuated Crossbow gantry cut (`mmu_gantry_servo`), unload and load, Blobifier purge, brush wipe, straight to next print position | Next print position | Happy Hare |
| Pause / MMU error | Happy Hare pauses and parks at `(175, 50)`. On `RESUME`, `_ON_RESUME` runs `BLOBIFIER_CLEAN` (only when `phase == 'printing'` and nozzle is hot), then returns | Front-center park `(175, 50)` | Happy Hare, `macros/mmu_hooks/hooks.cfg` |
| Cancel | Happy Hare lifts Z, retracts, turns heaters off (filament stays loaded). `_CANCEL_PRINT_EXTENSION` → `_END_JOB REASON=cancel` cancels chamber callbacks, turns heaters/mesh/lights/filter off, then `PARK` | End-of-job park `(175, 300)`, high Z | `macros/mmu_hooks/hooks.cfg`, `macros/print/end_print.cfg` |
| Print error | `[virtual_sdcard] on_error_gcode` turns heaters off and schedules `_JOB_FAILED` after 1 s (once Klipper records the error message): state `failed`, dialog with Reprint / Heaters off / Unload. No motion | Where it stopped | `config/machine.cfg`, `macros/print/job_recovery.cfg` |
| Complete | Slicer end G-code: `MMU_END` (bed off immediately, ramped Z-hop + move off part to `(175, 300)`, then cut and unload), then `END_PRINT` → `_END_JOB REASON=complete`: heaters off, mesh cleared, `PARK`, motors off, filter run-on 10 min after a chamber print, part-ready notification once bed < 40 °C | End-of-job park `(175, 300)` | `macros/print/end_print.cfg`, `macros/print/part_ready.cfg` |

## Fixed positions

| Position | Value | Owner |
|---|---|---|
| Cutter pin (servo-actuated) | `pin_loc_xy` / `mmu_gantry_servo` (`PG14`) | `_MMU_CUT_TIP_VARS`, `mmu/base/mmu.cfg` |
| Blobifier tray | `X = 4` (`purge_x`), back row | `_BLOBIFIER_VARS` |
| Brush | `X = 93.9–128.9` (`brush_start`, `brush_width`), back row | `_BLOBIFIER_VARS` |
| Pause park | `175, 50` | `_MMU_SEQUENCE_VARS.park_pause` |
| End-of-job park | `175, 300` | `_USER_VARIABLES.park_position_xy` |
| Z home / mesh zero | `300, 300` | Beacon `home_xy_position` = `bed_mesh` `zero_reference_position` |
