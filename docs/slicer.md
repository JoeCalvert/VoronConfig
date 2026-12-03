# Slicer setup (PrusaSlicer 2.x / 3.0 & OrcaSlicer)

This printer uses a **slicer-agnostic** G-code interface. The slicer owns
geometry, speeds, and filament tuning (temperatures, PA, EM, max flow); the
printer + Happy Hare + Spoolman own hardware prep, NFC/gate mapping, and spool
tracking.

## Custom G-code

### Start G-code

**PrusaSlicer (2.x / 3.0):**
```gcode
M140 S{first_layer_bed_temperature[initial_tool]}
MMU_START_SETUP INITIAL_TOOL={initial_tool} TOTAL_TOOLCHANGES=!total_toolchanges! REFERENCED_TOOLS=!referenced_tools! TOOL_COLORS=!colors! TOOL_TEMPS=!temperatures! TOOL_MATERIALS=!materials! FILAMENT_NAMES=!filament_names! PURGE_VOLUMES=!purge_volumes!
MMU_START_CHECK
PREFLIGHT_CHECK
START_PRINT BED={first_layer_bed_temperature[initial_tool]} EXTRUDER={first_layer_temperature[initial_tool]} CHAMBER={chamber_temperature[initial_tool]} NOZZLE={nozzle_diameter[0]} NOZZLE_TYPE=hf
MMU_START_LOAD_INITIAL_TOOL
POST_START_PRINT
SET_PRINT_STATS_INFO TOTAL_LAYER=[total_layer_count]
```

**OrcaSlicer:**
```gcode
M140 S[bed_temperature_initial_layer_single]
MMU_START_SETUP INITIAL_TOOL=[initial_tool] TOTAL_TOOLCHANGES=!total_toolchanges! REFERENCED_TOOLS=!referenced_tools! TOOL_COLORS=!colors! TOOL_TEMPS=!temperatures! TOOL_MATERIALS=!materials! FILAMENT_NAMES=!filament_names! PURGE_VOLUMES=!purge_volumes!
MMU_START_CHECK
PREFLIGHT_CHECK
START_PRINT BED=[bed_temperature_initial_layer_single] EXTRUDER=[nozzle_temperature_initial_layer] CHAMBER=[chamber_temperature] NOZZLE=[nozzle_diameter] NOZZLE_TYPE=hf
MMU_START_LOAD_INITIAL_TOOL
POST_START_PRINT
SET_PRINT_STATS_INFO TOTAL_LAYER=[total_layer_count]
```

- Set `NOZZLE_TYPE=` to match the printer preset (`brass`, `hf`, or `obxidian`).
  `START_PRINT` checks `NOZZLE` and `NOZZLE_TYPE` against `NOZZLE_SET`.
- `M140` runs first so the bed starts warming while Happy Hare checks the gates.
- The `!…!` placeholders are filled in automatically by Happy Hare's Moonraker
  preprocessor (`[mmu_server] enable_file_preprocessor: True` in `moonraker.conf`).
- Turn off automatic temperature commands in the slicer (`START_PRINT` handles heating).

### End G-code
```gcode
MMU_END
END_PRINT
```

### Tool change G-code
```gcode
T[next_extruder]
```

### After layer change G-code
- PrusaSlicer:
  ```gcode
  SET_PRINT_STATS_INFO CURRENT_LAYER={layer_num + 1}
  MMU_UPDATE_HEIGHT
  ```
- OrcaSlicer:
  ```gcode
  SET_PRINT_STATS_INFO CURRENT_LAYER={layer_num + 1}
  MMU_UPDATE_HEIGHT
  ```

### Pause / Colour change G-code
```gcode
PAUSE_FOR_USER
```

## Required Slicer Settings

- **G-code flavor:** Klipper.
- **Label objects:** Firmware (`EXCLUDE_OBJECT` — required for adaptive bed mesh and Blobifier safe descend).
- **Wipe tower:** Off (Blobifier purges and wipes on every toolchange).
- **Slicer tip forming / ramming:** Off / 0 (Happy Hare's Filametrix cutter handles tip cutting).
- **Filament names:** Happy Hare's `automap_strategy` is set to `'filament_name'` (`mmu/base/mmu_macro_vars.cfg`). Matching your slicer filament preset name to the Spoolman filament name lets Happy Hare auto-map tools to gates and lets `PREFLIGHT_CHECK` verify you have the right spools loaded.
- **Pressure advance:** Put `SET_PRESSURE_ADVANCE ADVANCE=<value>` in each filament's Start G-code (or use OrcaSlicer's built-in PA setting).

## On-Printer Filament Tuning (`CAL_FILAMENT`)

From **MENU → Calibrate** (or `CAL_FILAMENT TEST=pa|em|flow`), you can generate
and print PA, EM, and max-flow tests directly on the printer using your normal
`START_PRINT` (Beacon contact Z, QGL, adaptive mesh, Happy Hare tool load).
When the test finishes, pick the best pattern in the dialog — the printer
applies/stores the value locally and displays the number to enter in your slicer.
