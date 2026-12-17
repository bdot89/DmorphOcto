// v43 missile motions: a small, safe runner for WotLK 3.3.5a's SpellMissileMotion scripts.
// Pure C (no game addresses), so helper/test_motions.c can check it on the PC.
//
// The scripts are a tiny piece of Lua: `local x = e`, `local x`, `x = e`,
// `if e then ... elseif e then ... else ... end`, comments (-- and --[[ ]]),
// numbers, + - * / ^ and unary -, comparisons, and/or/not, and the calls
// sin(deg), cos(deg), math.fmod(a, b) (also abs, sqrt, min, max, floor, tan, atan -> deg).
// Each script is compiled once to a little stack program. Jumps only go
// forward, so every run ends; a script this runner can't read is left out
// (MotionCompile returns 0) rather than guessed at.
//
// Inputs (set before each run): progress 0-1, time (s since launch),
// missileIndex, missileCount, startDistance, totalDistance,
// distanceToFirePos, distanceToImpactPos, rand1-3 (0-1, fixed per missile),
// flightTime (DMorph's own: startDistance / speed at launch).
// Outputs (read after): transAngle, transMag (an offset of that size at that
// angle round the path, 0 = up, 90 = right), transRight, transUp, transFront,
// speedScalar, speedAbs, modelPitch, modelYaw, modelRoll (degrees), scale.
#ifndef DMORPH_MOTION_SCRIPT_H
#define DMORPH_MOTION_SCRIPT_H

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef struct {
    uint32_t id;
    const char *name;
    uint32_t count;  // missiles the WotLK spell fired (1.12 flies one: index 0)
    uint32_t flags;
    const char *script;
} MotionRow;

enum {
    MV_PROGRESS, MV_TIME, MV_INDEX, MV_COUNT, MV_STARTDIST, MV_TOTALDIST, MV_TOFIRE, MV_TOIMPACT,
    MV_RAND1, MV_RAND2, MV_RAND3, MV_FLIGHTTIME,
    MV_ANGLE, MV_MAG, MV_RIGHT, MV_UP, MV_FRONT, MV_SPEEDSCALAR, MV_SPEEDABS, MV_PITCH, MV_YAW, MV_ROLL, MV_SCALE,
    MV_FIXED
};
static const char *const MV_NAMES[MV_FIXED] = {
    "progress", "time", "missileIndex", "missileCount", "startDistance", "totalDistance", "distanceToFirePos",
    "distanceToImpactPos", "rand1", "rand2", "rand3", "flightTime",
    "transAngle", "transMag", "transRight", "transUp", "transFront", "speedScalar", "speedAbs", "modelPitch",
    "modelYaw", "modelRoll", "scale",
};

#define MV_MAX_VARS 96
#define MV_MAX_CODE 2048
#define MV_MAX_CONST 192
#define MV_STACK 64
#define MV_MAX_FUNCS 8
#define MV_MAX_PARAMS 4
#define MV_CALL_DEPTH 16
#define MV_STEP_BUDGET 50000 // ops per run: loops and calls (MoP scripts) can't run away

enum {
    OP_END, OP_CONST, OP_LOAD, OP_STORE, OP_ADD, OP_SUB, OP_MUL, OP_DIV, OP_POW, OP_MOD, OP_NEG, OP_NOT,
    OP_LT, OP_LE, OP_GT, OP_GE, OP_EQ, OP_NE, OP_AND, OP_OR, OP_CALL, OP_JMP, OP_JZ, OP_CALLU, OP_RET,
};
// Global sin/cos/tan/asin/acos/atan work in degrees (WoW's Lua); math.sin & co. in radians (plain Lua).
enum {
    FN_SIN, FN_COS, FN_TAN, FN_ATAN, FN_FMOD, FN_ABS, FN_SQRT, FN_MIN, FN_MAX, FN_FLOOR,
    FN_POW, FN_EXP, FN_LOG, FN_CEIL, FN_ASIN, FN_ACOS, FN_RAD, FN_DEG, FN_RANDOM, FN_RANDOM1, FN_RANDOM2,
    FN_RSIN, FN_RCOS, FN_RTAN, FN_RATAN, FN_RASIN, FN_RACOS, FN_COUNT
};
static const struct { const char *name; int args; } MV_FUNCS[FN_COUNT] = {
    { "sin", 1 }, { "cos", 1 }, { "tan", 1 }, { "atan", 1 }, { "fmod", 2 }, { "abs", 1 }, { "sqrt", 1 }, { "min", 2 },
    { "max", 2 }, { "floor", 1 },
    { "pow", 2 }, { "exp", 1 }, { "log", 1 }, { "ceil", 1 }, { "asin", 1 }, { "acos", 1 }, { "rad", 1 }, { "deg", 1 },
    { "random", 0 }, { "random", 1 }, { "random", 2 },
    { "math.sin", 1 }, { "math.cos", 1 }, { "math.tan", 1 }, { "math.atan", 1 }, { "math.asin", 1 }, { "math.acos", 1 },
};

typedef struct {
    char name[48];
    int entry;                 // code index of the body
    int params;
    int paramVar[MV_MAX_PARAMS];
} MotionFunc;

typedef struct {
    int16_t code[MV_MAX_CODE];
    int codeLen;
    double konst[MV_MAX_CONST];
    int konstLen;
    char names[MV_MAX_VARS][40];
    int varCount;
    MotionFunc funcs[MV_MAX_FUNCS];
    int funcCount;
} MotionProgram;

// ---- reading -------------------------------------------------------------------------------------
enum { TK_EOF, TK_NUM, TK_NAME, TK_OP };
typedef struct {
    const char *p;
    int kind;
    double num;
    char text[32];
    int bad;
    MotionProgram *prog;
    int inFunc;                // compiling a function body: its params/locals get "<fn>." names
    char funcName[32];
    char funcLocals[24][32];
    int funcLocalCount;
} MotionParser;

static void MvSkip(MotionParser *ps) {
    for (;;) {
        while (*ps->p == ' ' || *ps->p == '\t' || *ps->p == '\r' || *ps->p == '\n') {
            ps->p++;
        }
        if (ps->p[0] == '-' && ps->p[1] == '-') {
            ps->p += 2;
            if (ps->p[0] == '[' && ps->p[1] == '[') {
                const char *e = strstr(ps->p + 2, "]]");
                ps->p = e ? e + 2 : ps->p + strlen(ps->p);
            } else {
                while (*ps->p && *ps->p != '\n') {
                    ps->p++;
                }
            }
            continue;
        }
        return;
    }
}

static void MvNext(MotionParser *ps) {
    MvSkip(ps);
    const char *p = ps->p;
    ps->text[0] = 0;
    if (!*p) {
        ps->kind = TK_EOF;
        return;
    }
    if ((*p >= '0' && *p <= '9') || (*p == '.' && p[1] >= '0' && p[1] <= '9')) {
        char *end;
        ps->num = strtod(p, &end);
        ps->kind = TK_NUM;
        ps->p = end;
        return;
    }
    if ((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || *p == '_') {
        int n = 0;
        while ((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9') || *p == '_') {
            if (n < 31) {
                ps->text[n++] = *p;
            } else {
                ps->bad = 1;
            }
            p++;
        }
        ps->text[n] = 0;
        ps->kind = TK_NAME;
        ps->p = p;
        return;
    }
    static const char *const two[] = { "==", "~=", "<=", ">=" };
    for (int i = 0; i < 4; i++) {
        if (p[0] == two[i][0] && p[1] == two[i][1]) {
            ps->text[0] = p[0];
            ps->text[1] = p[1];
            ps->text[2] = 0;
            ps->kind = TK_OP;
            ps->p = p + 2;
            return;
        }
    }
    if (strchr("+-*/^%()=<>,;.", *p)) {
        ps->text[0] = *p;
        ps->text[1] = 0;
        ps->kind = TK_OP;
        ps->p = p + 1;
        return;
    }
    ps->bad = 1;
    ps->kind = TK_EOF;
}

static int MvIs(MotionParser *ps, int kind, const char *text) {
    return ps->kind == kind && strcmp(ps->text, text) == 0;
}
static int MvOp(MotionParser *ps, const char *op) {
    return MvIs(ps, TK_OP, op);
}
static int MvWord(MotionParser *ps, const char *w) {
    return MvIs(ps, TK_NAME, w);
}
static void MvExpect(MotionParser *ps, int isWord, const char *t) {
    if (isWord ? MvWord(ps, t) : MvOp(ps, t)) {
        MvNext(ps);
    } else {
        ps->bad = 1;
    }
}

static void MvEmit(MotionParser *ps, int v) {
    if (ps->prog->codeLen >= MV_MAX_CODE) {
        ps->bad = 1;
        return;
    }
    ps->prog->code[ps->prog->codeLen++] = (int16_t)v;
}

static int MvVarRaw(MotionParser *ps, const char *name) {
    MotionProgram *pr = ps->prog;
    for (int i = 0; i < pr->varCount; i++) {
        if (strcmp(pr->names[i], name) == 0) {
            return i;
        }
    }
    if (pr->varCount >= MV_MAX_VARS || strlen(name) >= sizeof pr->names[0]) {
        ps->bad = 1;
        return 0;
    }
    strcpy(pr->names[pr->varCount], name);
    return pr->varCount++;
}
// Inside a function body its params and locals are its own ("fn.x"); everything else is the script's.
static int MvVar(MotionParser *ps, const char *name) {
    if (ps->inFunc) {
        for (int i = 0; i < ps->funcLocalCount; i++) {
            if (strcmp(ps->funcLocals[i], name) == 0) {
                char full[72];
                snprintf(full, sizeof full, "%s.%s", ps->funcName, name);
                return MvVarRaw(ps, full);
            }
        }
    }
    return MvVarRaw(ps, name);
}
static int MvVarLocal(MotionParser *ps, const char *name) {
    if (ps->inFunc) {
        int known = 0;
        for (int i = 0; i < ps->funcLocalCount; i++) {
            known |= strcmp(ps->funcLocals[i], name) == 0;
        }
        if (!known) {
            if (ps->funcLocalCount >= 24) {
                ps->bad = 1;
                return 0;
            }
            strcpy(ps->funcLocals[ps->funcLocalCount++], name);
        }
    }
    return MvVar(ps, name);
}
static void MvConst(MotionParser *ps, double v) {
    MotionProgram *pr = ps->prog;
    if (pr->konstLen >= MV_MAX_CONST) {
        ps->bad = 1;
        return;
    }
    pr->konst[pr->konstLen] = v;
    MvEmit(ps, OP_CONST);
    MvEmit(ps, pr->konstLen++);
}

static int MvKeyword(const char *w) {
    static const char *const words[] = { "local", "if", "then", "elseif", "else", "end", "and", "or", "not",
                                         "while", "for", "do", "function", "return", "repeat", "until", "nil",
                                         "true", "false", "break", "in" };
    for (size_t i = 0; i < sizeof words / sizeof words[0]; i++) {
        if (strcmp(w, words[i]) == 0) {
            return 1;
        }
    }
    return 0;
}

static void MvExpr(MotionParser *ps);

static void MvPrimary(MotionParser *ps) {
    if (ps->bad) {
        return;
    }
    if (ps->kind == TK_NUM) {
        MotionProgram *pr = ps->prog;
        if (pr->konstLen >= MV_MAX_CONST) {
            ps->bad = 1;
            return;
        }
        pr->konst[pr->konstLen] = ps->num;
        MvEmit(ps, OP_CONST);
        MvEmit(ps, pr->konstLen++);
        MvNext(ps);
        return;
    }
    if (MvOp(ps, "(")) {
        MvNext(ps);
        MvExpr(ps);
        MvExpect(ps, 0, ")");
        return;
    }
    if (ps->kind != TK_NAME || MvKeyword(ps->text)) {
        ps->bad = 1;
        return;
    }
    char name[48];
    strcpy(name, ps->text);
    MvNext(ps);
    if (strcmp(name, "math") == 0 && MvOp(ps, ".")) {
        MvNext(ps);
        if (ps->kind != TK_NAME) {
            ps->bad = 1;
            return;
        }
        char sub[32];
        strcpy(sub, ps->text);
        MvNext(ps);
        if (!MvOp(ps, "(")) {
            if (strcmp(sub, "pi") == 0) {
                MvConst(ps, 3.14159265358979323846);
            } else if (strcmp(sub, "huge") == 0) {
                MvConst(ps, 1e300);
            } else {
                ps->bad = 1;
            }
            return;
        }
        // plain Lua's trig is in radians; the rest are the same as WoW's globals
        if (!strcmp(sub, "sin") || !strcmp(sub, "cos") || !strcmp(sub, "tan") || !strcmp(sub, "atan") ||
            !strcmp(sub, "asin") || !strcmp(sub, "acos")) {
            snprintf(name, sizeof name, "math.%s", sub);
        } else {
            strcpy(name, sub);
        }
    }
    if (MvOp(ps, "(")) {
        MotionProgram *pr = ps->prog;
        int user = -1;
        for (int i = 0; i < pr->funcCount; i++) {
            if (strcmp(pr->funcs[i].name, name) == 0) {
                user = i;
            }
        }
        MvNext(ps);
        int args = 0;
        if (!MvOp(ps, ")")) {
            for (;;) {
                MvExpr(ps);
                args++;
                if (!MvOp(ps, ",") || ps->bad) {
                    break;
                }
                MvNext(ps);
            }
        }
        MvExpect(ps, 0, ")");
        if (ps->bad) {
            return;
        }
        if (user >= 0) {
            // missing args are nil (0 here), extra ones are dropped
            for (; args < pr->funcs[user].params; args++) {
                MvConst(ps, 0);
            }
            MvEmit(ps, OP_CALLU);
            MvEmit(ps, user);
            MvEmit(ps, args);
            return;
        }
        int fn = -1;
        for (int i = 0; i < FN_COUNT; i++) {
            if (strcmp(MV_FUNCS[i].name, name) == 0 && MV_FUNCS[i].args == args) {
                fn = i;
            }
        }
        if (fn < 0) {
            ps->bad = 1;
            return;
        }
        MvEmit(ps, OP_CALL);
        MvEmit(ps, fn);
        return;
    }
    MvEmit(ps, OP_LOAD);
    MvEmit(ps, MvVar(ps, name));
}

// Lua: ^ binds tighter than unary minus on its left and is right-associative.
static void MvUnary(MotionParser *ps);
static void MvPow(MotionParser *ps) {
    MvPrimary(ps);
    if (MvOp(ps, "^")) {
        MvNext(ps);
        MvUnary(ps);
        MvEmit(ps, OP_POW);
    }
}
static void MvUnary(MotionParser *ps) {
    if (MvOp(ps, "-")) {
        MvNext(ps);
        MvUnary(ps);
        MvEmit(ps, OP_NEG);
    } else if (MvWord(ps, "not")) {
        MvNext(ps);
        MvUnary(ps);
        MvEmit(ps, OP_NOT);
    } else {
        MvPow(ps);
    }
}
static void MvMul(MotionParser *ps) {
    MvUnary(ps);
    while (!ps->bad && (MvOp(ps, "*") || MvOp(ps, "/") || MvOp(ps, "%"))) {
        int op = MvOp(ps, "*") ? OP_MUL : MvOp(ps, "/") ? OP_DIV : OP_MOD;
        MvNext(ps);
        MvUnary(ps);
        MvEmit(ps, op);
    }
}
static void MvAdd(MotionParser *ps) {
    MvMul(ps);
    while (!ps->bad && (MvOp(ps, "+") || MvOp(ps, "-"))) {
        int op = MvOp(ps, "+") ? OP_ADD : OP_SUB;
        MvNext(ps);
        MvMul(ps);
        MvEmit(ps, op);
    }
}
static void MvCompare(MotionParser *ps) {
    MvAdd(ps);
    for (;;) {
        int op = MvOp(ps, "<") ? OP_LT : MvOp(ps, "<=") ? OP_LE : MvOp(ps, ">") ? OP_GT : MvOp(ps, ">=") ? OP_GE
               : MvOp(ps, "==") ? OP_EQ : MvOp(ps, "~=") ? OP_NE : -1;
        if (op < 0 || ps->bad) {
            return;
        }
        MvNext(ps);
        MvAdd(ps);
        MvEmit(ps, op);
    }
}
static void MvAnd(MotionParser *ps) {
    MvCompare(ps);
    while (!ps->bad && MvWord(ps, "and")) {
        MvNext(ps);
        MvCompare(ps);
        MvEmit(ps, OP_AND);
    }
}
static void MvExpr(MotionParser *ps) {
    MvAnd(ps);
    while (!ps->bad && MvWord(ps, "or")) {
        MvNext(ps);
        MvAnd(ps);
        MvEmit(ps, OP_OR);
    }
}

static void MvBlock(MotionParser *ps);

static void MvIf(MotionParser *ps) {
    int exits[64], exitCount = 0;
    for (;;) {
        MvExpr(ps);              // after "if" / "elseif"
        MvExpect(ps, 1, "then");
        MvEmit(ps, OP_JZ);
        int skip = ps->prog->codeLen;
        MvEmit(ps, 0);
        MvBlock(ps);
        if (ps->bad) {
            return;
        }
        int more = MvWord(ps, "elseif") || MvWord(ps, "else");
        if (more) {
            if (exitCount >= 64) {
                ps->bad = 1;
                return;
            }
            MvEmit(ps, OP_JMP);
            exits[exitCount++] = ps->prog->codeLen;
            MvEmit(ps, 0);
        }
        ps->prog->code[skip] = (int16_t)ps->prog->codeLen;
        if (MvWord(ps, "elseif")) {
            MvNext(ps);
            continue;
        }
        if (MvWord(ps, "else")) {
            MvNext(ps);
            MvBlock(ps);
        }
        MvExpect(ps, 1, "end");
        break;
    }
    for (int i = 0; i < exitCount; i++) {
        ps->prog->code[exits[i]] = (int16_t)ps->prog->codeLen;
    }
}

static void MvStatement(MotionParser *ps) {
    if (MvOp(ps, ";")) {
        MvNext(ps);
        return;
    }
    if (MvWord(ps, "if")) {
        MvNext(ps);
        MvIf(ps);
        return;
    }
    if (MvWord(ps, "while")) { // MoP: the only backward jump; MV_STEP_BUDGET ends a run that loops on
        MvNext(ps);
        int top = ps->prog->codeLen;
        MvExpr(ps);
        MvExpect(ps, 1, "do");
        MvEmit(ps, OP_JZ);
        int out = ps->prog->codeLen;
        MvEmit(ps, 0);
        MvBlock(ps);
        MvExpect(ps, 1, "end");
        MvEmit(ps, OP_JMP);
        MvEmit(ps, top);
        if (!ps->bad) {
            ps->prog->code[out] = (int16_t)ps->prog->codeLen;
        }
        return;
    }
    if (MvWord(ps, "return")) { // only inside a function (its value; none = 0)
        MvNext(ps);
        if (!ps->inFunc) {
            ps->bad = 1;
            return;
        }
        if (MvWord(ps, "end") || MvWord(ps, "else") || MvWord(ps, "elseif") || ps->kind == TK_EOF) {
            MvConst(ps, 0);
        } else {
            MvExpr(ps);
        }
        MvEmit(ps, OP_RET);
        return;
    }
    int isLocal = 0;
    if (MvWord(ps, "local")) {
        isLocal = 1;
        MvNext(ps);
    }
    if (MvWord(ps, "function")) { // `[local] function name(a, b) ... end` (MoP); no nesting, no recursion
        MotionProgram *pr = ps->prog;
        MvNext(ps);
        if (ps->inFunc || ps->kind != TK_NAME || MvKeyword(ps->text) || pr->funcCount >= MV_MAX_FUNCS) {
            ps->bad = 1;
            return;
        }
        MotionFunc *f = &pr->funcs[pr->funcCount];
        memset(f, 0, sizeof *f);
        strcpy(f->name, ps->text);
        MvNext(ps);
        MvExpect(ps, 0, "(");
        ps->inFunc = 1;
        strcpy(ps->funcName, f->name);
        ps->funcLocalCount = 0;
        while (!ps->bad && ps->kind == TK_NAME && !MvKeyword(ps->text)) {
            if (f->params >= MV_MAX_PARAMS) {
                ps->bad = 1;
                break;
            }
            f->paramVar[f->params++] = MvVarLocal(ps, ps->text);
            MvNext(ps);
            if (!MvOp(ps, ",")) {
                break;
            }
            MvNext(ps);
        }
        MvExpect(ps, 0, ")");
        MvEmit(ps, OP_JMP); // the definition itself runs nothing
        int over = pr->codeLen;
        MvEmit(ps, 0);
        f->entry = pr->codeLen;
        pr->funcCount++; // known from here on, so a later call finds it
        MvBlock(ps);
        MvExpect(ps, 1, "end");
        MvConst(ps, 0);
        MvEmit(ps, OP_RET);
        ps->inFunc = 0;
        ps->funcLocalCount = 0;
        if (!ps->bad) {
            pr->code[over] = (int16_t)pr->codeLen;
        }
        return;
    }
    if (ps->kind != TK_NAME || MvKeyword(ps->text)) {
        ps->bad = 1;
        return;
    }
    int var = isLocal ? MvVarLocal(ps, ps->text) : MvVar(ps, ps->text);
    MvNext(ps);
    if (MvOp(ps, ",")) { // `[local] a, b = x, y` (missing values are 0, extra ones dropped)
        int vs[4], n = 0, e = 0;
        vs[n++] = var;
        while (!ps->bad && MvOp(ps, ",")) {
            MvNext(ps);
            if (n >= 4 || ps->kind != TK_NAME || MvKeyword(ps->text)) {
                ps->bad = 1;
                return;
            }
            vs[n++] = isLocal ? MvVarLocal(ps, ps->text) : MvVar(ps, ps->text);
            MvNext(ps);
        }
        if (MvOp(ps, "=")) {
            MvNext(ps);
            for (;;) {
                MvExpr(ps);
                e++;
                if (!MvOp(ps, ",") || ps->bad) {
                    break;
                }
                MvNext(ps);
            }
        } else if (!isLocal) {
            ps->bad = 1;
            return;
        }
        for (; e > n; e--) { // drop extras: store them into the last one, then overwrite in order below
            MvEmit(ps, OP_STORE);
            MvEmit(ps, vs[n - 1]);
        }
        for (; e < n; e++) {
            MvConst(ps, 0);
        }
        for (int i = n - 1; i >= 0; i--) {
            MvEmit(ps, OP_STORE);
            MvEmit(ps, vs[i]);
        }
        return;
    }
    if (!MvOp(ps, "=")) {
        if (!isLocal) {
            ps->bad = 1; // a bare call or something else: none of the scripts do it
            return;
        }
        // `local x`: nil in Lua, 0 here
        MvConst(ps, 0);
        MvEmit(ps, OP_STORE);
        MvEmit(ps, var);
        return;
    }
    MvNext(ps);
    MvExpr(ps);
    MvEmit(ps, OP_STORE);
    MvEmit(ps, var);
}

static void MvBlock(MotionParser *ps) {
    while (!ps->bad && ps->kind != TK_EOF && !MvWord(ps, "end") && !MvWord(ps, "else") && !MvWord(ps, "elseif")) {
        MvStatement(ps);
    }
}

// 1 = ready to run; 0 = left out (the program then does nothing).
static int MotionCompile(MotionProgram *pr, const char *script) {
    memset(pr, 0, sizeof *pr);
    for (int i = 0; i < MV_FIXED; i++) {
        strcpy(pr->names[i], MV_NAMES[i]);
    }
    pr->varCount = MV_FIXED;
    MotionParser ps;
    memset(&ps, 0, sizeof ps);
    ps.prog = pr;
    ps.p = script ? script : "";
    MvNext(&ps);
    MvBlock(&ps);
    if (ps.kind != TK_EOF) {
        ps.bad = 1;
    }
    MvEmit(&ps, OP_END);
    if (ps.bad) {
        pr->codeLen = 1;
        pr->code[0] = OP_END;
        return 0;
    }
    return 1;
}

#define MV_RAD (3.14159265358979323846 / 180.0)

// Runs the program on vars (MV_MAX_VARS long; inputs filled in, the rest as the caller wants).
// 1 = ran to the end; 0 = stopped on something odd (outputs so far are kept).
static uint32_t g_mvRandState = 0x9E3779B9u;
static double MvRandom(void) { // math.random(): 0 <= r < 1 (xorshift; only drives looks)
    uint32_t x = g_mvRandState;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    g_mvRandState = x;
    return (x >> 8) / 16777216.0;
}

static int MotionRun(const MotionProgram *pr, double *vars) {
    double st[MV_STACK];
    int rstack[MV_CALL_DEPTH];
    int sp = 0, pc = 0, rp = 0, steps = 0;
    for (int i = MV_FIXED; i < pr->varCount; i++) {
        vars[i] = 0;
    }
    while (pc < pr->codeLen) {
        if (++steps > MV_STEP_BUDGET) {
            return 0;
        }
        int op = pr->code[pc++];
        double a, b;
        switch (op) {
        case OP_END:
            return 1;
        case OP_CONST:
        case OP_LOAD:
            if (sp >= MV_STACK || pc >= pr->codeLen) {
                return 0;
            }
            st[sp++] = op == OP_CONST ? pr->konst[pr->code[pc]] : vars[pr->code[pc]];
            pc++;
            break;
        case OP_STORE:
            if (sp < 1 || pc >= pr->codeLen) {
                return 0;
            }
            a = st[--sp];
            vars[pr->code[pc++]] = isfinite(a) ? a : 0;
            break;
        case OP_NEG:
        case OP_NOT:
            if (sp < 1) {
                return 0;
            }
            st[sp - 1] = op == OP_NEG ? -st[sp - 1] : (st[sp - 1] == 0 ? 1 : 0);
            break;
        case OP_CALL: {
            if (pc >= pr->codeLen) {
                return 0;
            }
            int fn = pr->code[pc++];
            if (fn < 0 || fn >= FN_COUNT) {
                return 0;
            }
            int n = MV_FUNCS[fn].args;
            if (sp < n || sp >= MV_STACK) {
                return 0;
            }
            a = n > 0 ? st[sp - n] : 0;
            b = n > 1 ? st[sp - 1] : 0;
            sp -= n;
            double r = 0;
            switch (fn) {
            case FN_SIN: r = sin(a * MV_RAD); break;
            case FN_COS: r = cos(a * MV_RAD); break;
            case FN_TAN: r = tan(a * MV_RAD); break;
            case FN_ATAN: r = atan(a) / MV_RAD; break;
            case FN_FMOD: r = b != 0 ? fmod(a, b) : 0; break;
            case FN_ABS: r = fabs(a); break;
            case FN_SQRT: r = a > 0 ? sqrt(a) : 0; break;
            case FN_MIN: r = a < b ? a : b; break;
            case FN_MAX: r = a > b ? a : b; break;
            case FN_FLOOR: r = floor(a); break;
            case FN_POW: r = pow(a, b); break;
            case FN_EXP: r = exp(a); break;
            case FN_LOG: r = a > 0 ? log(a) : 0; break;
            case FN_CEIL: r = ceil(a); break;
            case FN_ASIN: r = a >= -1 && a <= 1 ? asin(a) / MV_RAD : 0; break;
            case FN_ACOS: r = a >= -1 && a <= 1 ? acos(a) / MV_RAD : 0; break;
            case FN_RAD: r = a * MV_RAD; break;
            case FN_DEG: r = a / MV_RAD; break;
            case FN_RANDOM: r = MvRandom(); break;
            case FN_RANDOM1: r = a >= 1 ? floor(MvRandom() * floor(a)) + 1 : 0; break;
            case FN_RANDOM2: r = b >= a ? floor(a) + floor(MvRandom() * (floor(b) - floor(a) + 1)) : 0; break;
            case FN_RSIN: r = sin(a); break;
            case FN_RCOS: r = cos(a); break;
            case FN_RTAN: r = tan(a); break;
            case FN_RATAN: r = atan(a); break;
            case FN_RASIN: r = a >= -1 && a <= 1 ? asin(a) : 0; break;
            case FN_RACOS: r = a >= -1 && a <= 1 ? acos(a) : 0; break;
            }
            st[sp++] = isfinite(r) ? r : 0;
            break;
        }
        case OP_CALLU: { // fn, args: the args go into the function's own variables (last pushed = last param)
            if (pc + 1 >= pr->codeLen) {
                return 0;
            }
            int fi = pr->code[pc], n = pr->code[pc + 1];
            pc += 2;
            if (fi < 0 || fi >= pr->funcCount || n < 0 || sp < n || rp >= MV_CALL_DEPTH) {
                return 0;
            }
            const MotionFunc *f = &pr->funcs[fi];
            for (int i = n - 1; i >= 0; i--) {
                double v = st[--sp];
                if (i < f->params) {
                    vars[f->paramVar[i]] = v;
                }
            }
            rstack[rp++] = pc;
            pc = f->entry;
            break;
        }
        case OP_RET:
            if (rp < 1 || sp < 1) {
                return 0;
            }
            pc = rstack[--rp];
            break; // the value stays on the stack for the caller
        case OP_JMP:
        case OP_JZ: {
            if (pc >= pr->codeLen) {
                return 0;
            }
            int to = pr->code[pc++];
            if (to < 0 || to > pr->codeLen) {
                return 0; // backward jumps (while) are bounded by MV_STEP_BUDGET
            }
            if (op == OP_JMP) {
                pc = to;
            } else {
                if (sp < 1) {
                    return 0;
                }
                if (st[--sp] == 0) {
                    pc = to;
                }
            }
            break;
        }
        default: {
            if (sp < 2) {
                return 0;
            }
            b = st[--sp];
            a = st[sp - 1];
            double r = 0;
            switch (op) {
            case OP_ADD: r = a + b; break;
            case OP_SUB: r = a - b; break;
            case OP_MUL: r = a * b; break;
            case OP_DIV: r = b != 0 ? a / b : 0; break;
            case OP_POW: r = pow(a, b); break;
            case OP_MOD: r = b != 0 ? a - floor(a / b) * b : 0; break;
            case OP_LT: r = a < b; break;
            case OP_LE: r = a <= b; break;
            case OP_GT: r = a > b; break;
            case OP_GE: r = a >= b; break;
            case OP_EQ: r = a == b; break;
            case OP_NE: r = a != b; break;
            case OP_AND: r = (a != 0) && (b != 0); break;
            case OP_OR: r = (a != 0) || (b != 0); break;
            default: return 0;
            }
            st[sp - 1] = isfinite(r) ? r : 0;
            break;
        }
        }
    }
    return 1;
}

#endif
