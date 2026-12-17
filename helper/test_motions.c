// Checks MotionScript.h against WotLK's scripts (helper/MissileMotions.h), on the PC:
//   gcc -O2 -o test_motions.exe helper/test_motions.c && test_motions.exe
// Every script must compile; a handful are run against values worked out by hand.
#include <stdio.h>
#include "MotionScript.h"
#include "MissileMotions.h"
#include "DmorphMotions.h"

static int failures;
static void Check(int ok, const char *what) {
    if (!ok) {
        failures++;
        printf("FAIL: %s\n", what);
    }
}
static int Near(double a, double b) {
    return fabs(a - b) < 1e-6;
}

static const MotionRow *Find(uint32_t id) {
    for (size_t i = 0; i < sizeof WOTLK_MOTIONS / sizeof WOTLK_MOTIONS[0]; i++) {
        if (WOTLK_MOTIONS[i].id == id) {
            return &WOTLK_MOTIONS[i];
        }
    }
    for (size_t i = 0; i < sizeof DMORPH_MOTIONS / sizeof DMORPH_MOTIONS[0]; i++) {
        if (DMORPH_MOTIONS[i].id == id) {
            return &DMORPH_MOTIONS[i];
        }
    }
    return NULL;
}

static MotionProgram prog;
static double vars[MV_MAX_VARS];

static void Inputs(double progress, double time, double startDist) {
    memset(vars, 0, sizeof vars);
    vars[MV_PROGRESS] = progress;
    vars[MV_TIME] = time;
    vars[MV_COUNT] = 1;
    vars[MV_STARTDIST] = startDist;
    vars[MV_TOTALDIST] = startDist;
    vars[MV_TOFIRE] = progress * startDist;
    vars[MV_TOIMPACT] = (1 - progress) * startDist;
    vars[MV_RAND1] = 0.25;
    vars[MV_RAND2] = 0.5;
    vars[MV_RAND3] = 0.75;
    vars[MV_FLIGHTTIME] = 1.5;
    vars[MV_SPEEDSCALAR] = 1;
    vars[MV_SPEEDABS] = 20;
    vars[MV_SCALE] = 1;
}

static void Run(uint32_t id, double progress, double time, double startDist) {
    const MotionRow *row = Find(id);
    Check(row && MotionCompile(&prog, row->script), "compile");
    Inputs(progress, time, startDist);
    Check(MotionRun(&prog, vars), "run");
}

int main(void) {
    int total = 0, ok = 0;
    size_t n = sizeof WOTLK_MOTIONS / sizeof WOTLK_MOTIONS[0];
    for (size_t i = 0; i < n + sizeof DMORPH_MOTIONS / sizeof DMORPH_MOTIONS[0]; i++) {
        const MotionRow *row = i < n ? &WOTLK_MOTIONS[i] : &DMORPH_MOTIONS[i - n];
        total++;
        if (MotionCompile(&prog, row->script)) {
            ok++;
            // and every one runs to the end with finite numbers over a whole flight
            for (int step = 0; step <= 20; step++) {
                Inputs(step / 20.0, step * 0.1, 25);
                if (!MotionRun(&prog, vars)) {
                    printf("FAIL: %u %s stops at step %d\n", row->id, row->name, step);
                    failures++;
                    break;
                }
                for (int v = 0; v < prog.varCount; v++) {
                    if (!isfinite(vars[v])) {
                        printf("FAIL: %u %s: %s not finite\n", row->id, row->name, prog.names[v]);
                        failures++;
                    }
                }
            }
        } else if (row->id == 2918 || row->id == 2950 || row->id == 3153 || row->id == 3234) {
            // broken in Blizzard's own MoP data (a stray "end", unbalanced brackets, ".0.5", "1(1-progress)"):
            // MoP's Lua can't load them either
            printf("left out (broken in MoP too): %u %s\n", row->id, row->name);
            total--;
        } else {
            printf("left out: %u %s\n", row->id, row->name);
        }
    }
    printf("%d of %d scripts compile\n", ok, total);
    Check(ok == total, "every script compiles");

    // Parabola: half way, 20 yd -> 0.15 * 20 = 3 yd up (angle 0)
    Run(13, 0.5, 0.4, 20);
    Check(Near(vars[MV_MAG], 3) && Near(vars[MV_ANGLE], 0), "Parabola peak 3 yd at angle 0");
    Run(13, 0, 0, 20);
    Check(Near(vars[MV_MAG], 0), "Parabola starts on the line");
    Run(13, 1, 1, 20);
    Check(Near(vars[MV_MAG], 0), "Parabola lands on the line");
    // Boomerang: sideways (90), 0.2 * startDistance, yaw spin 720/s
    Run(24, 0.5, 0.5, 30);
    Check(Near(vars[MV_ANGLE], 90) && Near(vars[MV_MAG], 6) && Near(vars[MV_YAW], 360), "Boomerang");
    // Boomerang (Return): progress = 1 - progress, angle -90, front = toImpact - toFire
    Run(2104, 0.25, 0.25, 20);
    Check(Near(vars[MV_ANGLE], -90) && Near(vars[MV_MAG], (1 - 0.25) * 4) && Near(vars[MV_FRONT], 15 - 5),
          "Boomerang (Return)");
    // Glaive: yaw 90, pitch 90, roll 360/s, arc 0.1 * startDistance at 90
    Run(35, 0.5, 2, 40);
    Check(Near(vars[MV_YAW], 90) && Near(vars[MV_PITCH], 90) && Near(vars[MV_ROLL], 720) && Near(vars[MV_MAG], 4),
          "Glaive");
    // Illidan's throw and return: roll 90 deg/s
    Run(221, 0.3, 3, 30);
    Check(Near(vars[MV_ROLL], 270), "Black Temple - Glaive Throw (Illidan)");
    Run(222, 0.3, 3, 30);
    Check(Near(vars[MV_ROLL], 270), "Black Temple - Glaives Return (Illidan)");
    // Spiral Vortex, missile 0 of 7 at t = 0.5: angle 90, progress 0.5 -> mag (1 - (2*.25-1)^2)*3 = 0.75*3
    Run(19, 0.5, 0.5, 30);
    vars[MV_COUNT] = 7;
    MotionRun(&prog, vars);
    Check(Near(vars[MV_ANGLE], 90) && Near(vars[MV_MAG], 2.25) && Near(vars[MV_FRONT], -7.5), "Spiral Vortex");
    // Drunken Missiles: sin/cos in degrees; speedScalar 0.7 + 0.8 * rand3
    Run(20, 0.5, 0.1, 30);
    {
        double m = 0.5 * 1.9 - 1;
        m = 1 - m * m * m * m;
        double right = (sin((0.25 * 1000 + 0.1 * 1000) * MV_RAD) + cos((0.5 * 1000 + 0.1 * 200) * MV_RAD)) * m;
        Check(Near(vars[MV_RIGHT], right) && Near(vars[MV_SPEEDSCALAR], 0.7 + 0.8 * 0.75), "Drunken Missiles");
    }
    // Forward Spin + Parabola: pitch 360/s
    Run(38, 0.5, 0.5, 20);
    Check(Near(vars[MV_PITCH], 180) && Near(vars[MV_MAG], 3), "Forward Spin + Parabola");
    // Triple Parabola: math.fmod(progress * 3, 1)
    Run(721, 0.5, 0, 30);
    Check(Near(vars[MV_MAG], 3), "Triple Parabola (math.fmod)");
    // Arcane Swarm: ^ operator, if/else
    Run(1744, 0.15, 0, 30);
    Check(Near(vars[MV_MAG], (1 - pow(0.15 * 3.33 - 1, 2)) * 15) && Near(vars[MV_SPEEDSCALAR], 0.5),
          "Arcane Swarm (^, if)");
    // Split Four Ways: and in a condition, missileIndex 0 between 5 and 7 yd
    Run(385, 0.2, 0, 30);
    vars[MV_TOFIRE] = 6;
    MotionRun(&prog, vars);
    Check(Near(vars[MV_SPEEDSCALAR], 0.1) && Near(vars[MV_UP], 0.6), "Split Four Ways (and)");
    // Big to Small to Big: elseif chain, `local slope` without a value
    Run(661, 0.5, 0, 30);
    Check(Near(vars[MV_SCALE], 0.4), "Big to Small to Big Scale (elseif)");
    // Flip Coin: --[[ ]]-- block comment, semicolons
    Run(1804, 0.5, 0.1, 9.8);
    Check(Near(vars[MV_UP], 9.8 * 0.5 - 9.8 * 0.25), "Flip Coin (block comment, ;)");
    // DMorph's thrown arc: g = 19.29, 1.5 s flight, half way -> 0.5 * g * 0.75 * 0.75
    Run(90001, 0.5, 0.75, 30);
    Check(Near(vars[MV_UP], 0.5 * 19.29 * 0.75 * 0.75) && Near(vars[MV_PITCH], 0.75 * 720), "Thrown (gravity)");
    Run(90001, 1, 1.5, 30);
    Check(Near(vars[MV_UP], 0), "Thrown (gravity) lands on the line");
    // nose first: level at the top of the arc, 45 deg up at the start when g/2 * T * T / d = 1
    Run(90002, 0.5, 0.75, 30);
    Check(Near(vars[MV_PITCH], 0), "Thrown (nose first) level at the top");
    Inputs(0, 0, 0.5 * 19.29 * 1.5 * 1.5);
    MotionRun(&prog, vars);
    Check(Near(vars[MV_PITCH], 45), "Thrown (nose first) 45 deg up at the start");
    // something this runner must refuse rather than guess
    Check(!MotionCompile(&prog, "while true do end"), "while true is left out (no booleans)");
    Check(!MotionCompile(&prog, "x = foo(1)"), "unknown functions are left out");
    Check(!MotionCompile(&prog, "return 1"), "return outside a function is left out");
    // v46: what MoP's scripts added
    Check(MotionCompile(&prog, "local i = 1 while i > 0 do i = i + 1 end") && !MotionRun(&prog, vars),
          "an endless while stops at the step budget");
    Check(MotionCompile(&prog, "local i = 0 while i < 5 do i = i + 1 end transUp = i") && MotionRun(&prog, vars) &&
          Near(vars[MV_UP], 5), "while");
    Check(MotionCompile(&prog, "local function f(a, b) local t = a * b return t + progress end transUp = f(2, f(1, 3))") &&
          (Inputs(0.5, 0, 10), MotionRun(&prog, vars)) && Near(vars[MV_UP], 2 * 3.5 + 0.5), "local function, nested call");
    Check(MotionCompile(&prog, "local function t() return 7 end local t2 = 1 transUp = t() + t2") &&
          MotionRun(&prog, vars) && Near(vars[MV_UP], 8), "function locals are its own");
    Check(MotionCompile(&prog, "transUp = math.sin(math.pi / 2) + sin(90) + math.pow(2, 3) + math.deg(math.rad(30))") &&
          MotionRun(&prog, vars) && Near(vars[MV_UP], 1 + 1 + 8 + 30), "math.sin radians, sin degrees, pow/rad/deg");
    Check(MotionCompile(&prog, "local a, b = 1, 2 transUp = a + b local c, d = 5 transRight = d") &&
          MotionRun(&prog, vars) && Near(vars[MV_UP], 3) && Near(vars[MV_RIGHT], 0), "a, b = x, y");
    Check(MotionCompile(&prog, "transUp = math.random(8, 27)") && MotionRun(&prog, vars) && vars[MV_UP] >= 8 &&
          vars[MV_UP] <= 27 && vars[MV_UP] == floor(vars[MV_UP]), "math.random(a, b)");
#ifdef MOP_MOTIONS
    Run(3130, 0.5, 0.5, 20); // High Seas Shotgun: missile 0 goes through its while
    Check(Near(vars[MV_MAG], 0.25 * 1 / 3 + 0.05), "High Seas Shotgun (while)");
    Run(3058, 0.5, 0.5, 20);
    Check(Near(vars[MV_YAW], 17.5), "Murder of Crows Fly In (math.pow)");
#endif

    printf(failures ? "%d FAILED\n" : "all checks ok\n", failures);
    return failures ? 1 : 0;
}
