# Non-blocking, cleanly cancellable chamber/bed heatsoak (Kalico Python module).
# Uses Kalico's wait_until / sleep helpers, which are immediately interrupted
# by HEATER_INTERRUPT (called on CANCEL_PRINT) — zero M25/M24 SD hacks!

import time

v = printer["gcode_macro _USER_VARIABLES"]
target = float(params.get("TEMP", 0))
soak_min = float(params.get("SOAKTIME", 0))
max_min = float(params.get("MAXTIME", v["print_default_chamber_max_heating_time"]))

if target > 0 or soak_min > 0:
    sx, sy, sz = [float(c) for c in v["chamber_soak_position_xyz"]]
    z_speed = float(v["z_drop_speed"]) * 60.0
    travel_speed = float(v["travel_speed"]) * 60.0

    emit("_SET_STATE STATE=soaking")
    emit("G90")
    emit(f"G1 Z{sz:.1f} F{z_speed:.1f}")
    emit(f"_SAFE_MOVE X={sx:.1f} Y={sy:.1f} F={travel_speed:.1f}")

    if target > 0:
        cur = float(printer["temperature_sensor Chamber"]["temperature"])
        if cur < target:
            emit(f'RESPOND MSG="Heatsoak: waiting for chamber {target:.0f} C (now {cur:.1f} C, max {max_min:.0f} min)..."')
            deadline = time.monotonic() + max_min * 60.0
            wait_until(
                lambda _t=target, _d=deadline, _p=printer, _tm=time: (
                    float(_p["temperature_sensor Chamber"]["temperature"]) >= _t
                    or _tm.monotonic() >= _d
                )
            )

    if soak_min > 0:
        emit(f'RESPOND MSG="Heatsoak: soaking for {soak_min:.0f} min..."')
        sleep(soak_min * 60.0)
