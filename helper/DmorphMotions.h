// DMorph's own missile motions (v43), in the same script language as WotLK's (MotionScript.h).
// IDs from 90001 so they never meet a WotLK SpellMissileMotion ID.
static const MotionRow DMORPH_MOTIONS[] = {
    // A real throw: WotLK's gravity (SpellMissile.dbc 19.29 yd/s^2, the same as both Wow.exe files). The game
    // moves the missile at a steady speed, so its flight time is fixed: the height that gravity gives that time is
    // g/2 * t * (T - t), back on the line exactly at the target. Tumbles end over end (2 turns a second).
    { 90001, "Thrown (gravity, tumbling)", 1, 0,
        "local gravity = 19.29\n"
        "local t = progress * flightTime\n"
        "transUp = 0.5 * gravity * t * (flightTime - t)\n"
        "modelPitch = time * 720\n" },
    // The same arc nose first (spears, javelins): pitched along the arc, up on the way up, down at the end.
    // Slope = d(height)/d(distance) = g/2 * (T - 2t) / (startDistance / T).
    { 90002, "Thrown (gravity, nose first)", 1, 0,
        "local gravity = 19.29\n"
        "local t = progress * flightTime\n"
        "transUp = 0.5 * gravity * t * (flightTime - t)\n"
        "if startDistance > 0 then\n"
        "  modelPitch = atan(0.5 * gravity * (flightTime - 2 * t) * flightTime / startDistance)\n"
        "end\n" },
};
