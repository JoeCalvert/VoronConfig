# Cutter-pin-safe XY movement (Kalico Python deep module).
# Avoids the rear-left Crossbow cutter pin zone (X < lane_x, Y > lane_y)
# whenever a move starts in, ends in, or would cut diagonally across it.

v = printer["gcode_macro _USER_VARIABLES"]
cut = printer["gcode_macro _MMU_CUT_TIP_VARS"]
pin_x, pin_y = [float(c) for c in cut["pin_loc_xy"]]

lane_x = pin_x + float(cut["pin_park_dist"]) + 10.0
lane_y = pin_y - 25.0

gm = printer["gcode_move"]
gp = gm["gcode_position"]
ox = gm["position"].x - gp.x
oy = gm["position"].y - gp.y
cx = float(gm["position"].x)
cy = float(gm["position"].y)

rx = float(params.get("X", gp.x))
ry = float(params.get("Y", gp.y))
tx = float(gp.x) if rx == -999.0 else rx
ty = float(gp.y) if ry == -999.0 else ry

if tx != float(gp.x) or ty != float(gp.y):
    tx_phys = tx + ox
    ty_phys = ty + oy
    f = float(params.get("F", float(v["travel_speed"]) * 60.0))

    in_zone = cx < lane_x and cy > lane_y
    to_zone = tx_phys < lane_x and ty_phys > lane_y
    safe_x = lane_x - ox

    emit("SAVE_GCODE_STATE NAME=_safe_move")
    emit("G90")
    if in_zone and not to_zone:
        emit(f"G1 X{safe_x:.3f} F{f:.1f}")
        if tx_phys < lane_x:
            emit(f"G1 Y{ty:.3f} F{f:.1f}")
            emit(f"G1 X{tx:.3f} F{f:.1f}")
        else:
            emit(f"G1 X{tx:.3f} Y{ty:.3f} F{f:.1f}")
    elif not in_zone and to_zone:
        if cx < lane_x:
            emit(f"G1 X{safe_x:.3f} F{f:.1f}")
        emit(f"G1 Y{ty:.3f} F{f:.1f}")
        emit(f"G1 X{tx:.3f} F{f:.1f}")
    elif in_zone and to_zone:
        if cy >= pin_y + 5.0 and ty_phys >= pin_y + 5.0:
            emit(f"G1 X{tx:.3f} Y{ty:.3f} F{f:.1f}")
        else:
            emit(f"G1 X{safe_x:.3f} F{f:.1f}")
            emit(f"G1 Y{ty:.3f} F{f:.1f}")
            emit(f"G1 X{tx:.3f} F{f:.1f}")
    elif cx < lane_x and ty_phys > lane_y:
        emit(f"G1 X{tx:.3f} F{f:.1f}")
        emit(f"G1 Y{ty:.3f} F{f:.1f}")
    elif cy > lane_y and tx_phys < lane_x:
        emit(f"G1 Y{ty:.3f} F{f:.1f}")
        emit(f"G1 X{tx:.3f} F{f:.1f}")
    else:
        emit(f"G1 X{tx:.3f} Y{ty:.3f} F{f:.1f}")
    emit("RESTORE_GCODE_STATE NAME=_safe_move")
