// DmorphHelper: a small companion to VanillaHelpers for DMorph (OctoWoW, WoW
// 1.12.1 build 5875). It lets the addon change two things VanillaHelpers
// can't, only on your own screen:
//
//   - the enchant glow on a weapon (the enchant IDs in a visible item slot)
//   - a player's skin colour, face, hair style, hair colour and facial hair
//     (PLAYER_BYTES and PLAYER_BYTES_2)
//   - a player's size (OBJECT_FIELD_SCALE_X, a float: what Enlarge spells change)
//   - a player's race byte (UNIT_FIELD_BYTES_0): your own race while chat is
//     read during a race morph, and for the race/class skill lookups (your
//     languages, skills, spellbook), so the game understands your languages
//
// Lua functions (registered when the game loads its own):
//   DmorphHelper_Version()                                   -> version
//   DmorphHelper_GetItemEnchants(unit, slot)                 -> permanent, temporary, item shown (v13)
//   DmorphHelper_SetItemEnchants(unit, slot, permanent, temporary)
//   DmorphHelper_HoldItemEnchants(slot[, permanent, temporary]) (v24: your own weapon glow, kept against the server; slot alone lets go)
//   DmorphHelper_GetRealItemEnchants(slot)                   -> real permanent, temporary, held, hooked, writes kept away
//   DmorphHelper_QuietItemBegin(slot) / _QuietItemEnd()      (v25: around SetUnitVisibleItemID: one slot redrawn, no full rebuild)
//   DmorphHelper_GetQuietItems()                             -> hooked, rebuilds held back, slots redrawn, MinHook status, first bytes (v27)
//   DmorphHelper_WriteSlotItem(slot, itemID)                 (v27: the item your slot shows, no redraw: the no-hook way)
//   DmorphHelper_SetUnitItem(unit or GUID, slot, itemID)     (v34: any other player, enemies too, held per GUID; 0 = real)
//   DmorphHelper_ClearUnit([unit or GUID]) / _GetUnitMorphs() (v34: let go of one / all; -> held, kept, hooked)
//   DmorphHelper_SetUnitDisplay(unit or GUID, displayID or 0)   (v35: a model on any other player, held per GUID; v39: NPCs too)
//   DmorphHelper_GetPlayers()                                -> "0x... 0x..." (v38: every other player in view)
//   DmorphHelper_BatchBegin() / _BatchEnd()                  (v28: the helper's rebuilds in between become one)
//   DmorphHelper_QuietGlows(1/0)                             (v29: glows redraw only their weapon, 0 = whole rebuild) -> weapons redrawn
//   DmorphHelper_HoldLook(skin, face, hairStyle, hairColour, facialHair[, real five]) / () (v26: your look, kept against the server)
//   DmorphHelper_GetRealLook()                               -> the real five, held
//   DmorphHelper_RedrawSlot(slot)                            (v26: one slot redrawn, no full rebuild)
//   DmorphHelper_GetPops() / _GetPop(i)                      (v26: every whole-model rebuild of you: count, now / ms ago, source, reason, calls)
//   DmorphHelper_GetLook(unit)                               -> skin, face, hairStyle, hairColour, facialHair
//   DmorphHelper_SetLook(unit, skin, face, hairStyle, hairColour, facialHair)
//   DmorphHelper_GetScale(unit)                              -> scale (1 = normal size)
//   DmorphHelper_SetScale(unit, scale)                       (0.1 to 10)
//   DmorphHelper_GetRace(unit)                               -> race
//   DmorphHelper_SetRace(unit, race)                         (no rebuild)
//   DmorphHelper_SetGender(unit, gender)                     (v32: 0 male / 1 female, no rebuild; ported races)
//   DmorphHelper_SetOwnRace(race)                            (0 = off; see Race morphs)
//   DmorphHelper_Rebuild(unit)
//   DmorphHelper_SetAura(unit, index, spellID)               (v17 experiment: aura field 0-47, through the game's add/remove)
//   DmorphHelper_GetAura(unit, index)                        -> spell ID in that aura field
//   DmorphHelper_SetWeather(type, intensity)                 (0 clear, 1 rain, 2 snow, 3 sandstorm; 0-1)
//   DmorphHelper_ClearWeather()                              (the server's weather again)
//   DmorphHelper_GetWeather()                                -> type, intensity, yours (1/0), server type, intensity
//   DmorphHelper_SetTime(minutes)                            (0-1439 after midnight; -1: the real time)
//   DmorphHelper_GetTime()                                   -> minutes shown, yours (1/0), real minutes
//   DmorphHelper_SetVirtualItem(itemID, templateItemID, displayID[, sheath]) (an item only this PC has;
//                                                            display 0 = the template's; v17: sheath 1-6, 0 = the template's)
//   DmorphHelper_GetVirtualItem(itemID)                       -> templateItemID, displayID, sheath
//   DmorphHelper_SetAmmo(itemID)                             (your own ammo field; 0 = none)
//   DmorphHelper_GetAmmo()                                   -> ammo item ID
//   DmorphHelper_SetRiderPose(displayID, animation)          (v14; riders of that mount display: 120 stand, 97 sit; 91 usual)
//   DmorphHelper_GetRiderPose(displayID)                     -> animation, poses work (1/0)
//   DmorphHelper_SetShotVisual(spellVisualID)                (v18: your ranged attacks' missile; 0 = the weapon's own)
//   DmorphHelper_GetShotVisual()                             -> picked visual, patch in (1/0)
//   DmorphHelper_SetUnitShotVisual(unit, spellVisualID)      (v19: a friendly player's missile, for sharing; 0 = theirs)
//   DmorphHelper_SetMissileMotion(text, motionID[, returnID]) (v43: missiles whose model file holds text fly by
//                                                            WotLK SpellMissileMotion motionID or DMorph 90001+; 0 = off)
//   DmorphHelper_GetMissileMotion(text)                      -> motionID, returnID
//   DmorphHelper_ClearMissileMotions()
//   DmorphHelper_MissileMotions([i])                         -> count, hooked, rules, moved, turned, flying / id, name, n, runs
//   DmorphHelper_ChainPhysics([1|0])                         (v42/v44) -> on, chained weapons seen, steps, down xyz, row/col, root xyz
// unit is a unit token for a player you could help ("player", "target", ...);
// slot is an inventory slot, 1-19. The functions only write the values: the
// addon keeps what it wants and puts it back after the server resends them.
//
// Loaded by VanillaFixes from dlls.txt. It needs VanillaHelpers: the game only
// calls Lua functions outside WoW.exe because VanillaHelpers switches that
// check off. The addresses below are VanillaHelpers' own, so the helper only
// starts once it sees VanillaHelpers' hooks at two of them (the proof that
// this exe and VanillaHelpers agree with it); otherwise, or if VanillaHelpers
// isn't loaded within a minute of the game starting, it does nothing.

#include <windows.h>
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <ctype.h>

#include "MinHook.h"

#define GAME_FASTCALL __attribute__((fastcall))
#define GAME_THISCALL __attribute__((thiscall))

#define HELPER_VERSION 55
static int GAME_FASTCALL Script_SetGlowShader(void *L); // shader glows, near the skin hooks
static int GAME_FASTCALL Script_GlowShaders(void *L);

// Game functions, build 5875 (from VanillaHelpers' Offsets.h).
#define FUN_INVALID_FUNCTION_PTR_CHECK 0x42A320
#define FUN_LOAD_SCRIPT_FUNCTIONS 0x490250
#define FUN_REGISTER_LUA_FUNCTION 0x704120
#define FUN_GET_GUID_FROM_NAME 0x515970
#define FUN_CLNT_OBJ_MGR_OBJECT_PTR 0x468460
#define FUN_CLNT_OBJ_MGR_GET_ACTIVE_PLAYER 0x468550
#define FUN_CGUNIT_C_CAN_ASSIST 0x6066F0
#define FUN_CGUNIT_C_UPDATE_DISPLAY_INFO 0x60ABE0
// The handler the game registers (0x5AB650) for SMSG_MESSAGECHAT (0x96).
#define FUN_CHAT_MESSAGE_HANDLER 0x49D560
// Builds every faction's base reputation from your race (no arguments).
#define FUN_BUILD_BASE_REPUTATION 0x4D5430
// SkillRaceClassInfo for (race, class, skill), fastcall + 1 stack arg; NULL if none.
#define FUN_SKILL_RACE_CLASS_INFO 0x6DDF90
// The same table, second index (exact race + class + skill match), same call;
// 14 callers, among them 0x5EC720, which works out your skill in a chat
// message's language (300 = understood; less and 0x49B560 scrambles the text).
#define FUN_SKILL_RACE_CLASS_FIND 0x6DE040
// Works out every flight path's route from the node you're at (no arguments,
// plain ret), when the flight master sends its nodes (SMSG_SHOWTAXINODES, via
// 0x4DB340). Each step (0x4DBCE0) reads your race byte and skips nodes whose
// flight mounts (TaxiNodes +0x38/+0x3C: 2224 / 3574 Horde, 541 / 3837
// Alliance) are only the other faction's; Lua's TaxiNodeGetType only reads the
// result, so a race morph of the other faction left an empty flight map.
#define FUN_TAXI_BUILD_ROUTES 0x4DC010
#define LUA_IS_NUMBER 0x6F34D0
#define LUA_TO_NUMBER 0x6F3620
#define LUA_PUSH_NUMBER 0x6F3810
#define LUA_IS_STRING 0x6F3510
#define LUA_TO_STRING 0x6F3690
#define LUA_ERROR 0x6F4940
// TSGrowableArray<uint32_t> { alloc, count, data, chunk } of the map cells a
// line crosses (mouse picking, line of sight), and its reserve function
// (thiscall: array, how many more, round up; ret 8).
#define WORLD_LINE_CELLS 0xC962C0
#define FUN_GROWABLE_ARRAY_RESERVE 0x4291F0
// The world's CWeather (NULL outside the world), its SetWeather (thiscall:
// type, intensity, blend; ret 0xC) and the weather sound loop (fastcall:
// sound ID; 0 stops it). The SMSG_WEATHER handler's calls return to RET_*.
#define WEATHER_OBJECT 0xC6326C
#define FUN_CWEATHER_SET_WEATHER 0x67BAF0
#define FUN_PLAY_WEATHER_SOUND 0x4586B0
#define RET_WEATHER_PACKET_SET 0x48FAAA
#define RET_WEATHER_PACKET_SOUND 0x48FAB2
// The game clock (CGameTime at 0xCE8538): minutes of the day (thiscall, ret
// int) and the day so far, 0-1 (thiscall, ret float). The world's lighting,
// sky and sun read them for each frame from the calls returning to RET_*.
#define GAME_CLOCK 0xCE8538
#define FUN_GAME_TIME_MINUTES 0x6424C0
#define FUN_GAME_TIME_DAY_PROGRESS 0x643A70
#define RET_WORLD_LIGHT_MINUTES 0x482BD6
#define RET_WORLD_LIGHT_PROGRESS 0x482BE2
#define RET_WORLD_SKY_MINUTES 0x483DE1
// The item cache's record for an item ID (thiscall: cache, item ID, GUID*,
// callback, user data, ask the server if missing; ret 0x14): ItemStats_C,
// whose display ID is at 0x18. VanillaHelpers' GetItemDisplayID uses it.
#define FUN_DBCACHE_ITEM_STATS_GET_RECORD 0x55BA30
#define ITEM_STATS_DISPLAY_ID 0x18
#define ITEM_STATS_SIZE 468
// Where the weapon is sheathed (Item.dbc: 1 two-hand on the back, 2 staff on
// the back, 3 one-hand at the side, 4 shield on the back, 5 rod, 6 off hand);
// the game's getters 0x5DA170 and 0x62EC00 read it from here.
#define ITEM_STATS_SHEATH 0x1B4
#define HIGHEST_ADDRESS 0xC962D0

// Descriptor fields, as indexes into a unit's uint32 field array.
#define OBJECT_FIELD_SCALE_X 0x4 // a float
#define UNIT_FIELD_BYTES_0 0x24 // race, class, gender, power type (one byte each)

// In the unit object itself (build 5875, from 0x614640 and the per-frame
// size animation at 0x614a90): the size the model is drawn at, and when a
// size animation started (0 = none; it eases from +0xA4 to the field over 2 s).
#define UNIT_SHOWN_SCALE 0x90
#define UNIT_SCALE_ANIM_START 0xA0
#define UNIT_FIELD_DISPLAYID 0x83
#define UNIT_FIELD_NATIVEDISPLAYID 0x84 // the game draws gear only on a character model whose display is this one
#define PLAYER_BYTES 0xC1
#define PLAYER_BYTES_2 0xC2
#define PLAYER_VISIBLE_ITEM_1_0 0x104 // item ID, then 7 enchant IDs (permanent, temporary, ...)
#define VISIBLE_ITEM_STRIDE 0xC
// PLAYER_AMMO_ID (UNIT_END 0xBC + 0x40D), only in your own player's fields.
#define PLAYER_AMMO_ID 0x4C9

#define TYPEMASK_UNIT 0x08 // v39: NPCs and players
#define TYPEMASK_PLAYER 0x10
// Any other display: switching to it and back makes the game rebuild the
// model, which is how VanillaHelpers redraws a unit too.
#define RELOAD_DISPLAY 15435

typedef void(GAME_FASTCALL *LoadScriptFunctions_t)(void);
typedef void(GAME_FASTCALL *RegisterFunction_t)(const char *name, uintptr_t func);
typedef uint64_t(GAME_FASTCALL *GetGUIDFromName_t)(const char *name);
typedef void *(GAME_FASTCALL *ObjectPtr_t)(uint32_t typeMask, const char *debug, uint64_t guid, int debugCode);
typedef uint64_t(GAME_FASTCALL *GetActivePlayer_t)(void);
typedef uint8_t(GAME_THISCALL *CanAssist_t)(void *unit, void *other);
typedef void(GAME_THISCALL *UpdateDisplayInfo_t)(void *unit);
typedef uint8_t(GAME_FASTCALL *LuaIsNumber_t)(void *L, int index);
typedef double(GAME_FASTCALL *LuaToNumber_t)(void *L, int index);
typedef void(GAME_FASTCALL *LuaPushNumber_t)(void *L, double value);
typedef uint8_t(GAME_FASTCALL *LuaIsString_t)(void *L, int index);
typedef const char *(GAME_FASTCALL *LuaToString_t)(void *L, int index);
typedef void(__cdecl *LuaError_t)(void *L, const char *message);

#define RegisterFunction ((RegisterFunction_t)FUN_REGISTER_LUA_FUNCTION)
#define GetGUIDFromName ((GetGUIDFromName_t)FUN_GET_GUID_FROM_NAME)
#define ObjectPtr ((ObjectPtr_t)FUN_CLNT_OBJ_MGR_OBJECT_PTR)
#define GetActivePlayer ((GetActivePlayer_t)FUN_CLNT_OBJ_MGR_GET_ACTIVE_PLAYER)
#define CanAssist ((CanAssist_t)FUN_CGUNIT_C_CAN_ASSIST)
#define UpdateDisplayInfo ((UpdateDisplayInfo_t)FUN_CGUNIT_C_UPDATE_DISPLAY_INFO)
#define LuaIsNumber ((LuaIsNumber_t)LUA_IS_NUMBER)
#define LuaToNumber ((LuaToNumber_t)LUA_TO_NUMBER)
#define LuaPushNumber ((LuaPushNumber_t)LUA_PUSH_NUMBER)
#define LuaIsString ((LuaIsString_t)LUA_IS_STRING)
#define LuaToString ((LuaToString_t)LUA_TO_STRING)
#define LuaError ((LuaError_t)LUA_ERROR)

static LoadScriptFunctions_t LoadScriptFunctions_o = NULL;

static uint32_t *Fields(void *unit) {
    return *(uint32_t **)((char *)unit + 0x8);
}

// The player a unit token names, if it's you or someone you could help.
// Raises a Lua error (which doesn't return) otherwise.
static int ParseGuid(const char *s, uint32_t *guid);
static void *PlayerArg(void *L, int index, const char *usage) {
    if (!LuaIsString(L, index)) {
        LuaError(L, usage);
        return NULL;
    }
    // v36 (15 Dec 2026, user: "why is he not turning into UD like me"): a "0x..." GUID works too, so DMorph's
    // "Me" race reaches players nearby that are no unit token (not target, mouseover or in the group).
    const char *s = LuaToString(L, index);
    uint32_t pg[2];
    uint64_t guid = ParseGuid(s, pg) ? (((uint64_t)pg[1] << 32) | pg[0]) : GetGUIDFromName(s);
    void *unit = guid ? ObjectPtr(TYPEMASK_PLAYER, NULL, guid, 0) : NULL;
    if (!unit) {
        LuaError(L, "Unit not found.");
        return NULL;
    }
    void *me = ObjectPtr(TYPEMASK_PLAYER, NULL, GetActivePlayer(), 0);
    if (unit != me && !(me && CanAssist(me, unit))) {
        LuaError(L, "Unit is not friendly.");
        return NULL;
    }
    return unit;
}

// A whole number from min to max at index; raises a Lua error otherwise.
static uint32_t NumberArg(void *L, int index, double min, double max, const char *usage) {
    if (!LuaIsNumber(L, index)) {
        LuaError(L, usage);
        return 0;
    }
    double v = LuaToNumber(L, index);
    if (v < min || v > max || v != (double)(uint32_t)v) {
        LuaError(L, usage);
        return 0;
    }
    return (uint32_t)v;
}

static void Reload(void *unit) {
    uint32_t *f = Fields(unit);
    uint32_t display = f[UNIT_FIELD_DISPLAYID];
    f[UNIT_FIELD_DISPLAYID] = RELOAD_DISPLAY;
    UpdateDisplayInfo(unit);
    f[UNIT_FIELD_DISPLAYID] = display;
    UpdateDisplayInfo(unit);
}

// v26 pop log: why the helper itself rebuilds (the reason is copied, Lua strings move).
static char g_reason[64];
// v28 (Khijazi's pop report: "glow picked", "skin, face or hair changed", ... in the same
// second): between DmorphHelper_BatchBegin() and _BatchEnd() the helper's rebuilds wait, and
// End does one for all of them.
static int g_batch;
static DWORD g_batchSince; // a batch left open (a Lua error before End) stops holding after 1 s
static void *g_batchUnit;
static char g_batchReason[64];
static void ReloadFor(void *unit, const char *why) {
    if (g_batch && GetTickCount() - g_batchSince > 1000) {
        g_batch = 0;
    }
    if (g_batch) {
        if (g_batchUnit && g_batchUnit != unit) {
            g_batch = 0; // another unit: not batched (never happens: the addon batches only you)
        } else {
            g_batchUnit = unit;
            size_t used = strlen(g_batchReason);
            _snprintf(g_batchReason + used, sizeof g_batchReason - 1 - used, "%s%s", used ? " + " : "", why ? why : "");
            g_batchReason[sizeof g_batchReason - 1] = 0;
            return;
        }
    }
    strncpy(g_reason, why ? why : "", sizeof g_reason - 1);
    g_reason[sizeof g_reason - 1] = 0;
    Reload(unit);
    g_reason[0] = 0;
}

static int GAME_FASTCALL Script_BatchBegin(void *L) {
    g_batch = 1;
    g_batchSince = GetTickCount();
    g_batchUnit = NULL;
    g_batchReason[0] = 0;
    return 0;
}

// -> 1 if it rebuilt (once, for everything asked since BatchBegin).
static int GAME_FASTCALL Script_BatchEnd(void *L) {
    void *unit = g_batch ? g_batchUnit : NULL;
    char why[64];
    strcpy(why, g_batchReason);
    g_batch = 0;
    g_batchUnit = NULL;
    g_batchReason[0] = 0;
    // Still you (no loading screen came in between).
    if (unit && unit == ObjectPtr(TYPEMASK_PLAYER, NULL, GetActivePlayer(), 0)) {
        ReloadFor(unit, why);
        LuaPushNumber(L, 1);
    } else {
        LuaPushNumber(L, 0);
    }
    return 1;
}

static int GAME_FASTCALL Script_Version(void *L) {
    LuaPushNumber(L, HELPER_VERSION);
    return 1;
}

// Ammo. A ranged attack's missile comes from your ammo item (arrows, bullets)
// for bows, guns and crossbows; a character without ammo (a wand user in a
// bow morph) fires nothing. The field is only yours: the addon writes the
// ammo it wants and puts it back when the server resends the real one.
static void *Me(void);
#ifdef DMORPH_DIAG
static void DiagLog(const char *what, void *caller, uint32_t a, uint32_t b);
#endif

static int GAME_FASTCALL Script_SetAmmo(void *L) {
    uint32_t item = NumberArg(L, 1, 0, 2147483647.0, "Usage: DmorphHelper_SetAmmo(itemID or 0)");
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    Fields(me)[PLAYER_AMMO_ID] = item;
    return 0;
}

static int GAME_FASTCALL Script_GetAmmo(void *L) {
    void *me = Me();
    LuaPushNumber(L, me ? Fields(me)[PLAYER_AMMO_ID] : 0);
    return 1;
}

static const char *ENCHANTS_USAGE = "Usage: DmorphHelper_GetItemEnchants(unit, slot 1-19)";
static const char *SET_ENCHANTS_USAGE = "Usage: DmorphHelper_SetItemEnchants(unit, slot 1-19, permanent, temporary)";

// v13 also returns the item the slot shows (PLAYER_VISIBLE_ITEM_<slot>_0): the
// addon checks its item morphs against it. VanillaHelpers keeps a morph against
// the server's writes (its CGObject_C::SetBlock hook), but some slots went back
// to the real item in combat (user report: head, waist, legs, feet, hands while
// tanking), and asking VanillaHelpers again changes nothing while it thinks
// the morph is still on.
static int GAME_FASTCALL Script_GetItemEnchants(void *L) {
    void *unit = PlayerArg(L, 1, ENCHANTS_USAGE);
    uint32_t slot = NumberArg(L, 2, 1, 19, ENCHANTS_USAGE);
    uint32_t *f = Fields(unit) + PLAYER_VISIBLE_ITEM_1_0 + (slot - 1) * VISIBLE_ITEM_STRIDE;
    LuaPushNumber(L, f[1]);
    LuaPushNumber(L, f[2]);
    LuaPushNumber(L, f[0]);
    return 3;
}

// v29 (Khijazi's pop report after 3.2.5: only "DMorph: glow picked", many times): a glow
// is part of its weapon, and the game shows a server's enchant change (an oil, a poison)
// through the visible-item field callback's one-slot redraw (0x5DEE30, see v25), not a
// rebuild. So a glow is now written and shown the same way: only that weapon is redrawn.
// DmorphHelper_QuietGlows(0) (/dmorph quiet off) goes back to the whole-model rebuild.
static int g_loudGlows;
static uint32_t g_glowRedraws;
// v31 (crash #132 at 0x4C7F1B, 10 Dec 2026): for your own character the one-slot redraw also
// updates the character window's item list, whose array the game makes (0x4C6D30) only after
// it has fired PLAYER_UNGHOST and PLAYER_ENTERING_WORLD on a loading screen, and frees when you
// leave the world. Without the array nothing is redrawn; the slot's values are still written.
#define PAPERDOLL_SLOTS 0xB71F60
static int CanRedrawSlots(void) {
    return *(void *volatile *)PAPERDOLL_SLOTS != NULL;
}
static void ShowEnchants(void *unit, uint32_t slot, uint32_t permanent, uint32_t temporary, const char *why) {
    // The slot's 12-value block starts 2 before PLAYER_VISIBLE_ITEM_<slot>_0 (the creator GUID).
    uint32_t *block = Fields(unit) + (PLAYER_VISIBLE_ITEM_1_0 - 2) + (slot - 1) * VISIBLE_ITEM_STRIDE;
    if (block[3] == permanent && block[4] == temporary) {
        return;
    }
    uint32_t old[VISIBLE_ITEM_STRIDE];
    memcpy(old, block, sizeof old);
    block[3] = permanent;
    block[4] = temporary;
    if (g_loudGlows) {
        ReloadFor(unit, why);
        return;
    }
    if (!CanRedrawSlots()) {
        return;
    }
    typedef void(GAME_THISCALL * SlotRedraw_t)(void *unit, uint32_t offset, uint32_t *old);
    uint32_t offset = (PLAYER_VISIBLE_ITEM_1_0 - 2 - 0xBC) * 4 + (slot - 1) * VISIBLE_ITEM_STRIDE * 4;
    ((SlotRedraw_t)0x5DEE30)(unit, offset, old);
    g_glowRedraws++;
}

static int GAME_FASTCALL Script_QuietGlows(void *L) {
    g_loudGlows = LuaIsNumber(L, 1) && LuaToNumber(L, 1) == 0;
    LuaPushNumber(L, g_glowRedraws);
    return 1;
}

static int GAME_FASTCALL Script_SetItemEnchants(void *L) {
    void *unit = PlayerArg(L, 1, SET_ENCHANTS_USAGE);
    uint32_t slot = NumberArg(L, 2, 1, 19, SET_ENCHANTS_USAGE);
    uint32_t permanent = NumberArg(L, 3, 0, 1000000, SET_ENCHANTS_USAGE);
    uint32_t temporary = NumberArg(L, 4, 0, 1000000, SET_ENCHANTS_USAGE);
    ShowEnchants(unit, slot, permanent, temporary, "glow written (older way)");
    return 0;
}

static BOOL IsJump(uintptr_t address);

// v24, held glows (Khijazi, 17 Nov: "switching/equipping a different item makes
// your character pop in and out"). Swapping a weapon makes the server write the
// new weapon's enchants into the slot's fields; the addon then wrote the picked
// glow back with SetItemEnchants, whose full rebuild was the pop. Now a picked
// glow is HELD: the server's writes to your own main hand, off hand and ranged
// enchant fields go through CGObject_C::SetBlock (0x6142E0, the same hook
// VanillaHelpers uses to keep item morphs: fields[index] = value), where they are
// kept as the real values and the picked ones stay in the field. Nothing in the
// field changes, so the game redraws nothing. Hooked on first use only, like
// VanillaHelpers does; either hook may come first (both are MinHook detours).
#define FUN_CGOBJECT_C_SET_BLOCK 0x6142E0
#define HOLD_FIRST_SLOT 16
#define HOLD_SLOTS 3 // 16 main hand, 17 off hand, 18 ranged
typedef int(GAME_THISCALL *SetBlock_t)(void *object, uint32_t index, uint32_t value);
static SetBlock_t SetBlock_o = NULL;
static int g_holdHooked = 0; // 1 hooked, -1 couldn't
static uint32_t g_holdGuid[2];
static uint8_t g_held[HOLD_SLOTS];
static uint32_t g_holdWant[HOLD_SLOTS][2];
static uint32_t g_holdReal[HOLD_SLOTS][2];
static uint32_t g_holdKept; // server writes kept away (for /dmorph check)
// v26: your picked skin, face and hair are held the same way (PLAYER_BYTES, and the low byte
// of PLAYER_BYTES_2 = facial hair; the server writes BYTES_2 for other things too, such as
// being rested, and every write used to have the addon put the look back with a rebuild).
static uint8_t g_lookHeld;
static uint32_t g_lookWant[2], g_lookReal[2]; // PLAYER_BYTES, facial hair

// v34, PvP morphs (user, 14 Dec 2026: "we need to be able to change enemy skins"): the gear
// any OTHER player shows, enemies included, only on this screen. VanillaHelpers (and this
// helper's PlayerArg) only morph players you could help; the fields of every player in sight
// are in memory all the same. Only the visible item IDs change: never the display ID or the
// size, because a model's size is its click box and selection circle in this client.
// Kept per GUID, so a player who leaves sight gets the look back when they return (the
// UpdateDisplayInfo detour writes it before every rebuild, see QuietDisplay_h), and the
// server's writes to those item fields are kept away in SetBlock_h as for your own glows.
#define UNIT_MORPHS 64
typedef struct {
    uint32_t guid[2];
    uint32_t mask;          // bit slot-1 = slot held
    uint32_t want[19];      // item ID shown
    uint32_t real[19];      // the server's item ID
    uint32_t display;       // v35: model shown (0 = their own)
    uint32_t realDisplay;   // the server's display ID
} UnitMorph;
static UnitMorph g_unitMorph[UNIT_MORPHS];
static int g_unitMorphs; // entries in use (the first n)
static uint32_t g_unitKept; // server writes kept away

static UnitMorph *FindUnitMorph(const uint32_t *guid) {
    for (int i = 0; i < g_unitMorphs; i++) {
        if (g_unitMorph[i].guid[0] == guid[0] && g_unitMorph[i].guid[1] == guid[1]) {
            return &g_unitMorph[i];
        }
    }
    return NULL;
}

// Holds belong to one character: another one logged in drops them.
static void HoldOwner(uint32_t *fields) {
    if (fields[0] != g_holdGuid[0] || fields[1] != g_holdGuid[1]) {
        memset(g_held, 0, sizeof g_held);
        g_lookHeld = 0;
        g_holdGuid[0] = fields[0];
        g_holdGuid[1] = fields[1];
    }
}

static int GAME_THISCALL SetBlock_h(void *object, uint32_t index, uint32_t value) {
    if ((index == PLAYER_BYTES || index == PLAYER_BYTES_2) && g_lookHeld) {
        uint32_t *f = Fields(object);
        if (f && f[0] == g_holdGuid[0] && f[1] == g_holdGuid[1]) {
            if (index == PLAYER_BYTES) {
                g_lookReal[0] = value;
                value = g_lookWant[0];
            } else {
                g_lookReal[1] = value & 0xFF;
                value = (value & 0xFFFFFF00u) | g_lookWant[1];
            }
            g_holdKept++;
        }
        return SetBlock_o(object, index, value);
    }
    // Cheap test first: this runs for every field of every object the server updates.
    if (g_unitMorphs && index == UNIT_FIELD_DISPLAYID) {
        uint32_t *f = Fields(object);
        UnitMorph *m = f ? FindUnitMorph(f) : NULL;
        if (m && m->display) {
            m->realDisplay = value;
            if (value != m->display) {
                g_unitKept++;
            }
            value = m->display;
        }
        return SetBlock_o(object, index, value);
    }
    if (g_unitMorphs && index >= PLAYER_VISIBLE_ITEM_1_0 && index < PLAYER_VISIBLE_ITEM_1_0 + 19 * VISIBLE_ITEM_STRIDE &&
        (index - PLAYER_VISIBLE_ITEM_1_0) % VISIBLE_ITEM_STRIDE == 0) {
        uint32_t *f = Fields(object);
        UnitMorph *m = f ? FindUnitMorph(f) : NULL;
        uint32_t s = (index - PLAYER_VISIBLE_ITEM_1_0) / VISIBLE_ITEM_STRIDE;
        if (m && (m->mask & (1u << s))) {
            m->real[s] = value;
            if (value != m->want[s]) {
                g_unitKept++;
            }
            value = m->want[s];
        }
        return SetBlock_o(object, index, value);
    }
    uint32_t first = PLAYER_VISIBLE_ITEM_1_0 + (HOLD_FIRST_SLOT - 1) * VISIBLE_ITEM_STRIDE;
    if (index > first && index < first + HOLD_SLOTS * VISIBLE_ITEM_STRIDE) {
        uint32_t k = (index - first) / VISIBLE_ITEM_STRIDE;
        uint32_t j = (index - first) % VISIBLE_ITEM_STRIDE; // 1 permanent, 2 temporary
        if ((j == 1 || j == 2) && g_held[k]) {
            uint32_t *f = Fields(object);
            if (f && f[0] == g_holdGuid[0] && f[1] == g_holdGuid[1]) {
                g_holdReal[k][j - 1] = value;
                if (value != g_holdWant[k][j - 1]) {
                    g_holdKept++;
                }
                value = g_holdWant[k][j - 1];
            }
        }
    }
    return SetBlock_o(object, index, value);
}

static int HoldHook(void) {
    if (g_holdHooked) {
        return g_holdHooked > 0;
    }
    g_holdHooked = -1;
    // The game's own start, or another DLL's detour (a jump).
    static const uint8_t stock[9] = { 0x55, 0x8B, 0xEC, 0x8B, 0x41, 0x08, 0x8B, 0x4D, 0x0C };
    if ((memcmp((const void *)FUN_CGOBJECT_C_SET_BLOCK, stock, sizeof stock) == 0 || IsJump(FUN_CGOBJECT_C_SET_BLOCK)) &&
        MH_CreateHook((LPVOID)FUN_CGOBJECT_C_SET_BLOCK, (LPVOID)&SetBlock_h, (LPVOID *)&SetBlock_o) == MH_OK &&
        MH_EnableHook((LPVOID)FUN_CGOBJECT_C_SET_BLOCK) == MH_OK) {
        g_holdHooked = 1;
    }
    return g_holdHooked > 0;
}

static const char *HOLD_USAGE = "Usage: DmorphHelper_HoldItemEnchants(slot 16-18, permanent, temporary[, realPermanent, realTemporary]) or (slot) to let go";

// DmorphHelper_HoldItemEnchants(slot, permanent, temporary): shows and holds a glow on
// your own weapon slot (one rebuild if the field changes, none after). (slot) alone
// lets go and puts the real values back. -> 1 held / 0 couldn't hook (use SetItemEnchants).
static int GAME_FASTCALL Script_HoldItemEnchants(void *L) {
    uint32_t slot = NumberArg(L, 1, HOLD_FIRST_SLOT, HOLD_FIRST_SLOT + HOLD_SLOTS - 1, HOLD_USAGE);
    uint32_t k = slot - HOLD_FIRST_SLOT;
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    uint32_t *fields = Fields(me);
    uint32_t *f = fields + PLAYER_VISIBLE_ITEM_1_0 + (slot - 1) * VISIBLE_ITEM_STRIDE;
    HoldOwner(fields); // another character since: nothing held is ours any more
    if (!LuaIsNumber(L, 2)) {
        if (g_held[k]) {
            g_held[k] = 0;
            ShowEnchants(me, slot, g_holdReal[k][0], g_holdReal[k][1], "glow taken off");
        }
        LuaPushNumber(L, 1);
        return 1;
    }
    uint32_t permanent = NumberArg(L, 2, 0, 1000000, HOLD_USAGE);
    uint32_t temporary = NumberArg(L, 3, 0, 1000000, HOLD_USAGE);
    if (!HoldHook()) {
        LuaPushNumber(L, 0);
        return 1;
    }
    if (!g_held[k]) {
        // The real values: given by the addon (it wrote a glow there the older way), else the field's.
        int given = LuaIsNumber(L, 4) && LuaIsNumber(L, 5);
        g_holdReal[k][0] = given ? NumberArg(L, 4, 0, 1000000, HOLD_USAGE) : f[1];
        g_holdReal[k][1] = given ? NumberArg(L, 5, 0, 1000000, HOLD_USAGE) : f[2];
    }
    g_holdWant[k][0] = permanent;
    g_holdWant[k][1] = temporary;
    g_held[k] = 1;
    ShowEnchants(me, slot, permanent, temporary, "glow picked");
    LuaPushNumber(L, 1);
    return 1;
}

// DmorphHelper_GetRealItemEnchants(slot) -> the server's permanent, temporary for your own
// weapon slot (under a held glow: its last writes), held (1/0), hooked (1/0/-1), writes kept away.
static int GAME_FASTCALL Script_GetRealItemEnchants(void *L) {
    uint32_t slot = NumberArg(L, 1, HOLD_FIRST_SLOT, HOLD_FIRST_SLOT + HOLD_SLOTS - 1,
                              "Usage: DmorphHelper_GetRealItemEnchants(slot 16-18)");
    uint32_t k = slot - HOLD_FIRST_SLOT;
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    uint32_t *fields = Fields(me);
    uint32_t *f = fields + PLAYER_VISIBLE_ITEM_1_0 + (slot - 1) * VISIBLE_ITEM_STRIDE;
    int held = g_held[k] && fields[0] == g_holdGuid[0] && fields[1] == g_holdGuid[1];
    LuaPushNumber(L, held ? g_holdReal[k][0] : f[1]);
    LuaPushNumber(L, held ? g_holdReal[k][1] : f[2]);
    LuaPushNumber(L, held ? 1 : 0);
    LuaPushNumber(L, g_holdHooked);
    LuaPushNumber(L, g_holdKept);
    return 5;
}

// v25, quiet item morphs (Keenhoof, 23 Nov: with a morph on the shield, "when he equips or
// unequips a shield the whole model pops"). Follow gear switches the off hand's morph then,
// and VanillaHelpers shows every item morph change with ReloadUnitDisplay: display 15435
// and back, UpdateDisplayInfo (0x60ABE0) twice, a full rebuild. The game redraws one slot
// on its own: the PLAYER_VISIBLE_ITEM field callback (0x5E2810, through OctoWoW's queue at
// 0xD08000, which merges calls and only replays one if the slot's values changed since) calls
// 0x5DEE30 (thiscall: player, byte offset of the slot's 12-value block past UNIT_END, i.e.
// 0x118 + (slot - 1) * 0x30, pointer to the block's OLD values; ret 8): weapons are attached
// again, armour repainted, as for a real equip, which doesn't blink.
// DmorphHelper_QuietItemBegin(slot) keeps the slot's old values and lets your own model's
// UpdateDisplayInfo calls pass by for a moment (at most QUIET_MS); the addon then sets the
// morph through VanillaHelpers as always (its overrides stay right); DmorphHelper_QuietItemEnd()
// redraws just that slot if it changed. -> 1, or 0 if the hook couldn't go on (then nothing
// is held back and VanillaHelpers rebuilds as before).
#define FUN_VISIBLE_ITEM_CHANGED 0x5DEE30
#define PLAYER_VISIBLE_ITEM_1_CREATOR (PLAYER_VISIBLE_ITEM_1_0 - 2)
#define UNIT_END 0xBC
#define QUIET_MS 500
typedef void(GAME_THISCALL *SlotChanged_t)(void *unit, uint32_t offset, uint32_t *old);
static UpdateDisplayInfo_t QuietDisplay_o = NULL;
static int g_quietHooked = 0; // 1 hooked, -1 couldn't
static void *g_quietUnit = NULL;
static DWORD g_quietSince;
static uint32_t g_quietSlot;
static uint32_t g_quietOld[VISIBLE_ITEM_STRIDE];
static uint32_t g_quietSkipped, g_quietRedraws;

// v26 pop log (user, 25 Nov: "there is still full character popping... stop this for good"):
// every whole-model rebuild of your own character that does happen, with the code that asked
// (module + offset of the caller) and, for the helper's own, why. Calls within POP_JOIN_MS of
// the last one from the same place count as one pop (a rebuild is two calls).
#define POP_LOG 32
#define POP_JOIN_MS 150
typedef struct {
    DWORD tick;
    uint32_t calls;
    char source[48];
    char reason[64];
} PopEntry;
static PopEntry g_pops[POP_LOG];
static uint32_t g_popCount; // all pops seen

static void LogPop(void *caller) {
    char source[48] = "?";
    HMODULE mod = NULL;
    char path[MAX_PATH];
    if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           (LPCSTR)caller, &mod) && mod && GetModuleFileNameA(mod, path, sizeof path)) {
        const char *name = strrchr(path, '\\');
        name = name ? name + 1 : path;
        uintptr_t at = (uintptr_t)caller;
        if (mod != GetModuleHandleA(NULL)) {
            at -= (uintptr_t)mod; // other DLLs load at changing addresses
        }
        _snprintf(source, sizeof source - 1, "%.30s+%lx", name, (unsigned long)at);
    }
    DWORD now = GetTickCount();
    if (g_popCount) {
        PopEntry *last = &g_pops[(g_popCount - 1) % POP_LOG];
        if (now - last->tick < POP_JOIN_MS && strcmp(last->reason, g_reason) == 0 &&
            (g_reason[0] || strcmp(last->source, source) == 0)) {
            last->calls++;
            last->tick = now;
            return;
        }
    }
    PopEntry *e = &g_pops[g_popCount % POP_LOG];
    e->tick = now;
    e->calls = 1;
    strcpy(e->source, source);
    strcpy(e->reason, g_reason);
    g_popCount++;
}

static void GAME_THISCALL QuietDisplay_h(void *unit) {
    if (unit && unit == g_quietUnit && GetTickCount() - g_quietSince < QUIET_MS) {
        g_quietSkipped++;
        return;
    }
    if (unit && unit == Me()) {
        LogPop(__builtin_return_address(0));
    } else if (unit && g_unitMorphs) {
        // v34: a held PvP morph goes back into the fields before every rebuild, so a
        // player coming back into sight (a new object, written without SetBlock) shows it.
        uint32_t *f = Fields(unit);
        UnitMorph *m = f ? FindUnitMorph(f) : NULL;
        if (m && m->display && f[UNIT_FIELD_DISPLAYID] != m->display) {
            if (f[UNIT_FIELD_DISPLAYID] != RELOAD_DISPLAY) {
                m->realDisplay = f[UNIT_FIELD_DISPLAYID];
            }
            f[UNIT_FIELD_DISPLAYID] = m->display;
        }
        if (m) {
            for (uint32_t s = 0; s < 19; s++) {
                uint32_t *item = f + PLAYER_VISIBLE_ITEM_1_0 + s * VISIBLE_ITEM_STRIDE;
                if ((m->mask & (1u << s)) && *item != m->want[s]) {
                    m->real[s] = *item;
                    *item = m->want[s];
                }
            }
        }
    }
    QuietDisplay_o(unit);
}

typedef void(GAME_FASTCALL *LuaPushString_t)(void *L, const char *s);
#define LuaPushString ((LuaPushString_t)0x6F3890)
// DmorphHelper_GetPops() -> pops seen, ms now (GetTickCount); DmorphHelper_GetPop(i) (1 = latest)
// -> ms ago, source, reason, calls.
static int GAME_FASTCALL Script_GetPops(void *L) {
    LuaPushNumber(L, g_popCount);
    LuaPushNumber(L, GetTickCount());
    return 2;
}
static int GAME_FASTCALL Script_GetPop(void *L) {
    uint32_t i = NumberArg(L, 1, 1, POP_LOG, "Usage: DmorphHelper_GetPop(1-32)");
    if (i > g_popCount) {
        return 0;
    }
    PopEntry *e = &g_pops[(g_popCount - i) % POP_LOG];
    LuaPushNumber(L, GetTickCount() - e->tick);
    LuaPushString(L, e->source);
    LuaPushString(L, e->reason);
    LuaPushNumber(L, e->calls);
    return 4;
}

// v27 (Khijazi: "Hook FAILED"): no check of the first bytes any more (another DLL had patched
// UpdateDisplayInfo some other way than a plain jump); MinHook itself refuses code it can't
// move. A failure is retried on the next use and its details kept for /dmorph quiet.
static int g_quietErr; // MinHook status of the last try
static uint8_t g_quietBytes[8]; // the function's first bytes at that try
static int QuietHook(void) {
    if (g_quietHooked > 0) {
        return 1;
    }
    memcpy(g_quietBytes, (const void *)FUN_CGUNIT_C_UPDATE_DISPLAY_INFO, sizeof g_quietBytes);
    MH_STATUS status = MH_CreateHook((LPVOID)FUN_CGUNIT_C_UPDATE_DISPLAY_INFO, (LPVOID)&QuietDisplay_h,
                                     (LPVOID *)&QuietDisplay_o);
    if (status == MH_OK || status == MH_ERROR_ALREADY_CREATED) {
        status = MH_EnableHook((LPVOID)FUN_CGUNIT_C_UPDATE_DISPLAY_INFO);
        if (status == MH_ERROR_ENABLED) {
            status = MH_OK;
        }
    }
    g_quietErr = status;
    g_quietHooked = status == MH_OK ? 1 : -1;
    return g_quietHooked > 0;
}

static uint32_t *SlotBlock(void *unit, uint32_t slot) {
    return Fields(unit) + PLAYER_VISIBLE_ITEM_1_CREATOR + (slot - 1) * VISIBLE_ITEM_STRIDE;
}

static int GAME_FASTCALL Script_QuietItemBegin(void *L) {
    uint32_t slot = NumberArg(L, 1, 1, 19, "Usage: DmorphHelper_QuietItemBegin(slot 1-19)");
    void *me = Me();
    g_quietUnit = NULL;
    if (!me) {
        LuaPushNumber(L, 0);
        return 1;
    }
    // v27: the slot is kept even without the hook, for the addon's no-hook way (it writes
    // the slot first with DmorphHelper_WriteSlotItem) and QuietItemEnd's one-slot redraw.
    int hooked = QuietHook();
    memcpy(g_quietOld, SlotBlock(me, slot), sizeof g_quietOld);
    g_quietSlot = slot;
    g_quietSince = GetTickCount();
    g_quietUnit = me;
    LuaPushNumber(L, hooked ? 1 : 0);
    return 1;
}

// v27: DmorphHelper_WriteSlotItem(slot, itemID) writes the item your own slot shows, nothing
// else (no redraw). With it written first, VanillaHelpers finds the slot already showing the
// morph and doesn't rebuild the model; QuietItemEnd then redraws just the slot.
static int GAME_FASTCALL Script_WriteSlotItem(void *L) {
    static const char *usage = "Usage: DmorphHelper_WriteSlotItem(slot 1-19, itemID)";
    uint32_t slot = NumberArg(L, 1, 1, 19, usage);
    uint32_t item = NumberArg(L, 2, 0, 2147483647.0, usage);
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    Fields(me)[PLAYER_VISIBLE_ITEM_1_0 + (slot - 1) * VISIBLE_ITEM_STRIDE] = item;
    return 0;
}

// v34 PvP morphs (see UnitMorph). The unit is a token ("target", "mouseover", "raid3") or a
// GUID string "0x0000000000ABCDEF" (SuperWoW hands them out); a player out of sight can be
// given by GUID and gets the look when they come into sight. Never yourself: your own look
// is VanillaHelpers' (its own SetBlock hold), and two holds on one field would fight.
static const char *UNIT_MORPH_USAGE = "Usage: DmorphHelper_SetUnitItem(unit or GUID, slot 1-19, itemID or 0)";

static int ParseGuid(const char *s, uint32_t *guid) {
    if (!s || s[0] != '0' || (s[1] != 'x' && s[1] != 'X')) {
        return 0;
    }
    uint64_t v = 0;
    int digits = 0;
    for (const char *p = s + 2; *p; p++, digits++) {
        int d = (*p >= '0' && *p <= '9') ? *p - '0' : (*p >= 'a' && *p <= 'f') ? *p - 'a' + 10
              : (*p >= 'A' && *p <= 'F') ? *p - 'A' + 10 : -1;
        if (d < 0 || digits >= 16) {
            return 0;
        }
        v = (v << 4) | (uint64_t)d;
    }
    guid[0] = (uint32_t)v;
    guid[1] = (uint32_t)(v >> 32);
    return digits > 0;
}

// The player and their GUID; unit = NULL when given by GUID and not in sight. Lua error otherwise.
static void *AnyPlayerArg(void *L, int index, uint32_t *guid, const char *usage) {
    if (!LuaIsString(L, index)) {
        LuaError(L, usage);
        return NULL;
    }
    const char *s = LuaToString(L, index);
    uint64_t g = 0;
    int byGuid = ParseGuid(s, guid);
    if (byGuid) {
        g = ((uint64_t)guid[1] << 32) | guid[0];
    } else {
        g = GetGUIDFromName(s);
        guid[0] = (uint32_t)g;
        guid[1] = (uint32_t)(g >> 32);
    }
    if (!g) {
        LuaError(L, "Unit not found.");
        return NULL;
    }
    if (g == GetActivePlayer()) {
        LuaError(L, "Not for yourself: use your own look.");
        return NULL;
    }
    void *unit = ObjectPtr(TYPEMASK_PLAYER, NULL, g, 0);
    // Players' GUIDs have a high part of 0 in this client; anything else is an NPC or object.
    if (!unit && (!byGuid || guid[1] != 0)) {
        LuaError(L, "Not a player.");
        return NULL;
    }
    return unit;
}

// v39 (user, 16 Dec 2026: "change a friendly NPC ... enemies bosses anything"): any unit but you, NPCs too,
// for the model only (NPCs have no visible-item fields). The holds (SetBlock_h, QuietDisplay_h) go by the GUID
// in the object's fields, which every unit has. A GUID not in sight is held for when it comes.
static void *AnyUnitArg(void *L, int index, uint32_t *guid, const char *usage) {
    if (!LuaIsString(L, index)) {
        LuaError(L, usage);
        return NULL;
    }
    const char *s = LuaToString(L, index);
    uint64_t g = 0;
    if (ParseGuid(s, guid)) {
        g = ((uint64_t)guid[1] << 32) | guid[0];
    } else {
        g = GetGUIDFromName(s);
        guid[0] = (uint32_t)g;
        guid[1] = (uint32_t)(g >> 32);
    }
    if (!g) {
        LuaError(L, "Unit not found.");
        return NULL;
    }
    if (g == GetActivePlayer()) {
        LuaError(L, "Not for yourself: use your own look.");
        return NULL;
    }
    return ObjectPtr(TYPEMASK_UNIT, NULL, g, 0);
}

// Shows `item` in a player's slot (0-based s) with the one-slot redraw, as a real equip does.
static void ShowUnitItem(void *unit, uint32_t s, uint32_t item) {
    uint32_t *block = Fields(unit) + PLAYER_VISIBLE_ITEM_1_CREATOR + s * VISIBLE_ITEM_STRIDE;
    if (block[2] == item) {
        return;
    }
    uint32_t old[VISIBLE_ITEM_STRIDE];
    memcpy(old, block, sizeof old);
    block[2] = item;
    if (!CanRedrawSlots()) {
        return; // loading screen: the rebuild on world entry draws it
    }
    typedef void(GAME_THISCALL * SlotRedraw_t)(void *unit, uint32_t offset, uint32_t *old);
    ((SlotRedraw_t)FUN_VISIBLE_ITEM_CHANGED)(unit, (PLAYER_VISIBLE_ITEM_1_CREATOR - UNIT_END) * 4 + s * VISIBLE_ITEM_STRIDE * 4, old);
}

// DmorphHelper_SetUnitItem(unit or GUID, slot, itemID): holds itemID in that player's slot;
// 0 lets go (the real item again). -> 1, or 0 when the hooks couldn't go on (then the look
// shows until the server or a rebuild changes it).
static int GAME_FASTCALL Script_SetUnitItem(void *L) {
    uint32_t guid[2];
    void *unit = AnyPlayerArg(L, 1, guid, UNIT_MORPH_USAGE);
    uint32_t slot = NumberArg(L, 2, 1, 19, UNIT_MORPH_USAGE);
    uint32_t item = NumberArg(L, 3, 0, 2147483647.0, UNIT_MORPH_USAGE);
    uint32_t s = slot - 1, bit = 1u << s;
    int hooked = HoldHook() & QuietHook();
    UnitMorph *m = FindUnitMorph(guid);
    if (item == 0) {
        if (m && (m->mask & bit)) {
            m->mask &= ~bit;
            if (unit) {
                ShowUnitItem(unit, s, m->real[s]);
            }
            if (!m->mask && !m->display) {
                *m = g_unitMorph[--g_unitMorphs]; // the last one moves into the gap
            }
        }
        LuaPushNumber(L, hooked);
        return 1;
    }
    if (!m) {
        if (g_unitMorphs >= UNIT_MORPHS) {
            LuaError(L, "DmorphHelper: too many players morphed (64).");
            return 0;
        }
        m = &g_unitMorph[g_unitMorphs++];
        memset(m, 0, sizeof *m);
        m->guid[0] = guid[0];
        m->guid[1] = guid[1];
    }
    if (!(m->mask & bit)) {
        m->real[s] = unit ? Fields(unit)[PLAYER_VISIBLE_ITEM_1_0 + s * VISIBLE_ITEM_STRIDE] : 0;
    }
    m->want[s] = item;
    m->mask |= bit;
    if (unit) {
        ShowUnitItem(unit, s, item);
    }
    LuaPushNumber(L, hooked);
    return 1;
}

// Puts the real model back on a player whose held model is let go (m->display already 0).
static void ShowRealDisplay(void *unit, UnitMorph *m) {
    if (unit && m->realDisplay && Fields(unit)[UNIT_FIELD_DISPLAYID] != m->realDisplay) {
        Fields(unit)[UNIT_FIELD_DISPLAYID] = m->realDisplay;
        Reload(unit);
    }
}

// v35: DmorphHelper_SetUnitDisplay(unit or GUID, displayID or 0): holds a model on that player
// (enemies too), as SetUnitItem holds gear; 0 lets go. A whole-model rebuild, as any morph.
// The addon keeps the models it offers small (their size is the click box). -> 1, or 0 when the
// hooks couldn't go on.
static int GAME_FASTCALL Script_SetUnitDisplay(void *L) {
    static const char *usage = "Usage: DmorphHelper_SetUnitDisplay(unit or GUID, displayID or 0)";
    uint32_t guid[2];
    void *unit = AnyUnitArg(L, 1, guid, usage);
    uint32_t display = NumberArg(L, 2, 0, 1000000, usage);
    int hooked = HoldHook() & QuietHook();
    UnitMorph *m = FindUnitMorph(guid);
    if (display == 0) {
        if (m && m->display) {
            m->display = 0;
            ShowRealDisplay(unit, m);
            if (!m->mask) {
                *m = g_unitMorph[--g_unitMorphs];
            }
        }
        LuaPushNumber(L, hooked);
        return 1;
    }
    if (!m) {
        if (g_unitMorphs >= UNIT_MORPHS) {
            LuaError(L, "DmorphHelper: too many players morphed (64).");
            return 0;
        }
        m = &g_unitMorph[g_unitMorphs++];
        memset(m, 0, sizeof *m);
        m->guid[0] = guid[0];
        m->guid[1] = guid[1];
    }
    if (!m->display && unit) {
        m->realDisplay = Fields(unit)[UNIT_FIELD_DISPLAYID];
    }
    m->display = display;
    if (unit && Fields(unit)[UNIT_FIELD_DISPLAYID] != display) {
        Fields(unit)[UNIT_FIELD_DISPLAYID] = display;
        Reload(unit);
    }
    LuaPushNumber(L, hooked);
    return 1;
}

// DmorphHelper_ClearUnit(unit or GUID): every held slot of that player lets go.
// DmorphHelper_ClearUnit() with nothing: everyone's (those in sight are redrawn).
static int GAME_FASTCALL Script_ClearUnit(void *L) {
    if (!LuaIsString(L, 1)) {
        while (g_unitMorphs) {
            UnitMorph *m = &g_unitMorph[--g_unitMorphs];
            uint64_t g = ((uint64_t)m->guid[1] << 32) | m->guid[0];
            void *unit = ObjectPtr(TYPEMASK_UNIT, NULL, g, 0);
            if (m->display) {
                m->display = 0;
                ShowRealDisplay(unit, m);
            }
            for (uint32_t s = 0; unit && s < 19; s++) {
                if (m->mask & (1u << s)) {
                    ShowUnitItem(unit, s, m->real[s]);
                }
            }
        }
        return 0;
    }
    uint32_t guid[2];
    void *unit = AnyUnitArg(L, 1, guid, "Usage: DmorphHelper_ClearUnit([unit or GUID])");
    UnitMorph *found = FindUnitMorph(guid);
    if (found) {
        UnitMorph copy = *found; // taken out first, so the rebuild detour leaves them alone
        *found = g_unitMorph[--g_unitMorphs];
        UnitMorph *m = &copy;
        if (m->display) {
            m->display = 0;
            ShowRealDisplay(unit, m);
        }
        for (uint32_t s = 0; unit && s < 19; s++) {
            if (m->mask & (1u << s)) {
                ShowUnitItem(unit, s, m->real[s]);
            }
        }
    }
    return 0;
}


// v38: DmorphHelper_GetPlayers() -> the GUIDs of every other player the client has in view, one string,
// "0x0000000000ABCDEF 0x..." (user, 15 Dec 2026: "morphs dont need hover ... out of group": DMorph asks
// these players itself instead of waiting for a target or mouseover). The game's own visible-object
// walk (ClntObjMgrEnumVisibleObjects 0x468380: ecx = callback, edx = its first argument; the callback
// gets that in ecx and the GUID on the stack, returns 0 to stop).
#define FUN_CLNT_OBJ_MGR_ENUM_VISIBLE 0x468380
typedef int(GAME_FASTCALL *EnumVisibleCb_t)(uint32_t param, uint64_t guid);
typedef int(GAME_FASTCALL *EnumVisible_t)(EnumVisibleCb_t cb, uint32_t param);
#define PLAYERS_MAX 200
static uint64_t g_playersFound[PLAYERS_MAX];
static int g_playersCount;
static int GAME_FASTCALL PlayersCb(uint32_t param, uint64_t guid) {
    // Players' GUIDs have a high part of 0 in this client (see PlayerArg).
    if ((guid >> 32) == 0 && guid && g_playersCount < PLAYERS_MAX && ObjectPtr(TYPEMASK_PLAYER, NULL, guid, 0)) {
        g_playersFound[g_playersCount++] = guid;
    }
    return g_playersCount < PLAYERS_MAX;
}
static int GAME_FASTCALL Script_GetPlayers(void *L) {
    static char out[PLAYERS_MAX * 19 + 1];
    uint64_t me = GetActivePlayer();
    size_t used = 0;
    g_playersCount = 0;
    out[0] = 0;
    if (me) {
        ((EnumVisible_t)FUN_CLNT_OBJ_MGR_ENUM_VISIBLE)(PlayersCb, 0);
        for (int i = 0; i < g_playersCount; i++) {
            if (g_playersFound[i] == me) {
                continue;
            }
            int n = _snprintf(out + used, sizeof out - 1 - used, "%s0x%016llX", used ? " " : "", (unsigned long long)g_playersFound[i]);
            if (n <= 0) {
                break;
            }
            used += (size_t)n;
        }
    }
    out[used] = 0;
    LuaPushString(L, out);
    return 1;
}
// DmorphHelper_GetUnitMorphs() -> players held, server writes kept away, hooks on (1/0)
static int GAME_FASTCALL Script_GetUnitMorphs(void *L) {
    LuaPushNumber(L, g_unitMorphs);
    LuaPushNumber(L, g_unitKept);
    LuaPushNumber(L, g_holdHooked > 0 && g_quietHooked > 0);
    return 3;
}

static int GAME_FASTCALL Script_QuietItemEnd(void *L) {
    void *unit = g_quietUnit;
    g_quietUnit = NULL;
    int redrawn = 0;
    // Still you (no loading screen in between) and the slot changed: redraw just it.
    if (unit && unit == Me() && CanRedrawSlots() && memcmp(g_quietOld, SlotBlock(unit, g_quietSlot), sizeof g_quietOld) != 0) {
        uint32_t offset = (PLAYER_VISIBLE_ITEM_1_CREATOR - UNIT_END) * 4 + (g_quietSlot - 1) * VISIBLE_ITEM_STRIDE * 4;
        ((SlotChanged_t)FUN_VISIBLE_ITEM_CHANGED)(unit, offset, g_quietOld);
        g_quietRedraws++;
        redrawn = 1;
    }
    LuaPushNumber(L, redrawn);
    return 1;
}

// v26: DmorphHelper_RedrawSlot(slot 1-19) redraws one of your own slots as it is now (what the
// whole-model rebuilds were for: the login check that ported items loaded, a set worn again).
static int GAME_FASTCALL Script_RedrawSlot(void *L) {
    uint32_t slot = NumberArg(L, 1, 1, 19, "Usage: DmorphHelper_RedrawSlot(slot 1-19)");
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    if (!CanRedrawSlots()) {
        return 0;
    }
    uint32_t old[VISIBLE_ITEM_STRIDE];
    memcpy(old, SlotBlock(me, slot), sizeof old);
    uint32_t offset = (PLAYER_VISIBLE_ITEM_1_CREATOR - UNIT_END) * 4 + (slot - 1) * VISIBLE_ITEM_STRIDE * 4;
    ((SlotChanged_t)FUN_VISIBLE_ITEM_CHANGED)(me, offset, old);
    g_quietRedraws++;
    return 0;
}

// -> hooked (1/0/-1), rebuilds held back, slots redrawn.
// v27: then the MinHook status of the last try and the function's first 8 bytes (hex) then.
static int GAME_FASTCALL Script_GetQuietItems(void *L) {
    if (g_quietHooked <= 0) {
        QuietHook(); // try again: another DLL may have finished patching since
    }
    char bytes[32];
    _snprintf(bytes, sizeof bytes - 1, "%02X %02X %02X %02X %02X %02X %02X %02X", g_quietBytes[0], g_quietBytes[1],
              g_quietBytes[2], g_quietBytes[3], g_quietBytes[4], g_quietBytes[5], g_quietBytes[6], g_quietBytes[7]);
    bytes[sizeof bytes - 1] = 0;
    LuaPushNumber(L, g_quietHooked);
    LuaPushNumber(L, g_quietSkipped);
    LuaPushNumber(L, g_quietRedraws);
    LuaPushNumber(L, g_quietErr);
    LuaPushString(L, bytes);
    return 5;
}

static const char *LOOK_USAGE = "Usage: DmorphHelper_GetLook(unit)";
static const char *SET_LOOK_USAGE = "Usage: DmorphHelper_SetLook(unit, skin, face, hairStyle, hairColour, facialHair)";

static int GAME_FASTCALL Script_GetLook(void *L) {
    void *unit = PlayerArg(L, 1, LOOK_USAGE);
    uint32_t *f = Fields(unit);
    uint32_t bytes = f[PLAYER_BYTES];
    LuaPushNumber(L, bytes & 0xFF);
    LuaPushNumber(L, (bytes >> 8) & 0xFF);
    LuaPushNumber(L, (bytes >> 16) & 0xFF);
    LuaPushNumber(L, (bytes >> 24) & 0xFF);
    LuaPushNumber(L, f[PLAYER_BYTES_2] & 0xFF);
    return 5;
}

static int GAME_FASTCALL Script_SetLook(void *L) {
    void *unit = PlayerArg(L, 1, SET_LOOK_USAGE);
    uint32_t skin = NumberArg(L, 2, 0, 255, SET_LOOK_USAGE);
    uint32_t face = NumberArg(L, 3, 0, 255, SET_LOOK_USAGE);
    uint32_t hairStyle = NumberArg(L, 4, 0, 255, SET_LOOK_USAGE);
    uint32_t hairColour = NumberArg(L, 5, 0, 255, SET_LOOK_USAGE);
    uint32_t facialHair = NumberArg(L, 6, 0, 255, SET_LOOK_USAGE);
    uint32_t *f = Fields(unit);
    uint32_t bytes = skin | (face << 8) | (hairStyle << 16) | (hairColour << 24);
    uint32_t bytes2 = (f[PLAYER_BYTES_2] & 0xFFFFFF00u) | facialHair;
    if (f[PLAYER_BYTES] != bytes || f[PLAYER_BYTES_2] != bytes2) {
        f[PLAYER_BYTES] = bytes;
        f[PLAYER_BYTES_2] = bytes2;
        ReloadFor(unit, "skin, face or hair changed");
    }
    return 0;
}

// v53: DmorphHelper_HideHorns(1/0[, redraw]) (Khijazi, 29 Dec 2026: "hide Tauren horns when wearing a helmet") ->
// table rows it holds. When a helmet goes on, the game (0x479AB8..0x479B33) reads the helmet's HelmetGeosetVisData
// row (rows 0xC0DC4C, highest ID 0xC0DC50): +4 hides the hair (part 1 shows), +16 hides group 3 (301 shows), one bit
// per race. The horns ARE the hair on Tauren (race 6); Highmountain (15) wears its antlers in group 3 (320), so 1.12
// never hides either. On: every row that hides a Human's hair gets those bits too; off: the rows as they were.
// Circlets and glasses hide no Human hair, so horns stay with them. The table is in memory only, no file changes.
#define HORN_ROWS 4096
static int g_horns;
static int g_hornCount;
static struct { int id; uint32_t hair, third; } g_hornOld[HORN_ROWS];
static int HornRows(int on) {
    int32_t highest = *(int32_t *)0xC0DC50;
    uint32_t **rows = *(uint32_t ***)0xC0DC4C;
    if (!rows || highest <= 0 || highest > 1000000) {
        return -1;
    }
    if (on && !g_horns) {
        g_hornCount = 0;
        for (int32_t id = 1; id <= highest && g_hornCount < HORN_ROWS; id++) {
            uint32_t *r = rows[id];
            if (r && (r[1] & (1u << 1))) {
                g_hornOld[g_hornCount].id = id;
                g_hornOld[g_hornCount].hair = r[1];
                g_hornOld[g_hornCount].third = r[4];
                g_hornCount++;
                r[1] |= (1u << 6) | (1u << 15);
                r[4] |= 1u << 15;
            }
        }
        g_horns = 1;
    } else if (!on && g_horns) {
        for (int i = 0; i < g_hornCount; i++) {
            uint32_t *r = g_hornOld[i].id <= highest ? rows[g_hornOld[i].id] : NULL;
            if (r) {
                r[1] = g_hornOld[i].hair;
                r[4] = g_hornOld[i].third;
            }
        }
        g_hornCount = 0;
        g_horns = 0;
    }
    return g_hornCount;
}
// The HD switch lays other rows over this table (pack A has one): our bits come off before and go on again after, or a
// switch would bring the horns back, or keep them hidden for good.
static void HornsAroundSwitch(int done) {
    static int had;
    if (!done) {
        had = g_horns;
        HornRows(0);
    } else if (had) {
        HornRows(1);
    }
}
static int GAME_FASTCALL Script_HideHorns(void *L) {
    if (LuaIsNumber(L, 1)) {
        int was = g_horns;
        int rows = HornRows(LuaToNumber(L, 1) != 0);
        if (rows < 0) {
            LuaPushNumber(L, -1); // the table isn't there: nothing changed
            return 1;
        }
        void *me = Me();
        if (me && was != g_horns && LuaIsNumber(L, 2) && LuaToNumber(L, 2) != 0) {
            ReloadFor(me, "horns under helmets");
        }
    }
    LuaPushNumber(L, g_horns);
    LuaPushNumber(L, g_hornCount);
    return 2;
}

// v26: DmorphHelper_HoldLook(skin, face, hairStyle, hairColour, facialHair[, the real five])
// shows and holds a look on your own character (one rebuild when it changes, none when the
// server writes the fields again); HoldLook() lets go and puts the real look back.
// -> 1 held, 0 the hook couldn't go on (use SetLook).
static const char *HOLD_LOOK_USAGE = "Usage: DmorphHelper_HoldLook(skin, face, hairStyle, hairColour, facialHair[, real five]) or () to let go";
static int GAME_FASTCALL Script_HoldLook(void *L) {
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    uint32_t *f = Fields(me);
    HoldOwner(f);
    if (!LuaIsNumber(L, 1)) {
        if (g_lookHeld) {
            g_lookHeld = 0;
            uint32_t bytes2 = (f[PLAYER_BYTES_2] & 0xFFFFFF00u) | g_lookReal[1];
            if (f[PLAYER_BYTES] != g_lookReal[0] || f[PLAYER_BYTES_2] != bytes2) {
                f[PLAYER_BYTES] = g_lookReal[0];
                f[PLAYER_BYTES_2] = bytes2;
                ReloadFor(me, "own skin, face or hair back");
            }
        }
        LuaPushNumber(L, 1);
        return 1;
    }
    uint32_t v[10];
    for (int i = 0; i < 5; i++) {
        v[i] = NumberArg(L, i + 1, 0, 255, HOLD_LOOK_USAGE);
    }
    int given = LuaIsNumber(L, 6);
    for (int i = 5; i < 10; i++) {
        v[i] = given ? NumberArg(L, i + 1, 0, 255, HOLD_LOOK_USAGE) : 0;
    }
    if (!HoldHook()) {
        LuaPushNumber(L, 0);
        return 1;
    }
    if (!g_lookHeld) {
        g_lookReal[0] = given ? (v[5] | (v[6] << 8) | (v[7] << 16) | (v[8] << 24)) : f[PLAYER_BYTES];
        g_lookReal[1] = given ? v[9] : (f[PLAYER_BYTES_2] & 0xFF);
    }
    g_lookWant[0] = v[0] | (v[1] << 8) | (v[2] << 16) | (v[3] << 24);
    g_lookWant[1] = v[4];
    g_lookHeld = 1;
    uint32_t bytes2 = (f[PLAYER_BYTES_2] & 0xFFFFFF00u) | g_lookWant[1];
    if (f[PLAYER_BYTES] != g_lookWant[0] || f[PLAYER_BYTES_2] != bytes2) {
        f[PLAYER_BYTES] = g_lookWant[0];
        f[PLAYER_BYTES_2] = bytes2;
        ReloadFor(me, "skin, face or hair changed");
    }
    LuaPushNumber(L, 1);
    return 1;
}

// -> the server's skin, face, hairStyle, hairColour, facialHair (under a held look: its last
// writes), held (1/0).
static int GAME_FASTCALL Script_GetRealLook(void *L) {
    void *me = Me();
    if (!me) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    uint32_t *f = Fields(me);
    int held = g_lookHeld && f[0] == g_holdGuid[0] && f[1] == g_holdGuid[1];
    uint32_t bytes = held ? g_lookReal[0] : f[PLAYER_BYTES];
    LuaPushNumber(L, bytes & 0xFF);
    LuaPushNumber(L, (bytes >> 8) & 0xFF);
    LuaPushNumber(L, (bytes >> 16) & 0xFF);
    LuaPushNumber(L, (bytes >> 24) & 0xFF);
    LuaPushNumber(L, held ? g_lookReal[1] : (f[PLAYER_BYTES_2] & 0xFF));
    LuaPushNumber(L, held ? 1 : 0);
    return 6;
}

static const char *SCALE_USAGE = "Usage: DmorphHelper_GetScale(unit)";
static const char *SET_SCALE_USAGE = "Usage: DmorphHelper_SetScale(unit, scale 0.1-10)";

static int GAME_FASTCALL Script_GetScale(void *L) {
    void *unit = PlayerArg(L, 1, SCALE_USAGE);
    float scale;
    memcpy(&scale, Fields(unit) + OBJECT_FIELD_SCALE_X, sizeof scale);
    LuaPushNumber(L, scale);
    return 1;
}

// v40 (16 Dec 2026, user: "/dance1"): play one animation on a player, on this screen only. The game's own
// SMSG_EMOTE handler 0x5E66B0 -> 0x5FCD20 (Emotes.dbc row -> AnimationData ID) ends in 0x5FE2F0, thiscall
// (unit, animation ID): the one-shot emote player. Hero models carry dance clips in animation slots no player
// uses (Custom0-3 = 153-156); a model without that ID falls back through its playable lookup (to Stand).
#define FUN_CGUNIT_C_PLAY_EMOTE_ANIM 0x5FE2F0
typedef void(GAME_THISCALL *PlayEmoteAnim_t)(void *unit, uint32_t anim);
#define PLAY_ANIM_USAGE "Usage: DmorphHelper_PlayAnim(unit or guid, animationID)"
static int GAME_FASTCALL Script_PlayAnim(void *L) {
    static const uint8_t stock[] = {0x55, 0x8B, 0xEC, 0x81, 0xEC, 0x64, 0x01, 0x00, 0x00};
    void *unit = PlayerArg(L, 1, PLAY_ANIM_USAGE);
    uint32_t anim = NumberArg(L, 2, 0, 505, PLAY_ANIM_USAGE);
    if (memcmp((const void *)FUN_CGUNIT_C_PLAY_EMOTE_ANIM, stock, sizeof stock) != 0) {
        LuaPushNumber(L, 0);
        return 1;
    }
    ((PlayEmoteAnim_t)FUN_CGUNIT_C_PLAY_EMOTE_ANIM)(unit, anim);
    LuaPushNumber(L, 1);
    return 1;
}

static int GAME_FASTCALL Script_SetScale(void *L) {
    void *unit = PlayerArg(L, 1, SET_SCALE_USAGE);
    if (!LuaIsNumber(L, 2)) {
        LuaError(L, SET_SCALE_USAGE);
        return 0;
    }
    double v = LuaToNumber(L, 2);
    if (!(v >= 0.1 && v <= 10)) {
        LuaError(L, SET_SCALE_USAGE);
        return 0;
    }
    float scale = (float)v;
    uint32_t *f = Fields(unit);
    memcpy(f + OBJECT_FIELD_SCALE_X, &scale, sizeof scale);
    // The field is what the camera reads; the model is drawn at the unit's
    // own copy, which the game only animates towards the field when the
    // server changes it. So set that copy too, and stop any such animation,
    // as the game's own "size at once" code at 0x614640 does.
    memcpy((char *)unit + UNIT_SHOWN_SCALE, &scale, sizeof scale);
    *(uint32_t *)((char *)unit + UNIT_SCALE_ANIM_START) = 0;
    return 0;
}

// Race morphs. VanillaHelpers writes the morph's race into your race byte,
// and the game needs it there: it builds and textures your model from it
// (skin, face, hair, helmets), sometimes well after the model was built. But
// the game also reads it to decide which languages you understand, and
// garbles your own and your faction's chat when it thinks you're another
// race. So the byte keeps the morph's race, and only while the game handles
// an incoming chat message (SMSG_MESSAGECHAT), or works out your base
// reputations (BuildReputation_h, below), does it hold your own
// race (DmorphHelper_SetOwnRace). The addon swaps it the same way, without a
// rebuild, while the flight map, spellbook or reputation list is open
// (DmorphHelper_SetRace).
typedef int(GAME_FASTCALL *MessageHandler_t)(void *param, uint32_t msgId, uint32_t time, void *msg);
static MessageHandler_t ChatHandler_o = NULL;
static uint32_t g_ownRace = 0;
static uint64_t g_ownGuid = 0; // the character g_ownRace is for
typedef void (*BuildReputation_t)(void);
static BuildReputation_t BuildReputation_o = NULL;
typedef void *(GAME_FASTCALL *SkillRaceClass_t)(uint32_t race, uint32_t cls, uint32_t skill);
static SkillRaceClass_t SkillRaceClass_o = NULL;
static uint32_t g_builtRace = 0; // the race the base reputations were built with

static void *Me(void) {
    uint64_t guid = GetActivePlayer();
    return guid ? ObjectPtr(TYPEMASK_PLAYER, NULL, guid, 0) : NULL;
}

static void WriteRace(void *unit, uint32_t race) {
    uint32_t *f = Fields(unit);
    f[UNIT_FIELD_BYTES_0] = (f[UNIT_FIELD_BYTES_0] & 0xFFFFFF00u) | race;
}

// Your own race, if the addon has said it for the character you're on now
// (after logging on to another one it says it again).
static uint32_t OwnRace(void) {
    uint64_t me = g_ownRace ? GetActivePlayer() : 0;
    if (me && !g_ownGuid) {
        g_ownGuid = me; // v51: it was said before the character was in the world
    }
    return me && me == g_ownGuid ? g_ownRace : 0;
}

// Your own race in the byte for one call of the game's. HoldOwnRace writes it
// (hold.race = the race it found, 0 if nothing was changed); ReleaseOwnRace
// puts that race back, but only if the byte still holds your own race and your
// model is still the same display: if a morph went on or off meanwhile (addons'
// Lua runs inside the chat handler), VanillaHelpers has written the race that
// goes with it, and that stays. v15 and older put the old race back whatever
// happened, which could leave a morph's race on your own model (wrong skin, no
// gear) until the game was restarted.
typedef struct {
    uint32_t own, race, display;
} RaceHold;

static RaceHold HoldOwnRace(uint32_t own) {
    RaceHold hold = { own, 0, 0 };
    void *me = own ? Me() : NULL;
    if (!me) {
        return hold;
    }
    uint32_t race = Fields(me)[UNIT_FIELD_BYTES_0] & 0xFF;
    if (race != own) {
        hold.race = race;
        hold.display = Fields(me)[UNIT_FIELD_DISPLAYID];
        WriteRace(me, own);
    }
    return hold;
}

static void ReleaseOwnRace(RaceHold hold) {
    void *me = hold.race ? Me() : NULL;
    if (me && (Fields(me)[UNIT_FIELD_BYTES_0] & 0xFF) == hold.own &&
        Fields(me)[UNIT_FIELD_DISPLAYID] == hold.display) {
        WriteRace(me, hold.race);
    }
}

static int GAME_FASTCALL ChatHandler_h(void *param, uint32_t msgId, uint32_t time, void *msg) {
    RaceHold hold = HoldOwnRace(OwnRace());
    int result = ChatHandler_o(param, msgId, time, msg);
    ReleaseOwnRace(hold);
    return result;
}

// How an NPC feels about you (name colour, talking to it, the bank) comes
// from your standing with its faction: what the server sent plus a base
// value per faction that depends on your race. The game works the base
// values out from the race byte once (BuildReputation, on entering the world
// and when the server sends your reputations) and keeps them. Built with an
// Alliance morph's race, Horde NPCs stay hostile until the next build. So
// every build uses your own race, and DmorphHelper_SetOwnRace builds again
// when the last one used another race.
static void BuildReputation_h(void) {
    void *me = Me();
    if (!me) {
        BuildReputation_o();
        return;
    }
    uint32_t own = OwnRace();
    if (!own) {
        own = Fields(me)[UNIT_FIELD_BYTES_0] & 0xFF;
    }
    RaceHold hold = HoldOwnRace(own);
    BuildReputation_o();
    ReleaseOwnRace(hold);
    g_builtRace = own;
#ifdef DMORPH_DIAG
    DiagLog("reputation", __builtin_return_address(0), own, Fields(me)[UNIT_FIELD_BYTES_0] & 0xFF);
#endif
}

// Flight paths (v16): the routes are worked out with your own race, so a race
// morph of the other faction still shows your faction's flight paths.
typedef void (*TaxiBuildRoutes_t)(void);
static TaxiBuildRoutes_t TaxiBuildRoutes_o = NULL;
static void TaxiBuildRoutes_h(void) {
    RaceHold hold = HoldOwnRace(OwnRace());
    TaxiBuildRoutes_o();
    ReleaseOwnRace(hold);
}

// Your skills (weapon skills, professions, languages) and how the spellbook
// sorts your spells come from a table per race and class, which the game
// looks up with your race byte. With a race morph's race there it finds no
// row for some of your skills, and the skill list (GetSkillLineInfo) reads
// the missing row and crashes. So a lookup with the morph's race in your
// byte is made with your own race.
// The race a lookup should use: your own when it was asked with the morph's
// race that sits in your byte.
static uint32_t LookupRace(uint32_t race) {
    uint32_t own = OwnRace();
    if (own && race != own) {
        void *me = Me();
        if (me && race == (Fields(me)[UNIT_FIELD_BYTES_0] & 0xFF)) {
            return own;
        }
    }
    return race;
}

#include "SkillRow.h"
#define RET_SKILL_LIST 0x4D37A8 // GetSkillLineInfo's lookup returns here; it reads the row unchecked
static void *SkillRowStock(uint32_t race, uint32_t cls, uint32_t skill) {
    return SkillRaceClass_o(race, cls, skill);
}
static void *GAME_FASTCALL SkillRaceClass_h(uint32_t race, uint32_t cls, uint32_t skill) {
    return SkillRowFor(SkillRowStock, LookupRace(race), cls, skill,
                       (uintptr_t)__builtin_return_address(0) == RET_SKILL_LIST);
}

// Chat languages (v15): whether you understand a message is your skill in its
// language (0x5EC720), found through the table's second index with the race
// byte. Holding your own race only while SMSG_MESSAGECHAT runs (ChatHandler_h)
// missed every message the game queues until the sender's name is known
// (0x49CAE0 queues, the name-cache callback 0x49CCC0 shows it later), and your
// own and your faction's chat came out scrambled during a race morph (user
// report, 18 Oct 2026). This lookup is made with your own race too.
static SkillRaceClass_t SkillRaceClassFind_o = NULL;
static void *GAME_FASTCALL SkillRaceClassFind_h(uint32_t race, uint32_t cls, uint32_t skill) {
    return SkillRaceClassFind_o(LookupRace(race), cls, skill);
}

static const char *RACE_USAGE = "Usage: DmorphHelper_GetRace(unit)";
static const char *SET_RACE_USAGE = "Usage: DmorphHelper_SetRace(unit, race 1-30)";
static const char *OWN_RACE_USAGE = "Usage: DmorphHelper_SetOwnRace(race 0-20)";
static const char *REBUILD_USAGE = "Usage: DmorphHelper_Rebuild(unit)";

static int GAME_FASTCALL Script_GetRace(void *L) {
    void *unit = PlayerArg(L, 1, RACE_USAGE);
    LuaPushNumber(L, Fields(unit)[UNIT_FIELD_BYTES_0] & 0xFF);
    return 1;
}

// Writes a race byte without rebuilding the model.
// v36: races 21-23 (Vulpera, Mag'har, Mechagnome) are ported races too; the byte takes up to 30.
static int GAME_FASTCALL Script_SetRace(void *L) {
    void *unit = PlayerArg(L, 1, SET_RACE_USAGE);
    WriteRace(unit, NumberArg(L, 2, 1, 30, SET_RACE_USAGE));
    return 0;
}

// v32: writes a gender byte (0 male, 1 female) without rebuilding the model. VanillaHelpers only sets the
// gender for the ten races it knows; a ported race (Draenei 11, ...) needs it from here.
static const char *SET_GENDER_USAGE = "Usage: DmorphHelper_SetGender(unit, gender 0-1)";
static int GAME_FASTCALL Script_SetGender(void *L) {
    void *unit = PlayerArg(L, 1, SET_GENDER_USAGE);
    uint32_t g = NumberArg(L, 2, 0, 1, SET_GENDER_USAGE);
    uint32_t *f = Fields(unit);
    f[UNIT_FIELD_BYTES_0] = (f[UNIT_FIELD_BYTES_0] & 0xFF00FFFFu) | (g << 16);
    return 0;
}

// v33 (14 Dec 2026, Draenei showed no gear): the game dresses a character model only when the display is the
// native display. VanillaHelpers sets that for the ten races it knows; a ported race needs it from here.
static const char *NATIVE_USAGE = "Usage: DmorphHelper_SetNativeDisplay(unit, displayID) / DmorphHelper_GetNativeDisplay(unit)";
static int GAME_FASTCALL Script_GetNativeDisplay(void *L) {
    void *unit = PlayerArg(L, 1, NATIVE_USAGE);
    LuaPushNumber(L, Fields(unit)[UNIT_FIELD_NATIVEDISPLAYID]);
    return 1;
}
static int GAME_FASTCALL Script_SetNativeDisplay(void *L) {
    void *unit = PlayerArg(L, 1, NATIVE_USAGE);
    Fields(unit)[UNIT_FIELD_NATIVEDISPLAYID] = NumberArg(L, 2, 1, 1000000, NATIVE_USAGE);
    return 0;
}

// Your own race, for chat and reactions during a race morph; 0 turns it off.
static int GAME_FASTCALL Script_SetOwnRace(void *L) {
    uint32_t race = NumberArg(L, 1, 0, 20, OWN_RACE_USAGE);
    if (!ChatHandler_o || !BuildReputation_o) {
        LuaError(L, "DmorphHelper couldn't hook the game's chat or reputation code.");
        return 0;
    }
    g_ownRace = race;
    g_ownGuid = GetActivePlayer();
    if (race && race != g_builtRace && Me()) {
        BuildReputation_h();
    }
    return 0;
}

// Rebuilds a model (for a change the game made without rebuilding it).
// v26: an optional second argument names why, for the pop log.
static int GAME_FASTCALL Script_Rebuild(void *L) {
    void *unit = PlayerArg(L, 1, REBUILD_USAGE);
    ReloadFor(unit, LuaIsString(L, 2) ? LuaToString(L, 2) : "DMorph rebuild");
    return 0;
}

// Aura fields (v17, an experiment for "Extra wear"): UNIT_FIELD_AURA holds the
// spell ID of each aura a unit has (0-31 buffs, 32-47 debuffs); the game draws
// a spell's state visual (SpellVisual's state kit: shadow form, wings...) for
// the auras it finds there. Writes one, then rebuilds the model so the game
// looks at the auras again. Only on this screen; the server's next write of
// that slot replaces it.
#define UNIT_FIELD_AURA 0x2F
#define FUN_AURA_REMOVED 0x6123F0
typedef void(GAME_THISCALL *AuraRemoved_t)(void *unit, uint32_t index, uint32_t oldSpell);
#define AuraRemoved ((AuraRemoved_t)FUN_AURA_REMOVED)
#define FUN_AURA_ADDED 0x612320 // thiscall: unit, aura index, spell; ret 8
#define AuraAdded ((AuraRemoved_t)FUN_AURA_ADDED)
#define FUN_AURA_VISUAL 0x5FF350 // thiscall: unit, aura index; ret 4
typedef void(GAME_THISCALL *AuraVisual_t)(void *unit, uint32_t index);
#define AuraVisual ((AuraVisual_t)FUN_AURA_VISUAL)
#define FUN_AURA_STOP_VISUAL 0x5FF290 // thiscall: unit, aura index; ret 4
#define AuraStopVisual ((AuraVisual_t)FUN_AURA_STOP_VISUAL)
#include "LookRows.h"
static uint32_t g_lookMissing = 0; // the last look nobody knows
static const char *AURA_USAGE = "Usage: DmorphHelper_SetAura(unit, index 0-47, spellID or 0)";
static int GAME_FASTCALL Script_SetAura(void *L) {
    void *unit = PlayerArg(L, 1, AURA_USAGE);
    uint32_t index = NumberArg(L, 2, 0, 47, AURA_USAGE);
    uint32_t spell = NumberArg(L, 3, 0, 2147483647.0, AURA_USAGE);
    if (!unit) {
        return 0;
    }
    if (spell && !LookMake(spell)) { // v55: looks are made when they are put on
        g_lookMissing = spell;
    }
    uint32_t *aura = &Fields(unit)[UNIT_FIELD_AURA + index];
    // The game's aura code (seen in the update-block code 0x604Dxx):
    // 0x5FF350 (thiscall: unit, index; ret 4) reads the spell in the field,
    // caches it (unit +0xB58) and starts its state visual (0x60EDF0); the
    // removal 0x6123F0 (unit, index, old spell; ret 8) runs it too, so the
    // field must already be empty then, else it starts the old look again
    // (user, 30 Oct: Shadowform's see-through body stayed until a relog);
    // the add 0x612320 (unit, index, spell; ret 8) doesn't start the visual.
    // 0x5FF290 (thiscall: unit, index; ret 4) stops the looks of the spell
    // cached for that slot and clears the cache; neither the removal nor
    // 0x5FF350 calls it, so it goes first (the add calls it itself).
    AuraStopVisual(unit, index);
    uint32_t old = *aura;
    *aura = spell;
    if (old && old != spell) {
        AuraRemoved(unit, index, old);
    }
    if (spell) {
        AuraAdded(unit, index, spell);
        AuraVisual(unit, index);
    }
    return 0;
}
// DmorphHelper_GetLooks() -> looks made since the start, KB they took, the last look that isn't in the game's files (0 none).
static int GAME_FASTCALL Script_GetLooks(void *L) {
    LuaPushNumber(L, g_lookMade);
    LuaPushNumber(L, g_lookBytes / 1024);
    LuaPushNumber(L, g_lookMissing);
    return 3;
}
static int GAME_FASTCALL Script_GetAura(void *L) {
    void *unit = PlayerArg(L, 1, "Usage: DmorphHelper_GetAura(unit, index 0-47)");
    uint32_t index = NumberArg(L, 2, 0, 47, "Usage: DmorphHelper_GetAura(unit, index 0-47)");
    LuaPushNumber(L, unit ? Fields(unit)[UNIT_FIELD_AURA + index] : 0);
    return 1;
}

// Weather. The server sends it (SMSG_WEATHER: type, intensity, sound) and the
// handler hands it to the world's weather object, CWeather::SetWeather
// (0x67BAF0: type 0 clear, 1 rain, 2 snow, 3 sandstorm; intensity 0-1; then
// whether to blend into it), and plays the weather's sound loop (0x4586B0).
// A weather picked here replaces what the server sends while it's on, also
// on entering another zone; what the server sent is kept for when it's off.
// Only on your screen.
typedef void(GAME_THISCALL *SetWeather_t)(void *weather, uint32_t type, float intensity, uint32_t blend);
typedef void(GAME_FASTCALL *WeatherSound_t)(uint32_t sound);
static SetWeather_t SetWeather_o = NULL;
static WeatherSound_t WeatherSound_o = NULL;
static BOOL g_weatherOn = FALSE;
static uint32_t g_weatherType = 0, g_serverWeatherType = 0, g_serverWeatherSound = 0;
static float g_weatherIntensity = 0, g_serverWeatherIntensity = 0;

static void *WeatherObject(void) {
    return *(void **)WEATHER_OBJECT;
}

// The server's sounds for each weather: light below 40%, heavy from 70%.
static uint32_t WeatherSound(uint32_t type, float intensity) {
    static const uint32_t sounds[4][3] = {
        { 0, 0, 0 }, { 8533, 8534, 8535 }, { 8536, 8537, 8538 }, { 8556, 8557, 8558 },
    };
    return sounds[type][intensity < 0.4f ? 0 : intensity < 0.7f ? 1 : 2];
}

static void GAME_FASTCALL SetWeather_h(void *weather, void *edx, uint32_t type, float intensity, uint32_t blend) {
    (void)edx;
    if (__builtin_return_address(0) == (void *)RET_WEATHER_PACKET_SET) {
        g_serverWeatherType = type;
        g_serverWeatherIntensity = intensity;
        if (g_weatherOn) {
            type = g_weatherType;
            intensity = g_weatherIntensity;
        }
    }
    SetWeather_o(weather, type, intensity, blend);
}

static void GAME_FASTCALL WeatherSound_h(uint32_t sound) {
    if (__builtin_return_address(0) == (void *)RET_WEATHER_PACKET_SOUND) {
        g_serverWeatherSound = sound;
        if (g_weatherOn) {
            sound = WeatherSound(g_weatherType, g_weatherIntensity);
        }
    }
    WeatherSound_o(sound);
}

static const char *SET_WEATHER_USAGE = "Usage: DmorphHelper_SetWeather(type 0-3, intensity 0-1)";

static BOOL WeatherReady(void *L) {
    if (!SetWeather_o || !WeatherSound_o) {
        LuaError(L, "DmorphHelper couldn't hook the game's weather.");
        return FALSE;
    }
    if (!WeatherObject()) {
        LuaError(L, "There's no weather outside the world.");
        return FALSE;
    }
    return TRUE;
}

// Your weather, until DmorphHelper_ClearWeather.
static int GAME_FASTCALL Script_SetWeather(void *L) {
    uint32_t type = NumberArg(L, 1, 0, 3, SET_WEATHER_USAGE);
    if (!LuaIsNumber(L, 2)) {
        LuaError(L, SET_WEATHER_USAGE);
        return 0;
    }
    double v = LuaToNumber(L, 2);
    if (!(v >= 0 && v <= 1)) {
        LuaError(L, SET_WEATHER_USAGE);
        return 0;
    }
    if (!WeatherReady(L)) {
        return 0;
    }
    g_weatherOn = TRUE;
    g_weatherType = type;
    g_weatherIntensity = (float)v;
    SetWeather_o(WeatherObject(), type, (float)v, 0);
    WeatherSound_o(WeatherSound(type, (float)v));
    return 0;
}

// The server's weather again.
static int GAME_FASTCALL Script_ClearWeather(void *L) {
    if (!WeatherReady(L)) {
        return 0;
    }
    g_weatherOn = FALSE;
    SetWeather_o(WeatherObject(), g_serverWeatherType, g_serverWeatherIntensity, 0);
    WeatherSound_o(g_serverWeatherSound);
    return 0;
}

// type, intensity, whether it's yours (1) or the server's (0), and the
// server's type and intensity.
static int GAME_FASTCALL Script_GetWeather(void *L) {
    LuaPushNumber(L, g_weatherOn ? g_weatherType : g_serverWeatherType);
    LuaPushNumber(L, g_weatherOn ? g_weatherIntensity : g_serverWeatherIntensity);
    LuaPushNumber(L, g_weatherOn ? 1 : 0);
    LuaPushNumber(L, g_serverWeatherType);
    LuaPushNumber(L, g_serverWeatherIntensity);
    return 5;
}

// Time of day. The world is lit, and the sky, sun and moon drawn, by the
// game clock. A picked time replaces the clock for those only: the clock
// itself (GetGameTime, the minimap) and the server keep the real time.
typedef uint32_t(GAME_THISCALL *GameTimeMinutes_t)(void *clock);
typedef float(GAME_THISCALL *GameTimeProgress_t)(void *clock);
static GameTimeMinutes_t GameTimeMinutes_o = NULL;
static GameTimeProgress_t GameTimeProgress_o = NULL;
static BOOL g_timeOn = FALSE;
static uint32_t g_timeMinutes = 0;

static uint32_t GAME_THISCALL GameTimeMinutes_h(void *clock) {
    void *from = __builtin_return_address(0);
    if (g_timeOn && (from == (void *)RET_WORLD_LIGHT_MINUTES || from == (void *)RET_WORLD_SKY_MINUTES)) {
        return g_timeMinutes;
    }
    return GameTimeMinutes_o(clock);
}

static float GAME_THISCALL GameTimeProgress_h(void *clock) {
    if (g_timeOn && __builtin_return_address(0) == (void *)RET_WORLD_LIGHT_PROGRESS) {
        return g_timeMinutes / 1440.0f;
    }
    return GameTimeProgress_o(clock);
}

static const char *SET_TIME_USAGE = "Usage: DmorphHelper_SetTime(minutes 0-1439, or -1 for the real time)";

// The time of day the world is drawn at, in minutes after midnight; -1 for
// the real time.
static int GAME_FASTCALL Script_SetTime(void *L) {
    if (!LuaIsNumber(L, 1)) {
        LuaError(L, SET_TIME_USAGE);
        return 0;
    }
    double v = LuaToNumber(L, 1);
    if (!(v == -1 || (v >= 0 && v < 1440))) {
        LuaError(L, SET_TIME_USAGE);
        return 0;
    }
    if (!GameTimeMinutes_o || !GameTimeProgress_o) {
        LuaError(L, "DmorphHelper couldn't hook the game's clock.");
        return 0;
    }
    g_timeOn = v >= 0;
    g_timeMinutes = g_timeOn ? (uint32_t)v : 0;
    return 0;
}

// minutes the world is drawn at, whether that's yours (1) or the real
// time (0), and the real minutes.
static int GAME_FASTCALL Script_GetTime(void *L) {
    uint32_t real = GameTimeMinutes_o ? GameTimeMinutes_o((void *)GAME_CLOCK) : 0;
    LuaPushNumber(L, g_timeOn ? g_timeMinutes : real);
    LuaPushNumber(L, g_timeOn ? 1 : 0);
    LuaPushNumber(L, real);
    return 3;
}

// Virtual items. The game shows a worn item by asking its item cache for the
// item's record (display ID, inventory type, sheath, ...); the server fills
// the cache. A virtual item is an item ID the server doesn't have, answered
// here with a copy of a real item's record (same kind of weapon, so it's held
// and sheathed the same) whose display ID is a model ported to this PC. Only
// this PC sees them, like every morph.
typedef void *(GAME_THISCALL *GetItemRecord_t)(void *cache, uint32_t id, const uint64_t *guid, void *callback,
                                               void *userData, uint32_t askServer);
static GetItemRecord_t GetItemRecord_o = NULL;
#define MAX_VIRTUAL_ITEMS 131072 // v55: the lists start empty and double when full (3.5 MB for everybody before)
typedef struct {
    uint32_t id, templateId, displayId, sheath; // displayId / sheath 0: the template's
    uint8_t *record;                      // our copy, made when the game first asks; kept
} VirtualItem;
static VirtualItem *g_virtual = NULL;
static int g_virtualCount = 0, g_virtualRoom = 0; // room: a power of two
static uint32_t g_virtualMin = 0xFFFFFFFF, g_virtualMax = 0; // quick test before looking up
static uint32_t *g_virtualHash = NULL;                       // twice the room; item index + 1, 0 = empty
#define VIRTUAL_HASH(id) (((id) * 2654435761u) & ((uint32_t)g_virtualRoom * 2 - 1))
#define VIRTUAL_NEXT(h) (((h) + 1) & ((uint32_t)g_virtualRoom * 2 - 1))

static VirtualItem *FindVirtual(uint32_t id) {
    if (!g_virtualRoom) {
        return NULL;
    }
    for (uint32_t h = VIRTUAL_HASH(id);; h = VIRTUAL_NEXT(h)) {
        uint32_t slot = g_virtualHash[h];
        if (slot == 0) {
            return NULL;
        }
        if (g_virtual[slot - 1].id == id) {
            return &g_virtual[slot - 1];
        }
    }
}

// Makes room for more. Only the game thread adds or looks up items, and nobody keeps a VirtualItem pointer.
static BOOL VirtualGrow(void) {
    int room = g_virtualRoom ? g_virtualRoom * 2 : 4096;
    if (room > MAX_VIRTUAL_ITEMS) {
        return FALSE;
    }
    VirtualItem *items = (VirtualItem *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, (size_t)room * sizeof(VirtualItem));
    uint32_t *hash = (uint32_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, (size_t)room * 2 * sizeof(uint32_t));
    if (!items || !hash) {
        HeapFree(GetProcessHeap(), 0, items);
        HeapFree(GetProcessHeap(), 0, hash);
        return FALSE;
    }
    if (g_virtual) {
        memcpy(items, g_virtual, (size_t)g_virtualCount * sizeof(VirtualItem));
        HeapFree(GetProcessHeap(), 0, g_virtual);
        HeapFree(GetProcessHeap(), 0, g_virtualHash);
    }
    g_virtual = items;
    g_virtualHash = hash;
    g_virtualRoom = room;
    for (int i = 0; i < g_virtualCount; i++) {
        uint32_t h = VIRTUAL_HASH(items[i].id);
        while (hash[h] != 0) {
            h = VIRTUAL_NEXT(h);
        }
        hash[h] = (uint32_t)i + 1;
    }
    return TRUE;
}
static VirtualItem *AddVirtual(uint32_t id) {
    if (g_virtualCount >= g_virtualRoom && !VirtualGrow()) {
        return NULL;
    }
    uint32_t h = VIRTUAL_HASH(id);
    while (g_virtualHash[h] != 0) {
        h = VIRTUAL_NEXT(h);
    }
    VirtualItem *v = &g_virtual[g_virtualCount];
    v->id = id;
    g_virtualHash[h] = (uint32_t)(++g_virtualCount);
    if (id < g_virtualMin) g_virtualMin = id;
    if (id > g_virtualMax) g_virtualMax = id;
    return v;
}

// The cache calls a waiting lookup's callback as fastcall (id in ecx, guid
// in edx, then userData and success on the stack, callee pops) - read from
// the dispatch sites at 0x55BD2A / 0x55BEA8 / 0x55BF39.
typedef void(GAME_FASTCALL *ItemCallback_t)(uint32_t id, const uint64_t *guid, void *userData, uint32_t success);
typedef struct VirtualWait {
    struct VirtualWait *next;
    uint32_t virtualId;
    ItemCallback_t callback;
    void *userData;
} VirtualWait;
static VirtualWait *g_virtualWaits = NULL; // the questions that wait for an answer, each one once
static void VirtualWaitDone(VirtualWait *w) {
    for (VirtualWait **at = &g_virtualWaits; *at; at = &(*at)->next) {
        if (*at == w) {
            *at = w->next;
            break;
        }
    }
    HeapFree(GetProcessHeap(), 0, w);
}

static void GAME_FASTCALL VirtualArrived(uint32_t id, const uint64_t *guid, void *userData, uint32_t success) {
    (void)id;
    VirtualWait *w = (VirtualWait *)userData;
    if (!w) {
        return;
    }
    ItemCallback_t cb = w->callback;
    void *ud = w->userData;
    uint32_t vid = w->virtualId;
    VirtualWaitDone(w);
    if (cb) {
        cb(vid, guid, ud, success);
    }
}

static void *GAME_FASTCALL GetItemRecord_h(void *cache, void *edx, uint32_t id, const uint64_t *guid, void *callback,
                                           void *userData, uint32_t askServer) {
    (void)edx;
    VirtualItem *v = id >= g_virtualMin && id <= g_virtualMax ? FindVirtual(id) : NULL;
    if (!v) {
        return GetItemRecord_o(cache, id, guid, callback, userData, askServer);
    }
    // The template's record, nearly always there already (v55: asked without a
    // callback first, that takes no memory). The game only asks the server for an
    // uncached record when a callback is given, so then pass ours: it tells the
    // caller (if it gave a callback) under the virtual ID once it arrives.
    uint8_t *t = (uint8_t *)GetItemRecord_o(cache, v->templateId, guid, NULL, NULL, 0);
    if (!t && askServer) { // the same question again: the game doesn't keep it twice either (0x55BBBD)
        for (VirtualWait *k = g_virtualWaits; k; k = k->next) {
            if (k->virtualId == id && k->callback == (ItemCallback_t)callback && k->userData == userData) {
                return NULL;
            }
        }
    }
    VirtualWait *w = t ? NULL : (VirtualWait *)HeapAlloc(GetProcessHeap(), 0, sizeof(VirtualWait));
    if (w) {
        w->next = g_virtualWaits;
        g_virtualWaits = w;
        w->virtualId = id;
        w->callback = (ItemCallback_t)callback;
        w->userData = userData;
        t = (uint8_t *)GetItemRecord_o(cache, v->templateId, guid, (void *)&VirtualArrived, w, askServer);
        if (t) {
            VirtualWaitDone(w); // there after all: the callback isn't kept
        }
    }
    if (!t) {
        return NULL;
    }
    if (!v->record) {
        v->record = (uint8_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, ITEM_STATS_SIZE + 12);
        if (!v->record) {
            return NULL;
        }
    }
    memcpy(v->record, t, ITEM_STATS_SIZE);
    if (v->displayId) {
        memcpy(v->record + ITEM_STATS_DISPLAY_ID, &v->displayId, 4);
    }
    if (v->sheath) {
        memcpy(v->record + ITEM_STATS_SHEATH, &v->sheath, 4);
    }
    return v->record;
}

static const char *VIRTUAL_USAGE = "Usage: DmorphHelper_SetVirtualItem(itemID, templateItemID, displayID[, sheath])";

// Registers (or changes) a virtual item.
static int GAME_FASTCALL Script_SetVirtualItem(void *L) {
    uint32_t id = NumberArg(L, 1, 1, 2147483647.0, VIRTUAL_USAGE);
    uint32_t templateId = NumberArg(L, 2, 1, 2147483647.0, VIRTUAL_USAGE);
    uint32_t displayId = NumberArg(L, 3, 0, 2147483647.0, VIRTUAL_USAGE);
    uint32_t sheath = LuaIsNumber(L, 4) ? NumberArg(L, 4, 0, 6, VIRTUAL_USAGE) : 0;
    if (!GetItemRecord_o) {
        LuaError(L, "DmorphHelper couldn't hook the game's item cache.");
        return 0;
    }
    VirtualItem *v = FindVirtual(id);
    if (!v) {
        v = AddVirtual(id);
        if (!v) {
            LuaError(L, "DmorphHelper: too many virtual items.");
            return 0;
        }
    }
    v->templateId = templateId;
    v->displayId = displayId;
    v->sheath = sheath;
    return 0;
}

// DmorphHelper_SetVirtualItems(text) -> lines registered, their different template items ("37,25,..."). The ported pack's whole
// list at once (v55: 48,565 separate calls and as many tables before), one a line: item, display, kind, template, name
// [, slot[, quality[, sheath]]], with tabs between.
static uint32_t ListNumber(const char **s) {
    uint32_t v = 0;
    while (**s >= '0' && **s <= '9') {
        v = v * 10 + (uint32_t)(*(*s)++ - '0');
    }
    return v;
}
static int GAME_FASTCALL Script_SetVirtualItems(void *L) {
    if (!LuaIsString(L, 1)) {
        LuaError(L, "Usage: DmorphHelper_SetVirtualItems(text)");
        return 0;
    }
    if (!GetItemRecord_o) {
        LuaError(L, "DmorphHelper couldn't hook the game's item cache.");
        return 0;
    }
    enum { TEMPLATES = 4096 }; // about 300 different ones
    uint32_t *seen = (uint32_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, TEMPLATES * 4 + TEMPLATES * 12);
    if (!seen) {
        return 0;
    }
    char *names = (char *)(seen + TEMPLATES);
    uint32_t used = 0, lines = 0, different = 0;
    for (const char *s = LuaToString(L, 1); *s;) {
        uint32_t v[8] = { 0 }; // 4: the name
        int k = 0;
        for (;; k++) {
            if (k < 8 && k != 4) {
                v[k] = ListNumber(&s);
            }
            while (*s && *s != '\t' && *s != '\n' && *s != '\r') {
                s++;
            }
            if (*s != '\t') {
                break;
            }
            s++;
        }
        while (*s == '\n' || *s == '\r') {
            s++;
        }
        if (k < 4 || !v[0] || !v[3]) {
            continue;
        }
        VirtualItem *item = FindVirtual(v[0]);
        if (!item && !(item = AddVirtual(v[0]))) {
            break; // full
        }
        item->templateId = v[3];
        item->displayId = v[1];
        item->sheath = v[7] <= 6 ? v[7] : 0;
        lines++;
        uint32_t h = (v[3] * 2654435761u) >> 20;
        while (seen[h] && seen[h] != v[3]) {
            h = (h + 1) & (TEMPLATES - 1);
        }
        if (!seen[h] && different < TEMPLATES / 2) {
            seen[h] = v[3];
            different++;
            used += (uint32_t)sprintf(names + used, used ? ",%u" : "%u", (unsigned)v[3]);
        }
    }
    names[used] = 0;
    LuaPushNumber(L, lines);
    LuaPushString(L, names);
    HeapFree(GetProcessHeap(), 0, seen);
    return 2;
}

// The display ID a virtual item shows, or nothing.
static int GAME_FASTCALL Script_GetVirtualItem(void *L) {
    VirtualItem *v = FindVirtual(NumberArg(L, 1, 1, 2147483647.0, "Usage: DmorphHelper_GetVirtualItem(itemID)"));
    if (!v) {
        return 0;
    }
    LuaPushNumber(L, v->templateId);
    LuaPushNumber(L, v->displayId);
    LuaPushNumber(L, v->sheath);
    return 3;
}

// Rider poses (v14). Some mounts in later expansions change their rider's pose
// (the spell's aura kit loops an animation on the rider, SpellVisualAnim): on
// the mage discs, boards, kites and flying carpets the rider stands crouched
// (StealthStand, 120), on a few they sit on it (SitGround, 97). 1.12 always
// uses the riding pose (Mount, 91), set in two places: right after the rider's
// model is attached to the mount's (0x607B40, push 0x5B before the call to the
// model's set-animation function 0x7121A0) and every time the unit's
// animation is picked while it has a mount model (0x5FE809, mov eax,0x5B in
// the animation picker 0x5FE2F0; the unit is in ebx). Both are patched to ask
// RiderAnim for the mount display the unit shows (UNIT_FIELD_MOUNTDISPLAYID,
// which holds a mount skin too). The addon says which displays get which pose.
#define UNIT_FIELD_MOUNTDISPLAYID 0x85
#define ANIM_MOUNT 91
#define ANIM_HIGHEST 225 // AnimationData's contiguous IDs (0-225) on this client
#define RIDER_PICK_AT 0x5FE809
#define RIDER_MOUNT_AT 0x607B3C
#define MAX_POSES 4096
#define POSE_HASH_SIZE 8192 // a power of two, twice the most poses
static uint32_t g_poseDisplay[POSE_HASH_SIZE]; // 0 = empty
static uint16_t g_poseAnim[POSE_HASH_SIZE];    // 0 after a pose is removed: the riding pose
static int g_poseCount = 0;
static BOOL g_posesPatched = FALSE;

static int PoseSlot(uint32_t display) {
    for (uint32_t h = (display * 2654435761u) & (POSE_HASH_SIZE - 1);; h = (h + 1) & (POSE_HASH_SIZE - 1)) {
        if (g_poseDisplay[h] == display || g_poseDisplay[h] == 0) {
            return (int)h;
        }
    }
}

// The rider's animation on a unit's mount (called from the patched code).
__attribute__((used)) static uint32_t RiderAnim(void *unit) __asm__("DmorphHelper_RiderAnim");
static uint32_t RiderAnim(void *unit) {
    if (g_poseCount == 0 || !unit) {
        return ANIM_MOUNT;
    }
    uint32_t *f = Fields(unit);
    uint32_t display = f ? f[UNIT_FIELD_MOUNTDISPLAYID] : 0;
    if (display == 0) {
        return ANIM_MOUNT;
    }
    int h = PoseSlot(display);
    return g_poseDisplay[h] == display && g_poseAnim[h] ? g_poseAnim[h] : ANIM_MOUNT;
}

// At 0x5FE809 (mov eax,0x5B; 5 bytes): eax = the rider's animation for ebx.
__attribute__((naked)) static void RiderPickStub(void) {
    __asm__ volatile(
        "push %ecx\n\t"
        "push %edx\n\t"
        "push %ebx\n\t"
        "call DmorphHelper_RiderAnim\n\t"
        "add $4, %esp\n\t"
        "pop %edx\n\t"
        "pop %ecx\n\t"
        "ret\n\t");
}

// At 0x607B3C (push 0; push -1; push 0x5B; 6 bytes, now call + nop): the same
// three arguments with the rider's animation for esi; ecx (the rider's model)
// kept, eax and edx are free there.
__attribute__((naked)) static void RiderMountStub(void) {
    __asm__ volatile(
        "pop %eax\n\t"
        "push $0\n\t"
        "push $-1\n\t"
        "push %eax\n\t"
        "push %ecx\n\t"
        "push %esi\n\t"
        "call DmorphHelper_RiderAnim\n\t"
        "add $4, %esp\n\t"
        "pop %ecx\n\t"
        "pop %edx\n\t"
        "push %eax\n\t"
        "jmp *%edx\n\t");
}

static BOOL WriteCall(uintptr_t at, const uint8_t *expected, size_t size, void *target) {
    if (memcmp((const void *)at, expected, size) != 0) {
        return FALSE;
    }
    uint8_t code[8];
    int32_t rel = (int32_t)((uintptr_t)target - (at + 5));
    code[0] = 0xE8;
    memcpy(code + 1, &rel, 4);
    for (size_t i = 5; i < size; i++) {
        code[i] = 0x90;
    }
    DWORD old;
    if (!VirtualProtect((LPVOID)at, size, PAGE_EXECUTE_READWRITE, &old)) {
        return FALSE;
    }
    memcpy((void *)at, code, size);
    VirtualProtect((LPVOID)at, size, old, &old);
    FlushInstructionCache(GetCurrentProcess(), (LPCVOID)at, size);
    return TRUE;
}

// Once, on the game's own thread (when it loads its Lua functions), so the
// code isn't running while it changes. Both or neither: the bytes must be the
// stock ones (another mod could have changed them).
static void PatchRiderPoses(void) {
    static BOOL tried = FALSE;
    if (tried) {
        return;
    }
    tried = TRUE;
    static const uint8_t pick[] = { 0xB8, 0x5B, 0x00, 0x00, 0x00 };
    static const uint8_t mount[] = { 0x6A, 0x00, 0x6A, 0xFF, 0x6A, 0x5B };
    if (memcmp((const void *)RIDER_PICK_AT, pick, sizeof pick) != 0 ||
        memcmp((const void *)RIDER_MOUNT_AT, mount, sizeof mount) != 0) {
        return;
    }
    g_posesPatched = WriteCall(RIDER_PICK_AT, pick, sizeof pick, (void *)&RiderPickStub) &&
                     WriteCall(RIDER_MOUNT_AT, mount, sizeof mount, (void *)&RiderMountStub);
}

// Shot visuals (v18, user: "THE QUIVERS SHOULD CHANGE THE ARROW LOOK YOU ARE
// USING ON YOUR BOW"). The missile of a ranged attack isn't the ammo item (the
// ammo field changed, the arrow didn't): 0x60D450 (thiscall on the shooting
// unit, edi) asks the unit for its ranged weapon's display (virtual +0xA0,
// slot 2), reads that ItemDisplayInfo row's field 10 (+0x28, a SpellVisual ID)
// at 0x60D493 and looks it up in the SpellVisual table (rows 0xC0D738, highest
// ID 0xC0D73C); the visual's missile is what flies. The 5 bytes there
// (mov eax,[eax+0x28]; test eax,eax) become a call to ShotVisualStub, which
// does the same with your picked visual when the shooter is you.
#define SHOT_VISUAL_AT 0x60D493
static uint32_t g_shotVisual = 0;     // 0: the weapon's own
static BOOL g_shotPatched = FALSE;
__attribute__((used)) static uint32_t ShotVisual(void *unit, uint32_t visual) __asm__("DmorphHelper_ShotVisual");
// v19: other DMorph users' picked missiles, by GUID (DmorphHelper_SetUnitShotVisual).
#define MAX_UNIT_SHOTS 128
static struct { uint64_t guid; uint32_t visual; } g_unitShots[MAX_UNIT_SHOTS];
static uint64_t UnitGuid(void *unit) {
    uint32_t *f = Fields(unit);
    return f ? ((uint64_t)f[1] << 32) | f[0] : 0;
}
// v20 (user, 31 Oct: crash #132 at 0x6EC817 picking "Forgiveness", visual 7615): a picked
// visual the SpellVisual table has no row for made 0x60D450 return NULL, which its caller
// reads. Only visuals with a row are used; otherwise the weapon's own.
static BOOL ShotVisualExists(uint32_t visual) {
    int32_t highest = *(int32_t *)0xC0D73C;
    void **rows = *(void ***)0xC0D738;
    return visual > 0 && (int32_t)visual <= highest && rows && rows[visual];
}
// v21 (user, 31 Oct: "the bow's draw string is looking straight ahead" with a picked
// missile): a whole spell visual brought its precast/cast kits, so the shooter played a
// spell cast instead of the bow draw. Now the shot is the weapon's own visual (kits,
// sounds) with only the picked one's missile (SpellVisual 64-byte rows: 6 has missile,
// 7 missile model, 8 path type, 9 destination attachment), as a copy put in a free row
// of the table, one per weapon visual + missile. v55: from 60000 down, not from the highest: the numbers from 65389 on
// belong to DMorph looks, which are only put in when somebody wears them (LookRows.h).
#define SHOT_ROW_SIZE 64
#define MAX_SHOT_MIXES 64
#define SHOT_FREE_BELOW 60000
static struct { uint32_t base, picked, id; } g_shotMixes[MAX_SHOT_MIXES];
static uint32_t ShotMix(uint32_t base, uint32_t picked) {
    if (!ShotVisualExists(base)) {
        base = 5;   // the stock bow shot
        if (!ShotVisualExists(base)) {
            return picked;
        }
    }
    for (int i = 0; i < MAX_SHOT_MIXES; i++) {
        if (g_shotMixes[i].id && g_shotMixes[i].base == base && g_shotMixes[i].picked == picked) {
            return g_shotMixes[i].id;
        }
    }
    int free = -1;
    for (int i = 0; i < MAX_SHOT_MIXES && free < 0; i++) {
        if (!g_shotMixes[i].id) {
            free = i;
        }
    }
    if (free < 0) {
        return picked;
    }
    int32_t highest = *(int32_t *)0xC0D73C;
    void **rows = *(void ***)0xC0D738;
    int32_t id = highest < SHOT_FREE_BELOW ? highest : SHOT_FREE_BELOW;
    while (id > 1 && rows[id]) {
        id--;
    }
    if (id <= 1) {
        return picked;
    }
    uint32_t *row = (uint32_t *)HeapAlloc(GetProcessHeap(), 0, SHOT_ROW_SIZE);
    if (!row) {
        return picked;
    }
    memcpy(row, rows[base], SHOT_ROW_SIZE);
    const uint32_t *from = (const uint32_t *)rows[picked];
    row[0] = (uint32_t)id;
    for (int f = 6; f <= 9; f++) {
        row[f] = from[f];
    }
    rows[id] = row;
    g_shotMixes[free].base = base;
    g_shotMixes[free].picked = picked;
    g_shotMixes[free].id = (uint32_t)id;
    return (uint32_t)id;
}
static uint32_t ShotVisual(void *unit, uint32_t visual) {
    if (!unit) {
        return visual;
    }
    uint32_t picked = 0;
    if (unit == Me()) {
        picked = g_shotVisual;
    } else {
        uint64_t guid = UnitGuid(unit);
        for (int i = 0; guid && i < MAX_UNIT_SHOTS; i++) {
            if (g_unitShots[i].guid == guid) {
                picked = g_unitShots[i].visual;
                break;
            }
        }
    }
    if (!picked || !ShotVisualExists(picked) || !((const uint32_t *)(*(void ***)0xC0D738)[picked])[6]) {
        return visual;
    }
    return ShotMix(visual, picked);
}
// eax = the display row; edi = the shooting unit. ecx and edx kept; the flags of
// "test eax,eax" set last, for the je/jl after the call.
__attribute__((naked)) static void ShotVisualStub(void) {
    __asm__ volatile(
        "mov 0x28(%eax), %eax\n\t"
        "push %ecx\n\t"
        "push %edx\n\t"
        "push %eax\n\t"
        "push %edi\n\t"
        "call DmorphHelper_ShotVisual\n\t"
        "add $8, %esp\n\t"
        "pop %edx\n\t"
        "pop %ecx\n\t"
        "test %eax, %eax\n\t"
        "ret\n\t");
}
static void PatchShotVisual(void) {
    static BOOL tried = FALSE;
    if (tried) {
        return;
    }
    tried = TRUE;
    static const uint8_t stock[] = { 0x8B, 0x40, 0x28, 0x85, 0xC0 };
    g_shotPatched = WriteCall(SHOT_VISUAL_AT, stock, sizeof stock, (void *)&ShotVisualStub);
}
// v45 Camera shakes (17 Dec 2026, user: "build the camera shakes"). 1.12 already shakes the camera for a few spells:
// callers do `camera = 0x4818F0()` (the world frame [0xB4B2BC] +0x65B8) then 0x511D40 (thiscall camera; shake ID,
// float *source; ret 8), which looks the ID up in CameraShakes.dbc (0xC0DFC8) and hands the row to 0x511C60
// (thiscall camera; source, type, direction, amplitude / 36, frequency, duration, phase, coefficient; ret 0x20). That
// queues it on the camera's list (+0x25C, source kept at entry +0x24); the camera fades it with the distance to the
// source (0x5116E0). Here MoP 5.4.8's 162 shakes in 61 sets (one shake per axis; CameraShakes.h from wowport
// wotlkshakes) go straight into 0x511C60, so the game's DBC is untouched.
#include "CameraShakes.h"
#define CAMERA_WORLD 0xB4B2BC
#define CAMERA_SHAKE_ADD 0x511C60
typedef void (GAME_THISCALL *ShakeAddFn)(void *camera, const float *source, int type, int direction, float amplitude,
                                          float frequency, float duration, float phase, float coefficient);
static uint32_t g_shakesPlayed = 0, g_shakesOff = 0;
static void *ActiveCamera(void) {
    void **world = (void **)CAMERA_WORLD;
    if (IsBadReadPtr(world, 4) || !*world || IsBadReadPtr((char *)*world + 0x65B8, 4)) {
        return NULL;
    }
    void *camera = *(void **)((char *)*world + 0x65B8);
    return camera && !IsBadReadPtr(camera, 0x264) ? camera : NULL;
}
static const MopShakeSet *FindShakeSet(uint32_t id) {
    for (int i = 0; i < MOP_SHAKE_SET_COUNT; i++) {
        if (MOP_SHAKE_SETS[i].id == id) {
            return &MOP_SHAKE_SETS[i];
        }
    }
    return NULL;
}
static const MopShake *FindShake(uint32_t id) {
    for (int i = 0; i < MOP_SHAKE_COUNT; i++) {
        if (MOP_SHAKES[i].id == id) {
            return &MOP_SHAKES[i];
        }
    }
    return NULL;
}
// Plays shake set `id` (strength and length as factors), from `at` (NULL = the camera itself: full strength).
static int PlayShakeSet(uint32_t id, float strength, float length, const float *at) {
    const MopShakeSet *set = FindShakeSet(id);
    void *camera = g_shakesOff ? NULL : ActiveCamera();
    if (!set || !camera) {
        return 0;
    }
    float source[3];
    memcpy(source, at ? at : (const float *)((char *)camera + 0x8), sizeof source);
    int played = 0;
    for (int k = 0; k < 3; k++) {
        const MopShake *s = set->s[k] ? FindShake(set->s[k]) : NULL;
        if (!s) {
            continue;
        }
        ((ShakeAddFn)CAMERA_SHAKE_ADD)(camera, source, s->type, s->dir, s->amp * strength / 36.0f, s->freq, s->dur * length,
                                       s->phase, s->coef);
        played++;
    }
    g_shakesPlayed += played ? 1 : 0;
    return played;
}
// DmorphHelper_CameraShake(set [, strength 0-5 [, length 0.1-5]]) -> shakes started (0: no such set / no camera)
// DmorphHelper_CameraShake()                                     -> sets known, sets played so far
// DmorphHelper_CameraShake("info", i)                            -> set ID, biggest amplitude, longest duration (i = 1..count)
// DmorphHelper_CameraShake("on" | "off")                         -> 1/0: all of DMorph's shakes (impacts too) on or off
static int GAME_FASTCALL Script_CameraShake(void *L) {
    if (!LuaIsNumber(L, 1) && LuaIsString(L, 1) && (LuaToString(L, 1)[0] == 'o')) {
        g_shakesOff = LuaToString(L, 1)[1] != 'n';
        LuaPushNumber(L, g_shakesOff ? 0 : 1);
        return 1;
    }
    if (!LuaIsNumber(L, 1) && LuaIsString(L, 1)) {
        uint32_t i = NumberArg(L, 2, 1, MOP_SHAKE_SET_COUNT, "Usage: DmorphHelper_CameraShake(\"info\", index)");
        const MopShakeSet *set = &MOP_SHAKE_SETS[i - 1];
        float amp = 0, dur = 0;
        for (int k = 0; k < 3; k++) {
            const MopShake *s = set->s[k] ? FindShake(set->s[k]) : NULL;
            if (s) {
                amp = s->amp > amp ? s->amp : amp;
                dur = s->dur > dur ? s->dur : dur;
            }
        }
        LuaPushNumber(L, set->id);
        LuaPushNumber(L, amp);
        LuaPushNumber(L, dur);
        return 3;
    }
    if (!LuaIsNumber(L, 1)) {
        LuaPushNumber(L, MOP_SHAKE_SET_COUNT);
        LuaPushNumber(L, g_shakesPlayed);
        return 2;
    }
    uint32_t id = NumberArg(L, 1, 1, 65535, "Usage: DmorphHelper_CameraShake(set [, strength [, length]])");
    float strength = LuaIsNumber(L, 2) ? (float)LuaToNumber(L, 2) : 1.0f;
    float length = LuaIsNumber(L, 3) ? (float)LuaToNumber(L, 3) : 1.0f;
    strength = strength < 0 ? 0 : strength > 5 ? 5 : strength;
    length = length < 0.1f ? 0.1f : length > 5 ? 5 : length;
    LuaPushNumber(L, strength > 0 ? PlayShakeSet(id, strength, length, NULL) : 0);
    return 1;
}

// v41 Missile impacts (16 Dec 2026, user: "no sound or splash still" for RagsRumBottle). When a missile lands,
// 0x61E1xx (esi = the missile: +0 its model, +0x18 the spell ID) takes the SPELL's own visual (0x6EC1E0 at 0x61E240)
// and hands it to 0x61D870, which plays its impact kit (+0x0C) on the target. The shooter's weapon visual (merged in
// at the cast by 0x60D450) is never asked, so a weapon's impact never plays. Here, a missile whose model file is one
// of ours gets that weapon's own SpellVisual row instead (its impact kit; the rest 0x61D870 doesn't read).
#define MISSILE_IMPACT_AT 0x61E240
// v45: and a camera shake set (CameraShakes.h, strength x2) from where it lands: the game fades it with distance.
static const struct { const char *file; uint32_t visual, shake; } MISSILE_IMPACTS[] = {
    { "staceysrum_missile", 990960, 131 },   // RagsRumBottle: glass, rum splash, puddle, drips, bottle smash sound, a thud
};
static BOOL g_impactPatched = FALSE;
__attribute__((used)) static void *MissileVisual(void *spell, void *missile) __asm__("DmorphHelper_MissileVisual");
__attribute__((used)) static void *MissileVisual(void *spell, void *missile) {
    void *visual = ((void *(__fastcall *)(void *, void *))0x6EC1E0)(spell, NULL);
    void *model = missile && !IsBadReadPtr(missile, 4) ? *(void **)missile : NULL;
    const char *shared = model && !IsBadReadPtr((char *)model + 0x30, 4) ? *(const char **)((char *)model + 0x30) : NULL;
    if (!shared || IsBadReadPtr(shared + 0x20, 0x104)) {
        return visual;
    }
    const char *name = shared + 0x20;
    for (size_t i = 0; i < sizeof MISSILE_IMPACTS / sizeof MISSILE_IMPACTS[0]; i++) {
        size_t n = strlen(MISSILE_IMPACTS[i].file);
        for (const char *p = name; *p && p < name + 0x104 - n; p++) {
            if (_strnicmp(p, MISSILE_IMPACTS[i].file, n) == 0) {
                uint32_t id = MISSILE_IMPACTS[i].visual;
                if (MISSILE_IMPACTS[i].shake && !IsBadReadPtr((char *)missile + 0x2C, 12)) {
                    PlayShakeSet(MISSILE_IMPACTS[i].shake, 2.0f, 1.0f, (const float *)((char *)missile + 0x2C));
                }
                return ShotVisualExists(id) ? (*(void ***)0xC0D738)[id] : visual;
            }
        }
    }
    return visual;
}
// call 0x6EC1E0 (ecx = spell) -> call here: same registers in, eax out; esi is the missile.
__attribute__((naked)) static void MissileVisualStub(void) {
    __asm__ volatile(
        "push %edx\n\t"
        "push %esi\n\t"
        "push %ecx\n\t"
        "call DmorphHelper_MissileVisual\n\t"
        "add $8, %esp\n\t"
        "pop %edx\n\t"
        "ret\n\t");
}
static void PatchMissileImpact(void) {
    static BOOL tried = FALSE;
    if (tried) {
        return;
    }
    tried = TRUE;
    int32_t rel = 0x6EC1E0 - (MISSILE_IMPACT_AT + 5);
    uint8_t stock[5] = { 0xE8 };
    memcpy(stock + 1, &rel, 4);
    g_impactPatched = WriteCall(MISSILE_IMPACT_AT, stock, sizeof stock, (void *)&MissileVisualStub);
}

// v43 Missile motions (17 Dec 2026, user: everything from WotLK that makes DMorph better). 1.12 flies every
// missile in a straight line; WotLK runs a little Lua script per missile (SpellMissileMotion, MoP 5.4.8: 538 of them since v46:
// arcs, spirals, boomerangs, Illidan's glaives). Here those scripts run (MotionScript.h, all but 4 broken in Blizzard's own data, + DMorph's own
// in DmorphMotions.h) for missiles whose MODEL FILE contains a text DMorph names; every other missile is untouched.
// Found by disassembling WoW.exe (build 5875); the missile (C3 layout, 0x88 bytes):
//   +0x00 model, +0x08 caster GUID, +0x10 target GUID, +0x18 spell ID, +0x1C speed (yd/s),
//   +0x20 position now, +0x2C where it lands, +0x38 flags, +0x48 path type, +0x84 next in its list.
// 0x61CEB0 (thiscall missile, float start[3]; ret 4) launches it: start -> +0x20, onto the flying list
//   0xC4DE28, then 0x61D230 (aim at the target) and the first 0x61E2A0 with dt 0.
// 0x61E2A0 (thiscall missile, float dt, int; ret 8), every frame from 0x61CE00 for each missile in 0xC4DE28:
//   aims (0x61D230 unless flag 8), lands if |+0x2C - +0x20| <= dt * speed (0x61E1D0, the v41 impact),
//   else steps +0x20 towards it and builds the model's 4x4 matrix on its stack: row 0 = the way it flies,
//   row 1 = (-y, x, 0) normalised (its left), row 2 = row 0 x row 1 (up), row 3 = position; then at 0x61E650
//   `call 0x710620` (thiscall model, matrix; copies 16 floats to model+0xBC) puts it on the model. The trail and
//   sound after it read the same matrix.
// So: the offset and turn go on that matrix at 0x61E650 (the flight itself stays straight, landing on time,
// exactly as WotLK's trans* are drawn offsets); speedScalar scales dt; a return motion turns the missile round
// where it would land (target GUID := caster GUID, so 0x61D230 aims it at the thrower) and lands on you.
// (1.12's own return, flag 0x80 / path type 11 at 0x61E17B, only runs for ground-aimed missiles.)
#include "MotionScript.h"
#include "MissileMotions.h"
#include "DmorphMotions.h"
#define FUN_MISSILE_LAUNCH 0x61CEB0
#define FUN_MISSILE_UPDATE 0x61E2A0
#define MISSILE_MATRIX_AT 0x61E650
#define FUN_MODEL_SET_MATRIX 0x710620
#define WOTLK_MOTION_COUNT ((int)(sizeof WOTLK_MOTIONS / sizeof WOTLK_MOTIONS[0]))
#define MOTION_TOTAL ((int)(sizeof WOTLK_MOTIONS / sizeof WOTLK_MOTIONS[0] + sizeof DMORPH_MOTIONS / sizeof DMORPH_MOTIONS[0]))
#define MOTION_RULES 24
#define MISSILE_STATES 64
typedef int(GAME_THISCALL *MissileLaunch_t)(void *missile, const float *start);
typedef int(GAME_THISCALL *MissileUpdate_t)(void *missile, float dt, int flag);
static MissileLaunch_t MissileLaunch_o;
static MissileUpdate_t MissileUpdate_o;
static int g_motionHooks;            // 1 launch, 2 update, 4 matrix: 7 = working
static MotionProgram *g_motionProgs[sizeof WOTLK_MOTIONS / sizeof WOTLK_MOTIONS[0] + sizeof DMORPH_MOTIONS / sizeof DMORPH_MOTIONS[0]];
static int8_t g_motionReady[sizeof WOTLK_MOTIONS / sizeof WOTLK_MOTIONS[0] + sizeof DMORPH_MOTIONS / sizeof DMORPH_MOTIONS[0]];
static struct { char text[64]; int motion, back; } g_motionRules[MOTION_RULES]; // motion/back: table index, -1 none
static int g_motionRuleCount;
typedef struct {
    void *missile;
    int motion, back, phase;
    DWORD launchMs, seenMs;
    float fire[3], startDist, flightTime, rand[3], speedScale;
} MissileState;
static MissileState g_missiles[MISSILE_STATES];
static int g_missilesInUse;
static uint32_t g_motionMoved, g_motionTurned, g_motionRandom = 0x2545F491;

static const MotionRow *MotionAt(int i) {
    return i < WOTLK_MOTION_COUNT ? &WOTLK_MOTIONS[i] : &DMORPH_MOTIONS[i - WOTLK_MOTION_COUNT];
}
static int MotionIndex(uint32_t id) {
    for (int i = 0; i < MOTION_TOTAL; i++) {
        if (MotionAt(i)->id == id) {
            return i;
        }
    }
    return -1;
}
// Compiled on first use; NULL if the script is one the runner leaves out (4 of MoP's 538 are broken in its own data).
static const MotionProgram *MotionProgramAt(int i) {
    if (i < 0 || i >= MOTION_TOTAL) {
        return NULL;
    }
    if (!g_motionReady[i]) {
        MotionProgram *p = (MotionProgram *)calloc(1, sizeof *p);
        g_motionReady[i] = -1;
        if (p && MotionCompile(p, MotionAt(i)->script)) {
            g_motionProgs[i] = p;
            g_motionReady[i] = 1;
        } else {
            free(p);
        }
    }
    return g_motionReady[i] == 1 ? g_motionProgs[i] : NULL;
}

// The missile model's file name (as MissileVisual reads it), or NULL.
static const char *MissileModelName(void *missile) {
    void *model = missile && !IsBadReadPtr(missile, 4) ? *(void **)missile : NULL;
    const char *shared = model && !IsBadReadPtr((char *)model + 0x30, 4) ? *(const char **)((char *)model + 0x30) : NULL;
    return shared && !IsBadReadPtr(shared + 0x20, 0x104) ? shared + 0x20 : NULL;
}
static BOOL NameHas(const char *name, size_t max, const char *text) {
    size_t n = strlen(text);
    for (const char *p = name; *p && p + n <= name + max; p++) {
        if (_strnicmp(p, text, n) == 0) {
            return TRUE;
        }
    }
    return FALSE;
}
static int MotionRuleFor(void *missile) {
    const char *name = g_motionRuleCount ? MissileModelName(missile) : NULL;
    for (int i = 0; name && i < g_motionRuleCount; i++) {
        if (NameHas(name, 0x104, g_motionRules[i].text)) {
            return i;
        }
    }
    return -1;
}
static MissileState *FindMissile(void *missile) {
    for (int i = 0; g_missilesInUse && i < MISSILE_STATES; i++) {
        if (g_missiles[i].missile == missile) {
            return &g_missiles[i];
        }
    }
    return NULL;
}
static float MotionRandom(void) {
    g_motionRandom = g_motionRandom * 1664525u + 1013904223u;
    return (float)((g_motionRandom >> 8) & 0xFFFF) / 65535.0f;
}

static void MissileLaunched(void *missile, const float *start) {
    MissileState *s = FindMissile(missile);
    int rule = MotionRuleFor(missile);
    if (rule < 0 || !start || IsBadReadPtr(start, 12)) {
        if (s) {
            s->missile = NULL; // a reused missile that isn't ours any more
            g_missilesInUse--;
        }
        return;
    }
    DWORD now = GetTickCount();
    if (!s) {
        // a free slot, else the one seen longest ago (a missile freed without landing)
        int best = 0;
        for (int i = 0; i < MISSILE_STATES; i++) {
            if (!g_missiles[i].missile) {
                best = i;
                break;
            }
            if (now - g_missiles[i].seenMs > now - g_missiles[best].seenMs) {
                best = i;
            }
        }
        s = &g_missiles[best];
        if (!s->missile) {
            g_missilesInUse++;
        }
    }
    memset(s, 0, sizeof *s);
    s->missile = missile;
    s->motion = g_motionRules[rule].motion;
    s->back = g_motionRules[rule].back;
    s->launchMs = s->seenMs = now;
    memcpy(s->fire, start, sizeof s->fire);
    s->startDist = -1; // measured at the first matrix, once 0x61D230 has aimed it
    s->speedScale = 1;
    for (int i = 0; i < 3; i++) {
        s->rand[i] = MotionRandom();
    }
    g_motionMoved++;
}

static int GAME_THISCALL MissileLaunch_h(void *missile, const float *start) {
    if (g_motionRuleCount || g_missilesInUse) {
        MissileLaunched(missile, start);
    }
    return MissileLaunch_o(missile, start);
}

// Where it would land this frame: fly back to the thrower instead (once).
static void TurnBack(MissileState *s, char *m, float dt) {
    float speed = *(float *)(m + 0x1C);
    float *now = (float *)(m + 0x20), *land = (float *)(m + 0x2C);
    float dx = land[0] - now[0], dy = land[1] - now[1], dz = land[2] - now[2], step = dt * speed;
    uint64_t caster = *(uint64_t *)(m + 0x08), *target = (uint64_t *)(m + 0x10);
    if (speed <= 0 || dx * dx + dy * dy + dz * dz > step * step || !caster || caster == *target) {
        return;
    }
    *target = caster;              // 0x61D230 aims at the thrower from now on
    memcpy(land, s->fire, 12);     // and where it was thrown from, if it can't (flag 8)
    memcpy(s->fire, now, 12);
    s->phase = 1;
    s->motion = s->back;
    s->launchMs = GetTickCount();
    s->startDist = -1;
    s->speedScale = 1;
    g_motionTurned++;
}

static int GAME_THISCALL MissileUpdate_h(void *missile, float dt, int flag) {
    MissileState *s = g_missilesInUse ? FindMissile(missile) : NULL;
    if (s) {
        s->seenMs = GetTickCount();
        dt *= s->speedScale;
        if (s->back >= 0 && s->phase == 0 && dt > 0) {
            TurnBack(s, (char *)missile, dt);
        }
    }
    return MissileUpdate_o(missile, dt, flag);
}

static float Dist3(const float *a, const float *b) {
    float x = a[0] - b[0], y = a[1] - b[1], z = a[2] - b[2];
    return sqrtf(x * x + y * y + z * z);
}

// m: 16 floats, rows front / left / up / position (see above). Runs the script, then moves and turns the model.
__attribute__((used)) static void MotionMatrix(void *missile, float *m) __asm__("DmorphHelper_MotionMatrix");
__attribute__((used)) static void MotionMatrix(void *missile, float *m) {
    MissileState *s = g_missilesInUse ? FindMissile(missile) : NULL;
    const MotionProgram *pr = s ? MotionProgramAt(s->motion) : NULL;
    if (!pr) {
        return;
    }
    char *c = (char *)missile;
    float speed = *(float *)(c + 0x1C);
    const float *now = (const float *)(c + 0x20), *land = (const float *)(c + 0x2C);
    float toFire = Dist3(now, s->fire), toImpact = Dist3(now, land), total = toFire + toImpact;
    if (s->startDist < 0) {
        s->startDist = total;
        s->flightTime = speed > 0.01f ? total / speed : 0;
    }
    double v[MV_MAX_VARS];
    memset(v, 0, sizeof v);
    v[MV_PROGRESS] = total > 0.001f ? toFire / total : 1;
    v[MV_TIME] = (GetTickCount() - s->launchMs) / 1000.0;
    v[MV_INDEX] = 0; // 1.12 flies one missile per visual: the first of the WotLK spell's missileCount
    v[MV_COUNT] = MotionAt(s->motion)->count ? MotionAt(s->motion)->count : 1;
    v[MV_STARTDIST] = s->startDist;
    v[MV_TOTALDIST] = total;
    v[MV_TOFIRE] = toFire;
    v[MV_TOIMPACT] = toImpact;
    v[MV_RAND1] = s->rand[0];
    v[MV_RAND2] = s->rand[1];
    v[MV_RAND3] = s->rand[2];
    v[MV_FLIGHTTIME] = s->flightTime;
    v[MV_SPEEDSCALAR] = 1;
    v[MV_SPEEDABS] = speed;
    v[MV_SCALE] = 1;
    MotionRun(pr, v);
    double scalar = v[MV_SPEEDSCALAR];
    if (speed > 0.01f && v[MV_SPEEDABS] != speed) {
        scalar *= v[MV_SPEEDABS] / speed;
    }
    s->speedScale = (float)(scalar < 0.05 ? 0.05 : scalar > 20 ? 20 : scalar); // from the next frame on
    // offset: transMag at transAngle round the path (0 = up, 90 = right), plus right / up / front
    double a = v[MV_ANGLE] * MV_RAD;
    double side = v[MV_MAG] * sin(a) + v[MV_RIGHT], up = v[MV_MAG] * cos(a) + v[MV_UP], front = v[MV_FRONT];
    float f[3], l[3], u[3];
    memcpy(f, m, 12);
    memcpy(l, m + 4, 12);
    memcpy(u, m + 8, 12);
    for (int k = 0; k < 3; k++) {
        m[12 + k] += (float)(front * f[k] - side * l[k] + up * u[k]);
    }
    double yaw = v[MV_YAW] * MV_RAD, pitch = v[MV_PITCH] * MV_RAD, roll = v[MV_ROLL] * MV_RAD, scale = v[MV_SCALE];
    if (yaw == 0 && pitch == 0 && roll == 0 && scale == 1) {
        return;
    }
    scale = scale < 0.01 ? 0.01 : scale > 20 ? 20 : scale;
    // R = yaw (round up, to the left) * pitch (nose up) * roll (round the way it flies), in the missile's own
    // frame (x front, y left, z up); model axis i = sum_j R[j][i] * frame_j.
    double cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch), cr = cos(roll), sr = sin(roll);
    double rz[3][3] = { { cy, -sy, 0 }, { sy, cy, 0 }, { 0, 0, 1 } };
    double ry[3][3] = { { cp, 0, -sp }, { 0, 1, 0 }, { sp, 0, cp } };
    double rx[3][3] = { { 1, 0, 0 }, { 0, cr, -sr }, { 0, sr, cr } };
    double t[3][3], r[3][3];
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < 3; j++) {
            t[i][j] = rz[i][0] * ry[0][j] + rz[i][1] * ry[1][j] + rz[i][2] * ry[2][j];
        }
    }
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < 3; j++) {
            r[i][j] = t[i][0] * rx[0][j] + t[i][1] * rx[1][j] + t[i][2] * rx[2][j];
        }
    }
    for (int i = 0; i < 3; i++) {
        for (int k = 0; k < 3; k++) {
            m[i * 4 + k] = (float)(scale * (r[0][i] * f[k] + r[1][i] * l[k] + r[2][i] * u[k]));
        }
    }
}
// call 0x710620 at 0x61E650 (ecx = model, [esp+4] = matrix; ebx = the missile all through 0x61E2A0) -> here:
// change the matrix, then on into 0x710620 as if called from there (its ret 4 returns to 0x61E655).
__attribute__((naked)) static void MotionMatrixStub(void) {
    __asm__ volatile(
        "push %ecx\n\t"
        "push 8(%esp)\n\t"
        "push %ebx\n\t"
        "call DmorphHelper_MotionMatrix\n\t"
        "add $8, %esp\n\t"
        "pop %ecx\n\t"
        "mov $0x710620, %eax\n\t"
        "jmp *%eax\n\t");
}
// On the game's thread (LoadScriptFunctions), all three or none: each place must hold the stock bytes.
static void PatchMissileMotions(void) {
    static BOOL tried = FALSE;
    if (tried) {
        return;
    }
    tried = TRUE;
    static const uint8_t launch[11] = { 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x4C, 0x53, 0x56, 0x57, 0x8B, 0xF1 };
    static const uint8_t update[12] = { 0x55, 0x8B, 0xEC, 0x81, 0xEC, 0xDC, 0x00, 0x00, 0x00, 0x53, 0x8B, 0xD9 };
    int32_t rel = FUN_MODEL_SET_MATRIX - (MISSILE_MATRIX_AT + 5);
    uint8_t call[5] = { 0xE8 };
    memcpy(call + 1, &rel, 4);
    if (memcmp((const void *)FUN_MISSILE_LAUNCH, launch, sizeof launch) != 0 ||
        memcmp((const void *)FUN_MISSILE_UPDATE, update, sizeof update) != 0 ||
        memcmp((const void *)MISSILE_MATRIX_AT, call, sizeof call) != 0) {
        return;
    }
    if (MH_CreateHook((LPVOID)FUN_MISSILE_LAUNCH, (LPVOID)&MissileLaunch_h, (LPVOID *)&MissileLaunch_o) != MH_OK ||
        MH_CreateHook((LPVOID)FUN_MISSILE_UPDATE, (LPVOID)&MissileUpdate_h, (LPVOID *)&MissileUpdate_o) != MH_OK) {
        return;
    }
    if (MH_EnableHook((LPVOID)FUN_MISSILE_LAUNCH) == MH_OK) {
        g_motionHooks |= 1;
    }
    if (MH_EnableHook((LPVOID)FUN_MISSILE_UPDATE) == MH_OK) {
        g_motionHooks |= 2;
    }
    if (g_motionHooks == 3 && WriteCall(MISSILE_MATRIX_AT, call, sizeof call, (void *)&MotionMatrixStub)) {
        g_motionHooks |= 4;
    }
}

static const char *MOTION_USAGE = "Usage: DmorphHelper_SetMissileMotion(\"model file text\", motionID or 0[, returnMotionID])";
static int MotionTextArg(void *L, char *out, const char *usage) {
    if (!LuaIsString(L, 1)) {
        LuaError(L, usage);
        return 0;
    }
    const char *s = LuaToString(L, 1);
    size_t n = s ? strlen(s) : 0;
    if (n < 3 || n > 63) {
        LuaError(L, "The model file text must be 3 to 63 letters.");
        return 0;
    }
    for (size_t i = 0; i <= n; i++) {
        out[i] = (char)tolower((unsigned char)s[i]);
    }
    return 1;
}
static int MotionArg(void *L, int index, int optional) {
    if (optional && !LuaIsNumber(L, index)) {
        return -1;
    }
    uint32_t id = NumberArg(L, index, 0, 1000000, MOTION_USAGE);
    if (id == 0) {
        return -1;
    }
    int i = MotionIndex(id);
    if (i < 0) {
        LuaError(L, "There's no missile motion with that ID (DmorphHelper_MissileMotions(i) lists them).");
        return -1;
    }
    if (!MotionProgramAt(i)) {
        LuaError(L, "DmorphHelper can't run that motion's script.");
        return -1;
    }
    return i;
}
// DmorphHelper_SetMissileMotion(text, motion[, returnMotion]): missiles whose model file contains text (any case)
// fly by that motion (WotLK SpellMissileMotion ID, or DMorph's 90001+); with a return motion they come back to
// the thrower. motion 0 = that text's rule off. Returns how many rules there are.
static int GAME_FASTCALL Script_SetMissileMotion(void *L) {
    char text[64];
    if (!MotionTextArg(L, text, MOTION_USAGE)) {
        return 0;
    }
    int motion = MotionArg(L, 2, 0), back = MotionArg(L, 3, 1);
    if (g_motionHooks != 7) {
        LuaError(L, "DmorphHelper couldn't reach the game's missiles.");
        return 0;
    }
    int at = -1;
    for (int i = 0; i < g_motionRuleCount; i++) {
        if (strcmp(g_motionRules[i].text, text) == 0) {
            at = i;
        }
    }
    if (motion < 0) {
        if (at >= 0) {
            g_motionRules[at] = g_motionRules[--g_motionRuleCount];
        }
    } else {
        if (at < 0) {
            if (g_motionRuleCount >= MOTION_RULES) {
                LuaError(L, "DmorphHelper keeps at most 24 missile motions.");
                return 0;
            }
            at = g_motionRuleCount++;
        }
        memcpy(g_motionRules[at].text, text, sizeof text);
        g_motionRules[at].motion = motion;
        g_motionRules[at].back = back;
    }
    LuaPushNumber(L, g_motionRuleCount);
    return 1;
}
// -> motion ID, return motion ID (0 = none) for that text.
static int GAME_FASTCALL Script_GetMissileMotion(void *L) {
    char text[64];
    if (!MotionTextArg(L, text, "Usage: DmorphHelper_GetMissileMotion(\"model file text\")")) {
        return 0;
    }
    for (int i = 0; i < g_motionRuleCount; i++) {
        if (strcmp(g_motionRules[i].text, text) == 0) {
            LuaPushNumber(L, MotionAt(g_motionRules[i].motion)->id);
            LuaPushNumber(L, g_motionRules[i].back >= 0 ? MotionAt(g_motionRules[i].back)->id : 0);
            return 2;
        }
    }
    LuaPushNumber(L, 0);
    LuaPushNumber(L, 0);
    return 2;
}
static int GAME_FASTCALL Script_ClearMissileMotions(void *L) {
    (void)L;
    g_motionRuleCount = 0;
    return 0;
}
// () -> motions known, hooks in (1/0), rules, missiles moved, missiles turned back, missiles in flight now.
// (i) -> ID, name, missiles the WotLK spell fired, runs (1/0) of motion i (1 to the count).
static int GAME_FASTCALL Script_MissileMotions(void *L) {
    if (LuaIsNumber(L, 1)) {
        uint32_t i = NumberArg(L, 1, 1, MOTION_TOTAL, "Usage: DmorphHelper_MissileMotions([index])");
        const MotionRow *row = MotionAt((int)i - 1);
        LuaPushNumber(L, row->id);
        LuaPushString(L, row->name);
        LuaPushNumber(L, row->count ? row->count : 1);
        LuaPushNumber(L, MotionProgramAt((int)i - 1) ? 1 : 0);
        return 4;
    }
    LuaPushNumber(L, MOTION_TOTAL);
    LuaPushNumber(L, g_motionHooks == 7 ? 1 : 0);
    LuaPushNumber(L, g_motionRuleCount);
    LuaPushNumber(L, g_motionMoved);
    LuaPushNumber(L, g_motionTurned);
    LuaPushNumber(L, g_missilesInUse);
    return 6;
}
static const char *SHOT_USAGE = "Usage: DmorphHelper_SetShotVisual(spellVisualID or 0)";
static int GAME_FASTCALL Script_SetShotVisual(void *L) {
    uint32_t visual = NumberArg(L, 1, 0, 1000000, SHOT_USAGE);
    if (!g_shotPatched) {
        LuaError(L, "DmorphHelper couldn't change the game's ranged missile.");
        return 0;
    }
    g_shotVisual = visual;
    return 0;
}
// v19: another player's missile (unit = a friendly player token; 0 = their weapon's own).
static const char *UNIT_SHOT_USAGE = "Usage: DmorphHelper_SetUnitShotVisual(unit, spellVisualID or 0)";
static int GAME_FASTCALL Script_SetUnitShotVisual(void *L) {
    void *unit = PlayerArg(L, 1, UNIT_SHOT_USAGE);
    uint32_t visual = NumberArg(L, 2, 0, 1000000, UNIT_SHOT_USAGE);
    uint64_t guid = unit ? UnitGuid(unit) : 0;
    if (!guid || !g_shotPatched) {
        return 0;
    }
    int free = -1;
    for (int i = 0; i < MAX_UNIT_SHOTS; i++) {
        if (g_unitShots[i].guid == guid) {
            if (visual) {
                g_unitShots[i].visual = visual;
            } else {
                g_unitShots[i].guid = 0;
                g_unitShots[i].visual = 0;
            }
            return 0;
        }
        if (free < 0 && g_unitShots[i].guid == 0) {
            free = i;
        }
    }
    if (visual) {
        int slot = free >= 0 ? free : (int)(guid % MAX_UNIT_SHOTS);   // full: replace one
        g_unitShots[slot].guid = guid;
        g_unitShots[slot].visual = visual;
    }
    return 0;
}
// -> the picked visual (0 = the weapon's own), whether the patch is in (1/0).
static int GAME_FASTCALL Script_GetHdSwitch(void *L); // below, with the HD switch
static int GAME_FASTCALL Script_GetShotVisual(void *L) {
    LuaPushNumber(L, g_shotVisual);
    LuaPushNumber(L, g_shotPatched ? 1 : 0);
    return 2;
}

// HD skin (v22, user 1 Nov: "all armour should match the helm and shoulders"). The
// character skin is one 256x256 16-bit texture painted from 10 regions; every texture
// is copied into its region pixel for pixel (CharacterComponent.cpp, 0x475000-0x47C000):
// region table {x, y, w, h} x 10 at 0xB42450, filled at start-up by 0x475C50; paint
// buffer made 256x256 at 0x4760A7/AC and 0x476791/96, the "CharacterBaseSkin" texture
// at 0x47792F/34; the three blenders 0x477C80 / 0x477DB0 / 0x477F20 step rows by 0x200
// bytes (256 pixels). With DmorphHelper_HD.txt next to WoW.exe, everything doubles: a
// 512x512 skin. It needs every painted texture at double size (the HD archives); it is
// only switched on before the game fills the region table, else left off.
#define HD_TABLE 0xB42450
#include "vhcoming.h"
static BOOL g_hdSkin = FALSE;
static int g_hdWhy = 0;   // 0 no DmorphHelper_HD.txt, 1 on, 2 too late (table already filled), 3 unexpected WoW.exe
static void HdFillTable(void) {
    // As 0x475C50 writes them: arm upper, arm lower, hand, torso upper, torso lower,
    // leg upper, leg lower, foot, face lower, face upper.
    static const uint32_t regions[10][4] = {
        { 0, 0, 128, 64 }, { 0, 64, 128, 64 }, { 0, 128, 128, 32 }, { 128, 0, 128, 64 }, { 128, 64, 128, 32 },
        { 128, 96, 128, 64 }, { 128, 160, 128, 64 }, { 128, 224, 128, 32 }, { 0, 160, 128, 32 }, { 0, 192, 128, 64 },
    };
    uint32_t *t = (uint32_t *)HD_TABLE;
    for (int i = 0; i < 10; i++) {
        for (int k = 0; k < 4; k++) {
            t[i * 4 + k] = regions[i][k] * 2;
        }
    }
}
static BOOL PatchImm32(uintptr_t at, uint32_t expected, uint32_t value) {
    if (*(const uint32_t *)at != expected) {
        return FALSE;
    }
    DWORD old;
    if (!VirtualProtect((LPVOID)at, 4, PAGE_EXECUTE_READWRITE, &old)) {
        return FALSE;
    }
    *(uint32_t *)at = value;
    VirtualProtect((LPVOID)at, 4, old, &old);
    FlushInstructionCache(GetCurrentProcess(), (LPCVOID)at, 4);
    return TRUE;
}
static void HdSkinStart(void) {
    char path[MAX_PATH];
    DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
    char *slash = n ? strrchr(path, '\\') : NULL;
    if (!slash || (size_t)(slash - path) + 20 >= MAX_PATH) {
        return;
    }
    strcpy(slash + 1, "DmorphHelper_HD.txt");
    if (GetFileAttributesA(path) == INVALID_FILE_ATTRIBUTES) {
        return;
    }
    // The stock region table, as 0x475C50 writes it (checked against its code).
    const uint32_t *t = (const uint32_t *)HD_TABLE;
    for (int i = 0; i < 40; i++) {
        if (t[i] != 0) {
            g_hdWhy = 2;
            return;
        }
    }
    static const uint8_t init[8] = { 0x56, 0x33, 0xF6, 0xB8, 0x80, 0x00, 0x00, 0x00 };
    static const uintptr_t imm256[6] = { 0x4760A8, 0x4760AD, 0x476792, 0x476797, 0x477930, 0x477935 };
    static const uintptr_t pitch[3] = { 0x477CA1, 0x477DD1, 0x477F43 };
    if (memcmp((const void *)0x475C50, init, sizeof init) != 0) {
        g_hdWhy = 3;
        return;
    }
    for (int i = 0; i < 6; i++) {
        if (*(const uint32_t *)imm256[i] != 0x100) {
            g_hdWhy = 3;
            return;
        }
    }
    for (int i = 0; i < 3; i++) {
        if (*(const uint32_t *)pitch[i] != 0x200) {
            g_hdWhy = 3;
            return;
        }
    }
    // The table filler becomes a jump to ours (doubled values); then the sizes.
    DWORD old;
    if (!VirtualProtect((LPVOID)0x475C50, 5, PAGE_EXECUTE_READWRITE, &old)) {
        return;
    }
    uint8_t jmp[5];
    int32_t rel = (int32_t)((uintptr_t)&HdFillTable - (0x475C50 + 5));
    jmp[0] = 0xE9;
    memcpy(jmp + 1, &rel, 4);
    memcpy((void *)0x475C50, jmp, 5);
    VirtualProtect((LPVOID)0x475C50, 5, old, &old);
    FlushInstructionCache(GetCurrentProcess(), (LPCVOID)0x475C50, 5);
    for (int i = 0; i < 6; i++) {
        PatchImm32(imm256[i], 0x100, 0x200);
    }
    for (int i = 0; i < 3; i++) {
        PatchImm32(pitch[i], 0x200, 0x400);
    }
    g_hdSkin = TRUE;
    g_hdWhy = 1;
}
// More archives (15 Dec 2026 TEST, user: HD packs and the ported pack fight over patch letters). The game opens
// Data\patch-?.MPQ (pattern at 0x82EDBC in .data, used at 0x403769), sorts the names (qsort 0x41A350) and keeps
// the handles in a list it sizes to 64 at 0x4037BD (SetCount 0x4045A0) without checking the count again: past 64
// archives it would write over other memory. With DmorphHelper_Archives.txt next to WoW.exe: the '?' becomes '*'
// (any name after "patch-" loads: patch-Z-octo-armour.mpq) and the list is sized 256 (push 1 / push 0x100 in place
// of mov edx,ebx / push 1 / sub edx,eax / push edx). Writes DmorphHelper_Archives.log: what it did, then how many
// archives the game opened (0x882740) once it has.
// 2 Jan 2027: HD packs WITHOUT DMorph's packs. Archives.txt comes with DMorph's packs only, so nothing opened patch-hd-B.mpq
// for a player who has just the HD packs. DmorphHelper_HDSwitch.txt now widens the pattern as well, but then only two kinds
// of names go on the list (ArchiveFound): the ones the game always took (patch-X.mpq) and patch-hd-*. So packs of a DMorph
// install that stopped halfway (patch-Z-octo-*, which need the HD skin) and old copies (patch-3-old.mpq) stay out as before.
static int (GAME_FASTCALL *ArchiveFound_o)(const uint8_t *, void *) = (void *)0x4039B0; // (what was found: name at +8, the list)
static int GAME_FASTCALL ArchiveFound(const uint8_t *found, void *list) {
    const char *name = (const char *)found + 8;
    if (strlen(name) != 11 && _strnicmp(name, "patch-hd-", 9) != 0) {
        return 0;
    }
    return ArchiveFound_o(found, list);
}
static char g_archLog[MAX_PATH];
static void ArchiveLog(const char *text) {
    FILE *f = fopen(g_archLog, "a");
    if (f) {
        SYSTEMTIME t;
        GetLocalTime(&t);
        fprintf(f, "%02d:%02d:%02d %s\n", t.wHour, t.wMinute, t.wSecond, text);
        fclose(f);
    }
}
static DWORD WINAPI ArchiveWatch(LPVOID arg) {
    (void)arg;
    for (int i = 0; i < 1200; i++) {   // up to 2 minutes
        uint32_t opened = *(volatile const uint32_t *)0x882740;
        if (opened) {
            char line[160];
            Sleep(2000);
            // The handle list itself: room at 0x8826B4, entries at 0x8826BC; count the ones in use.
            uint32_t room = *(volatile const uint32_t *)0x8826B4, used = 0;
            const uint32_t *list = *(uint32_t *const volatile *)0x8826BC;
            for (uint32_t k = 0; list && k < room && k < 1024; k++) {
                if (list[k]) {
                    used++;
                }
            }
            sprintf(line, "the game opened %u archives (list room %u)", used, room);
            ArchiveLog(line);
            return 0;
        }
        Sleep(100);
    }
    ArchiveLog("no archive count after 2 minutes");
    return 0;
}
// 0 neither file is there, 1 DMorph's packs, 2 the HD packs alone. path: the game folder, slash: its last backslash.
static int ArchivesWanted(char *path, char *slash) {
    strcpy(slash + 1, "DmorphHelper_Archives.txt");
    if (GetFileAttributesA(path) != INVALID_FILE_ATTRIBUTES) {
        return 1;
    }
    strcpy(slash + 1, "DmorphHelper_HDSwitch.txt");
    return GetFileAttributesA(path) != INVALID_FILE_ATTRIBUTES ? 2 : 0;
}
static void ArchiveStart(void) {
    char path[MAX_PATH];
    DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
    char *slash = n ? strrchr(path, '\\') : NULL;
    if (!slash || (size_t)(slash - path) + 30 >= MAX_PATH) {
        return;
    }
    int wanted = ArchivesWanted(path, slash);
    if (!wanted) {
        return;
    }
    strcpy(slash + 1, "DmorphHelper_Archives.log");
    strcpy(g_archLog, path);
    ArchiveLog("---- start");
    static const uint8_t cap[7] = { 0x8B, 0xD3, 0x6A, 0x01, 0x2B, 0xD0, 0x52 };
    static const uint8_t cap2[7] = { 0x6A, 0x01, 0x68, 0x00, 0x01, 0x00, 0x00 };
    char *pattern = (char *)0x82EDBC;
    if (memcmp(pattern, "patch-?.MPQ", 12) != 0 || memcmp((const void *)0x4037BD, cap, sizeof cap) != 0
        || *(const uint32_t *)0x40376A != 0x82EDBC || *(const uint8_t *)0x403764 != 0x68
        || *(const uint32_t *)0x403765 != 0x4039B0) {
        ArchiveLog("NOT DONE: WoW.exe is not the one this was made for");
        return;
    }
    if (*(volatile const uint32_t *)0x8826B4 != 0 || *(volatile const uint32_t *)0x882740 != 0) {
        ArchiveLog("NOT DONE: too late, the game had already opened its archives");
        return;
    }
    DWORD old;
    if (wanted == 2) { // the first search's "what to do with each file"; without this nothing is widened
        if (!VirtualProtect((LPVOID)0x403765, 4, PAGE_EXECUTE_READWRITE, &old)) {
            ArchiveLog("NOT DONE: could not choose the names");
            return;
        }
        *(uint32_t *)0x403765 = (uint32_t)(uintptr_t)&ArchiveFound;
        VirtualProtect((LPVOID)0x403765, 4, old, &old);
        FlushInstructionCache(GetCurrentProcess(), (LPCVOID)0x403765, 4);
    }
    if (!VirtualProtect((LPVOID)0x4037BD, sizeof cap2, PAGE_EXECUTE_READWRITE, &old)) {
        ArchiveLog("NOT DONE: could not write the list size");
        return;
    }
    memcpy((void *)0x4037BD, cap2, sizeof cap2);
    VirtualProtect((LPVOID)0x4037BD, sizeof cap2, old, &old);
    FlushInstructionCache(GetCurrentProcess(), (LPCVOID)0x4037BD, sizeof cap2);
    if (!VirtualProtect(pattern, 12, PAGE_READWRITE, &old)) {
        ArchiveLog("list room 256, but the pattern stayed patch-?.MPQ");
    } else {
        pattern[6] = '*';
        VirtualProtect(pattern, 12, old, &old);
        ArchiveLog(wanted == 2 ? "ON for the HD packs alone: patch-?.MPQ and patch-hd-*.MPQ, list room 256" : "ON: patch-*.MPQ, list room 256");
    }
    HANDLE thread = CreateThread(NULL, 0, ArchiveWatch, NULL, 0, NULL);
    if (thread) {
        CloseHandle(thread);
    }
}
// v48: says in DmorphHelper_Archives.log why the packs stayed off (only when the packs are in).
static void NoVanillaHelpersLog(void) {
    char path[MAX_PATH];
    DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
    char *slash = n ? strrchr(path, '\\') : NULL;
    if (!slash || (size_t)(slash - path) + 30 >= MAX_PATH) {
        return;
    }
    int wanted = ArchivesWanted(path, slash);
    if (!wanted) {
        return;
    }
    strcpy(slash + 1, "DmorphHelper_Archives.log");
    strcpy(g_archLog, path);
    ArchiveLog("---- start");
    ArchiveLog("OFF: VanillaHelpers.dll is not in dlls.txt (or not in the game folder), so no packs and no HD skin");
}
// -> 1/0, and why: 0 no DmorphHelper_HD.txt, 1 on, 2 too late, 3 unexpected WoW.exe.
static int GAME_FASTCALL Script_GetSkinCopies(void *L);   // skinned pieces, further down
static int GAME_FASTCALL Script_ChainPhysics(void *L);   // chain physics, further down
static int GAME_FASTCALL Script_GetHDSkin(void *L) {
    LuaPushNumber(L, g_hdSkin ? 1 : 0);
    LuaPushNumber(L, g_hdWhy);
    return 2;
}

static const char *POSE_USAGE ="Usage: DmorphHelper_SetRiderPose(displayID, animation) (0 or 91: the riding pose)";

// Which pose riders of a mount display get (0 or 91 = the usual riding pose).
static int GAME_FASTCALL Script_SetRiderPose(void *L) {
    uint32_t display = NumberArg(L, 1, 1, 2147483647.0, POSE_USAGE);
    uint32_t anim = NumberArg(L, 2, 0, ANIM_HIGHEST, POSE_USAGE);
    if (!g_posesPatched) {
        LuaError(L, "DmorphHelper couldn't change the game's riding pose.");
        return 0;
    }
    if (anim == ANIM_MOUNT) {
        anim = 0;
    }
    int h = PoseSlot(display);
    if (g_poseDisplay[h] != display) {
        if (anim == 0) {
            return 0;
        }
        if (g_poseCount >= MAX_POSES) {
            LuaError(L, "DmorphHelper: too many rider poses.");
            return 0;
        }
        g_poseCount++;
    }
    g_poseAnim[h] = (uint16_t)anim;
    g_poseDisplay[h] = display;
    return 0;
}

// The pose riders of a mount display get (91 = the usual riding pose), and
// whether poses work (1/0).
static int GAME_FASTCALL Script_GetRiderPose(void *L) {
    uint32_t display = NumberArg(L, 1, 1, 2147483647.0, "Usage: DmorphHelper_GetRiderPose(displayID)");
    int h = PoseSlot(display);
    LuaPushNumber(L, g_poseDisplay[h] == display && g_poseAnim[h] ? g_poseAnim[h] : ANIM_MOUNT);
    LuaPushNumber(L, g_posesPatched ? 1 : 0);
    return 2;
}

// The game lists the map cells a line crosses (the mouse pointer's line into
// the world, line of sight) in a buffer it sizes once for 2048 cells and
// never checks. The pointer's line reaches as far as your view distance, so
// with a long one (farClip above the game's 777, as launchers allow) it runs
// past the end and the game crashes (ERROR #132 at 0x0069C6DA..0x0069C8A9).
// The game's own reserve function makes it big enough for a line across a
// whole continent (64 tiles of 128 cells, up to 4 entries per cell).
#define WORLD_LINE_CELLS_WANTED 0x10000
typedef void(GAME_THISCALL *ArrayReserve_t)(void *array, uint32_t more, uint32_t roundUp);

static void GrowWorldLineCells(void) {
    uint32_t *cells = (uint32_t *)WORLD_LINE_CELLS;
    if (cells[0] < WORLD_LINE_CELLS_WANTED && cells[1] < WORLD_LINE_CELLS_WANTED) {
        ((ArrayReserve_t)FUN_GROWABLE_ARRAY_RESERVE)(cells, WORLD_LINE_CELLS_WANTED - cells[1], 1);
    }
}

static void PatchChainBones(void); // v45, with the chain code
static void PatchPieceBones(void); // v55, with the 3D armour code
static void GameThreadIs(void);
static void PatchVariantModels(void); // v49, glow colours
static int GAME_FASTCALL Script_GlowVariants(void *L);
static int GAME_FASTCALL Script_AnimLayer(void *L); // v46, with the chain code
static void GAME_FASTCALL LoadScriptFunctions_h(void) {
    LoadScriptFunctions_o();
    GrowWorldLineCells();
    PatchRiderPoses();
    PatchShotVisual();
    PatchMissileImpact();
    PatchMissileMotions();
    PatchChainBones();
    PatchPieceBones();
    GameThreadIs();
    PatchVariantModels();
    RegisterFunction("DmorphHelper_Version", (uintptr_t)&Script_Version);
    RegisterFunction("DmorphHelper_GetItemEnchants", (uintptr_t)&Script_GetItemEnchants);
    RegisterFunction("DmorphHelper_SetItemEnchants", (uintptr_t)&Script_SetItemEnchants);
    RegisterFunction("DmorphHelper_HoldItemEnchants", (uintptr_t)&Script_HoldItemEnchants);
    RegisterFunction("DmorphHelper_GetRealItemEnchants", (uintptr_t)&Script_GetRealItemEnchants);
    RegisterFunction("DmorphHelper_QuietItemBegin", (uintptr_t)&Script_QuietItemBegin);
    RegisterFunction("DmorphHelper_QuietItemEnd", (uintptr_t)&Script_QuietItemEnd);
    RegisterFunction("DmorphHelper_GetQuietItems", (uintptr_t)&Script_GetQuietItems);
    RegisterFunction("DmorphHelper_WriteSlotItem", (uintptr_t)&Script_WriteSlotItem);
    RegisterFunction("DmorphHelper_SetUnitItem", (uintptr_t)&Script_SetUnitItem);
    RegisterFunction("DmorphHelper_ClearUnit", (uintptr_t)&Script_ClearUnit);
    RegisterFunction("DmorphHelper_SetUnitDisplay", (uintptr_t)&Script_SetUnitDisplay);
    RegisterFunction("DmorphHelper_GetUnitMorphs", (uintptr_t)&Script_GetUnitMorphs);
    RegisterFunction("DmorphHelper_GetPlayers", (uintptr_t)&Script_GetPlayers);
    RegisterFunction("DmorphHelper_BatchBegin", (uintptr_t)&Script_BatchBegin);
    RegisterFunction("DmorphHelper_BatchEnd", (uintptr_t)&Script_BatchEnd);
    RegisterFunction("DmorphHelper_QuietGlows", (uintptr_t)&Script_QuietGlows);
    RegisterFunction("DmorphHelper_HideHorns", (uintptr_t)&Script_HideHorns);
    RegisterFunction("DmorphHelper_HoldLook", (uintptr_t)&Script_HoldLook);
    RegisterFunction("DmorphHelper_GetRealLook", (uintptr_t)&Script_GetRealLook);
    RegisterFunction("DmorphHelper_RedrawSlot", (uintptr_t)&Script_RedrawSlot);
    RegisterFunction("DmorphHelper_GetPops", (uintptr_t)&Script_GetPops);
    RegisterFunction("DmorphHelper_GetPop", (uintptr_t)&Script_GetPop);
    RegisterFunction("DmorphHelper_GetLook", (uintptr_t)&Script_GetLook);
    RegisterFunction("DmorphHelper_SetLook", (uintptr_t)&Script_SetLook);
    RegisterFunction("DmorphHelper_GetScale", (uintptr_t)&Script_GetScale);
    RegisterFunction("DmorphHelper_SetScale", (uintptr_t)&Script_SetScale);
    RegisterFunction("DmorphHelper_PlayAnim", (uintptr_t)&Script_PlayAnim);
    RegisterFunction("DmorphHelper_GetRace", (uintptr_t)&Script_GetRace);
    RegisterFunction("DmorphHelper_SetRace", (uintptr_t)&Script_SetRace);
    RegisterFunction("DmorphHelper_GetNativeDisplay", (uintptr_t)&Script_GetNativeDisplay);
    RegisterFunction("DmorphHelper_SetNativeDisplay", (uintptr_t)&Script_SetNativeDisplay);
    RegisterFunction("DmorphHelper_SetGender", (uintptr_t)&Script_SetGender);
    RegisterFunction("DmorphHelper_SetOwnRace", (uintptr_t)&Script_SetOwnRace);
    RegisterFunction("DmorphHelper_Rebuild", (uintptr_t)&Script_Rebuild);
    RegisterFunction("DmorphHelper_SetAura", (uintptr_t)&Script_SetAura);
    RegisterFunction("DmorphHelper_GetLooks", (uintptr_t)&Script_GetLooks);
    RegisterFunction("DmorphHelper_SetVirtualItems", (uintptr_t)&Script_SetVirtualItems);
    RegisterFunction("DmorphHelper_GetAura", (uintptr_t)&Script_GetAura);
    RegisterFunction("DmorphHelper_SetWeather", (uintptr_t)&Script_SetWeather);
    RegisterFunction("DmorphHelper_ClearWeather", (uintptr_t)&Script_ClearWeather);
    RegisterFunction("DmorphHelper_GetWeather", (uintptr_t)&Script_GetWeather);
    RegisterFunction("DmorphHelper_SetTime", (uintptr_t)&Script_SetTime);
    RegisterFunction("DmorphHelper_GetTime", (uintptr_t)&Script_GetTime);
    RegisterFunction("DmorphHelper_SetVirtualItem", (uintptr_t)&Script_SetVirtualItem);
    RegisterFunction("DmorphHelper_GetVirtualItem", (uintptr_t)&Script_GetVirtualItem);
    RegisterFunction("DmorphHelper_SetAmmo", (uintptr_t)&Script_SetAmmo);
    RegisterFunction("DmorphHelper_GetAmmo", (uintptr_t)&Script_GetAmmo);
    RegisterFunction("DmorphHelper_SetRiderPose", (uintptr_t)&Script_SetRiderPose);
    RegisterFunction("DmorphHelper_SetShotVisual", (uintptr_t)&Script_SetShotVisual);
    RegisterFunction("DmorphHelper_GetShotVisual", (uintptr_t)&Script_GetShotVisual);
    RegisterFunction("DmorphHelper_GetHdSwitch", (uintptr_t)&Script_GetHdSwitch);
    RegisterFunction("DmorphHelper_GetHDSkin", (uintptr_t)&Script_GetHDSkin);
    RegisterFunction("DmorphHelper_GetSkinCopies", (uintptr_t)&Script_GetSkinCopies);
    RegisterFunction("DmorphHelper_ChainPhysics", (uintptr_t)&Script_ChainPhysics);
    RegisterFunction("DmorphHelper_GlowVariants", (uintptr_t)&Script_GlowVariants);
    RegisterFunction("DmorphHelper_SetUnitShotVisual", (uintptr_t)&Script_SetUnitShotVisual);
    RegisterFunction("DmorphHelper_SetMissileMotion", (uintptr_t)&Script_SetMissileMotion);
    RegisterFunction("DmorphHelper_GetMissileMotion", (uintptr_t)&Script_GetMissileMotion);
    RegisterFunction("DmorphHelper_ClearMissileMotions", (uintptr_t)&Script_ClearMissileMotions);
    RegisterFunction("DmorphHelper_MissileMotions", (uintptr_t)&Script_MissileMotions);
    RegisterFunction("DmorphHelper_CameraShake", (uintptr_t)&Script_CameraShake);
    RegisterFunction("DmorphHelper_AnimLayer", (uintptr_t)&Script_AnimLayer);
    RegisterFunction("DmorphHelper_GetRiderPose", (uintptr_t)&Script_GetRiderPose);
    RegisterFunction("DmorphHelper_SetGlowShader", (uintptr_t)&Script_SetGlowShader);
    RegisterFunction("DmorphHelper_GlowShaders", (uintptr_t)&Script_GlowShaders);
}

// The game's own image must reach every address used here (a 1.12.1 exe).
static BOOL GameLooksRight(void) {
    HMODULE exe = GetModuleHandleA(NULL);
    if ((uintptr_t)exe != 0x400000) {
        return FALSE;
    }
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)exe;
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)((char *)exe + dos->e_lfanew);
    return 0x400000 + nt->OptionalHeader.SizeOfImage > HIGHEST_ADDRESS;
}

// Whether VanillaHelpers has hooked the game's check on Lua function
// addresses and its Lua function loader: a MinHook detour starts with a jump.
static BOOL IsJump(uintptr_t address) {
    uint8_t first = *(volatile uint8_t *)address;
    return first == 0xE9 || first == 0xEB;
}

static BOOL VanillaHelpersHooked(void) {
    return IsJump(FUN_INVALID_FUNCTION_PTR_CHECK) && IsJump(FUN_LOAD_SCRIPT_FUNCTIONS);
}


#ifdef DMORPH_DIAG
// Diagnostic build only (build.sh diag): logs your own model's slot redraws,
// full rebuilds and reputation builds to DmorphHelper.log in the game folder,
// each with the game code that asked for it.
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#define FUN_VISIBLE_ITEM_CHANGED 0x5DEE30
static void DiagLog(const char *what, void *caller, uint32_t a, uint32_t b) {
    FILE *f = fopen("DmorphHelper.log", "a");
    if (!f) {
        return;
    }
    fprintf(f, "%10lu %-10s %08lx %08lx  ", (unsigned long)GetTickCount(), what, (unsigned long)a,
            (unsigned long)b);
    // The call chain as module+offset (other DLLs load at changing addresses).
    void *frames[10];
    USHORT n = RtlCaptureStackBackTrace(1, 10, frames, NULL);
    (void)caller;
    for (USHORT i = 0; i < n; i++) {
        HMODULE mod = NULL;
        char path[MAX_PATH] = "?";
        if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                               (LPCSTR)frames[i], &mod) && mod) {
            GetModuleFileNameA(mod, path, sizeof(path));
        }
        const char *name = strrchr(path, '\\');
        name = name ? name + 1 : path;
        if (_stricmp(name, "WoW.exe") == 0) {
            fprintf(f, " %08lx", (unsigned long)(uintptr_t)frames[i]);
        } else {
            fprintf(f, " %s+%lx", name, (unsigned long)((uintptr_t)frames[i] - (uintptr_t)mod));
        }
    }
    fputc('\n', f);
    fclose(f);
}
typedef void(GAME_THISCALL *ItemChanged_t)(void *unit, uint32_t a, uint32_t b);
static ItemChanged_t ItemChanged_o = NULL;
static void GAME_THISCALL ItemChanged_h(void *unit, uint32_t a, uint32_t b) {
    if (unit == Me()) {
        DiagLog("slot", __builtin_return_address(0), a, b);
    }
    ItemChanged_o(unit, a, b);
}
static UpdateDisplayInfo_t DisplayInfo_o = NULL;
static void GAME_THISCALL DisplayInfo_h(void *unit) {
    if (unit == Me()) {
        DiagLog("rebuild", __builtin_return_address(0), 0, 0);
    }
    DisplayInfo_o(unit);
}
static void DiagInstall(void) {
    DiagLog("start", NULL, HELPER_VERSION, 0);
    if (MH_CreateHook((LPVOID)FUN_VISIBLE_ITEM_CHANGED, (LPVOID)&ItemChanged_h, (LPVOID *)&ItemChanged_o) == MH_OK) {
        MH_EnableHook((LPVOID)FUN_VISIBLE_ITEM_CHANGED);
    }
    if (MH_CreateHook((LPVOID)FUN_CGUNIT_C_UPDATE_DISPLAY_INFO, (LPVOID)&DisplayInfo_h, (LPVOID *)&DisplayInfo_o) == MH_OK) {
        MH_EnableHook((LPVOID)FUN_CGUNIT_C_UPDATE_DISPLAY_INFO);
    }
}
#endif

// Skinned pieces (v23, user 1 Nov: "make the 3D models wrap"). Retail's 3D boots, belts,
// glove cuffs... bend with the character's skeleton; 1.12 only attaches rigid models. In
// WoW.exe a model (CM2Model) keeps its parent at +0x1CC, its shared data at +0x30 (the M2
// file at shared +0x130, bones count +0x34) and its bone matrices (64 bytes each, already
// placed in the scene) at +0x94. 0x714000 (thiscall, no args, plain ret) updates a model's
// bones each frame, its parent's first. A piece whose M2 name starts "DMSKIN" was built in
// its body's pose with the body's bone numbers (wowport), so after its own update it takes
// the parent's matrices: it bends exactly with the body.
#define FUN_M2_UPDATE_BONES 0x714000
typedef void(GAME_THISCALL *M2UpdateBones_t)(void *model);
static M2UpdateBones_t M2UpdateBones_o = NULL;
static uint32_t g_skinCopies = 0;
#include "ModelClass.h" // v55: what a model is, kept per file
static const uint8_t *M2Data(void *model) {
    const uint8_t *shared = *(const uint8_t **)((const char *)model + 0x30);
    return shared ? *(const uint8_t *const *)(shared + 0x130) : NULL;
}

// Shader glows (v37, user 15 Dec: "do the shader do all"). Retail's newer weapon glows also paint the
// weapon itself (SpellVisualKit DissolveEffect / GradientEffect / procedural colour); wowport's glowsnew
// turns each into a list of passes (DmorphOcto_PortedGlowShaders) and puts a marker model in the glow's
// ItemVisual: no batches, internal name "DMGLOW<n>". The bone hooks below see the marker each frame and
// remember its parent, the weapon. 0x70CB30 draws one batch (thiscall, the draw state; instance at
// +0x3310, its last call GxPrimRenderOne 0x58A830); for a marked weapon's opaque batches each pass draws
// the same primitive again with GxRsPush/Set/Pop around it (WoW's lightning bolt 0x7AFCB0 does the same):
// "A" adds a texture scrolled over the weapon's own UVs (stage 0), "M" multiplies by a colour (no texture).
// Vertex-program lane (+0x32F0 set): the batch's program id with lights 0, unlit, stage 1 off and stage 0
// through c6/c7 (5*(3*(3*Z + t0) + t1) + lights, Z = G + 2L + 4B + 20P, benilla-re models/shared), colour
// c28 + c29; the game's copy of the constants (+0x50 + 16 * register) is sent back after. Fixed lane:
// texture matrix (kind 1) and lit emissive colour. All game addresses checked against the stock bytes
// before hooking; DmorphHelper_GlowShaders(0) turns the passes off at once.
#define FUN_M2_DRAW_BATCH 0x70CB30
#define FUN_GX_PRIM_RENDER_ONE 0x58A830
#define FUN_GX_RS_SET 0x589E60
#define FUN_GX_RS_SET_OBJECT 0x589E80
#define FUN_GX_RS_PUSH 0x589F40
#define FUN_GX_RS_POP 0x589F50
#define FUN_GX_XFORM_SET_IDENTITY 0x58B230
#define FUN_GX_XFORM_SET_TEXTURE 0x58B240
#define FUN_GX_SHADER_CONSTANTS 0x58B330
#define FUN_TEXTURE_CREATE 0x449D90
#define FUN_TEXTURE_DEVICE_OBJECT 0x44ACF0
#define FUN_GX_TEX_FLAGS 0x58A980
#define FUN_SFILE_EXISTS 0x648A10
#define TEXTURE_STATUS 0xB424F0
typedef void(GAME_THISCALL *DrawBatch_t)(void *state);
typedef void(GAME_FASTCALL *PrimRenderOne_t)(const void *desc, uint32_t indexed);
typedef void(GAME_FASTCALL *RsSet_t)(uint32_t id, uint32_t value);
typedef void(GAME_FASTCALL *RsSetObject_t)(uint32_t id, void *object);
typedef void(__cdecl *RsVoid_t)(void);
typedef void(GAME_FASTCALL *XformIdentity_t)(uint32_t index);
typedef void(GAME_FASTCALL *XformTexture_t)(uint32_t index, const float *matrix);
typedef void(GAME_FASTCALL *ShaderConstants_t)(uint32_t target, uint32_t start, const float *values, uint32_t count);
typedef void *(GAME_FASTCALL *TextureCreate_t)(const char *name, void *status, uint32_t flags, uint32_t force, uint32_t fileFlag);
typedef void *(GAME_FASTCALL *TextureDevice_t)(void *texture, uint32_t load, void *callback);
typedef uint32_t *(GAME_THISCALL *TexFlags_t)(uint32_t *self, uint32_t filter, uint32_t wrapU, uint32_t wrapV, uint32_t b5,
                                             uint32_t b6, uint32_t b7, uint32_t aniso, uint32_t b8);
typedef int(__stdcall *SFileExists_t)(const char *name);
#define RsSet ((RsSet_t)FUN_GX_RS_SET)
#define RsSetObject ((RsSetObject_t)FUN_GX_RS_SET_OBJECT)
#define RsPush ((RsVoid_t)FUN_GX_RS_PUSH)
#define RsPop ((RsVoid_t)FUN_GX_RS_POP)
#define XformIdentity ((XformIdentity_t)FUN_GX_XFORM_SET_IDENTITY)
#define XformTexture ((XformTexture_t)FUN_GX_XFORM_SET_TEXTURE)
#define ShaderConstants ((ShaderConstants_t)FUN_GX_SHADER_CONSTANTS)
#define GameTextureCreate ((TextureCreate_t)FUN_TEXTURE_CREATE)
#define TextureDevice ((TextureDevice_t)FUN_TEXTURE_DEVICE_OBJECT)
#define GameSFileExists ((SFileExists_t)FUN_SFILE_EXISTS)
#define GLOW_PASSES 4
#define GLOW_MARKS 32
#define GLOW_MARK_MS 400
typedef struct {
    uint8_t add;         // 1 = additive textured layer, 0 = multiply by the colour
    void *texture;       // the game's texture handle (A passes)
    float su, sv, ru, rv; // scale and scroll per second (Retail's TextureBlendSet layer)
    float r, g, b;       // colour; above 1 is drawn as repeats
} GlowPass;
typedef struct {
    uint8_t count;
    GlowPass pass[GLOW_PASSES];
} GlowShader;
typedef struct {
    void *weapon;
    uint16_t shader;
    DWORD tick;
} GlowMark;
static GlowShader g_glowShaders[GLOW_SHADERS + 1];
static GlowMark g_glowMarks[GLOW_MARKS];
static int g_glowOn = 1, g_glowBatchHooked = 0, g_glowPrimHooked = 0;
static uint32_t g_glowMarked = 0, g_glowDrawn = 0, g_glowSkipped = 0, g_glowShaderCount = 0, g_glowChildFound = 0, g_glowNotOpaque = 0;
// v37c diagnostics (first game test: 0 marks): marker files seen in bone updates, of those without an item parent,
// batches drawn for item models.
static uint32_t g_glowMarkerFiles = 0, g_glowNoWeapon = 0, g_glowItemBatches = 0;
static DrawBatch_t DrawBatch_o = NULL;
static PrimRenderOne_t PrimRenderOne_o = NULL;
static uint8_t *g_glowState = NULL;
static const GlowShader *g_glowNow = NULL;
static int g_glowInPass = 0;

// From the bone hooks: a marker's parent wears shader n (for the next GLOW_MARK_MS).
static void GlowMarkAfter(void *model, int n) {
    g_glowMarkerFiles++;
    void *weapon = *(void **)((char *)model + 0x1CC);
    // Only an item's model (shared +0x20 = its file name): never a whole character.
    if (!IsItemModel(weapon)) {
        g_glowNoWeapon++;
        return;
    }
    DWORD now = GetTickCount();
    int slot = -1;
    for (int i = 0; i < GLOW_MARKS; i++) {
        if (g_glowMarks[i].weapon == weapon) {
            slot = i;
            break;
        }
        if (slot < 0 || (g_glowMarks[slot].weapon && now - g_glowMarks[i].tick > now - g_glowMarks[slot].tick)) {
            slot = i; // the free or stalest one, unless the weapon turns up later
        }
    }
    g_glowMarks[slot].weapon = weapon;
    g_glowMarks[slot].shader = (uint16_t)n;
    g_glowMarks[slot].tick = now;
    g_glowMarked++;
}
static const GlowShader *GlowShaderFor(void *instance) {
    if (!g_glowShaderCount || !IsItemModel(instance)) { // v55: first, every drawn batch asks
        return NULL;
    }
    DWORD now = GetTickCount();
    for (int i = 0; i < GLOW_MARKS; i++) {
        if (g_glowMarks[i].weapon == instance && now - g_glowMarks[i].tick < GLOW_MARK_MS) {
            const GlowShader *s = &g_glowShaders[g_glowMarks[i].shader];
            return s->count ? s : NULL;
        }
    }
    // v37b: the models attached to this one (first child +0x1DC, next +0x1E4): a marker without
    // batches may never get a bone update, so it is looked for here too.
    void *child = *(void **)((char *)instance + 0x1DC);
    g_glowItemBatches++;
    for (int i = 0; child && i < 24; i++) {
        const ModelClass *c = ModelClassOf(child);
        int n = c ? c->glow : 0;
        if (n) {
            g_glowChildFound++;
            const GlowShader *s = &g_glowShaders[n];
            return s->count ? s : NULL;
        }
        child = *(void **)((char *)child + 0x1E4);
    }
    return NULL;
}
static uint32_t GlowArgb(float a, float r, float g, float b) {
    float v[4] = { a, r, g, b };
    uint32_t out = 0;
    for (int i = 0; i < 4; i++) {
        float x = v[i] < 0 ? 0 : v[i] > 1 ? 1 : v[i];
        out = (out << 8) | (uint32_t)(x * 255.0f + 0.5f);
    }
    return out;
}
// Draws the passes of g_glowNow over the primitive the batch just drew.
static void GlowPasses(const void *desc, uint32_t indexed) {
    uint8_t *st = g_glowState;
    const uint8_t *material = *(const uint8_t **)(st + 0x3348);
    if (!material || *(const uint16_t *)(material + 2) > 1) {
        g_glowNotOpaque++;
        return; // only opaque and alpha-keyed batches: no shell over the weapon's own glow cards
    }
    int vs = *(const uint32_t *)(st + 0x32F0) != 0;
    void **programs = NULL;
    uint32_t bones = 0;
    if (vs) {
        const uint8_t *element = *(const uint8_t **)(st + 0x3300);
        const uint8_t *cache = *(const uint8_t **)(st + 0x44);
        if (!element || !cache) {
            return;
        }
        uint32_t id = *(const uint32_t *)(element + 0x38);
        programs = *(void ***)(cache + 0x102C);
        if (!programs || id >= 1800) {
            return;
        }
        bones = (id / 45 / 4) % 5;
    }
    double t = (double)(GetTickCount() % 3600000u) / 1000.0;
    for (int p = 0; p < g_glowNow->count; p++) {
        const GlowPass *pass = &g_glowNow->pass[p];
        void *texture = NULL;
        if (pass->add) {
            texture = pass->texture ? TextureDevice(pass->texture, 1, NULL) : NULL;
            if (!texture) {
                g_glowSkipped++;
                continue;
            }
        }
        void *program = NULL;
        if (vs) {
            program = programs[45 * 4 * bones + (pass->add ? 15 : 0)];
            if (!program) {
                g_glowSkipped++;
                continue;
            }
        }
        float most = pass->r > pass->g ? pass->r : pass->g;
        most = most > pass->b ? most : pass->b;
        int repeats = pass->add && most > 1 ? (int)(most + 0.999f) : 1;
        repeats = repeats > 3 ? 3 : repeats;
        float r = pass->r / repeats, g = pass->g / repeats, b = pass->b / repeats;
        double ou = pass->ru * t, ov = pass->rv * t;
        float u = (float)(ou - floor(ou)), v = (float)(ov - floor(ov));
        RsPush();
        RsSet(0x12, 0);                       // depth write off
        RsSet(0x0F, 0);                       // fog off
        RsSet(0x08, 0);                       // alpha test off
        RsSet(0x07, pass->add ? 10 : 4);      // ONE/ONE, or DST_COLOR/ZERO
        RsSetObject(0x18, NULL);              // stage 1 off
        RsSetObject(0x17, texture);           // stage 0: the layer, or none (the colour alone)
        RsSet(0x1F, 1);                       // texture * colour
        if (vs) {
            float c6[8] = { pass->su, 0, 0, u, 0, pass->sv, 0, v };
            float c28[8] = { r, g, b, 1, 0, 0, 0, 0 };
            RsSetObject(0x3F, NULL);
            RsSetObject(0x40, program);
            ShaderConstants(0, 6, c6, 2);
            ShaderConstants(0, 28, c28, 2);
        } else {
            float m[16] = { pass->su, 0, 0, 0, 0, pass->sv, 0, 0, 0, 0, 1, 0, u, v, 0, 1 };
            RsSet(0x0E, 1);
            RsSet(0x01, GlowArgb(1, 0, 0, 0));
            RsSet(0x02, GlowArgb(1, r, g, b));
            RsSet(0x2F, 0);
            RsSet(0x37, 1);
            XformTexture(0, m);
        }
        for (int i = 0; i < repeats; i++) {
            PrimRenderOne_o(desc, indexed);
        }
        RsPop();
        if (vs) {
            ShaderConstants(0, 6, (const float *)(st + 0x50 + 16 * 6), 2);
            ShaderConstants(0, 28, (const float *)(st + 0x50 + 16 * 28), 2);
        } else {
            XformIdentity(0);
        }
        g_glowDrawn++;
    }
}
static void GAME_FASTCALL PrimRenderOne_h(const void *desc, uint32_t indexed) {
    PrimRenderOne_o(desc, indexed);
    if (g_glowNow && !g_glowInPass) {
        g_glowInPass = 1;
        GlowPasses(desc, indexed);
        g_glowInPass = 0;
        g_glowNow = NULL; // once per batch
    }
}
static void LayerUnits(void);
static int g_layerCount;
static void GAME_THISCALL DrawBatch_h(void *state) {
    if (g_layerCount) {
        LayerUnits();
    }
    const GlowShader *s = g_glowOn && g_glowPrimHooked ? GlowShaderFor(*(void **)((char *)state + 0x3310)) : NULL;
    if (!s) {
        DrawBatch_o(state);
        return;
    }
    g_glowState = (uint8_t *)state;
    g_glowNow = s;
    DrawBatch_o(state);
    g_glowNow = NULL;
    g_glowState = NULL;
}
static void GlowHook(void) {
    static const uint8_t batch[6] = { 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x10 };
    static const uint8_t prim[7] = { 0x52, 0xBA, 0x01, 0x00, 0x00, 0x00, 0xE8 };
    if (memcmp((const void *)FUN_GX_PRIM_RENDER_ONE, prim, sizeof prim) == 0 &&
        MH_CreateHook((LPVOID)FUN_GX_PRIM_RENDER_ONE, (LPVOID)&PrimRenderOne_h, (LPVOID *)&PrimRenderOne_o) == MH_OK) {
        g_glowPrimHooked = MH_EnableHook((LPVOID)FUN_GX_PRIM_RENDER_ONE) == MH_OK ? 1 : 0;
    }
    if (g_glowPrimHooked && memcmp((const void *)FUN_M2_DRAW_BATCH, batch, sizeof batch) == 0 &&
        MH_CreateHook((LPVOID)FUN_M2_DRAW_BATCH, (LPVOID)&DrawBatch_h, (LPVOID *)&DrawBatch_o) == MH_OK) {
        g_glowBatchHooked = MH_EnableHook((LPVOID)FUN_M2_DRAW_BATCH) == MH_OK ? 1 : 0;
    }
}
static float GlowNumber(const char **s) {
    char *end;
    float v = (float)strtod(*s, &end);
    *s = end;
    if (**s == ':') {
        (*s)++;
    }
    return v;
}
static const char *SET_GLOW_USAGE = "Usage: DmorphHelper_SetGlowShader(n 1-512, \"A:texture:su:sv:ru:rv:r:g:b;M:r:g:b\")";
// DmorphHelper_SetGlowShader(n, passes) -> passes kept (0 when a texture is not in the game's files:
// then the glow keeps only its models).
static int GAME_FASTCALL Script_SetGlowShader(void *L) {
    uint32_t n = NumberArg(L, 1, 1, GLOW_SHADERS, SET_GLOW_USAGE);
    if (!LuaIsString(L, 2)) {
        LuaError(L, SET_GLOW_USAGE);
        return 0;
    }
    const char *s = LuaToString(L, 2);
    GlowShader shader;
    memset(&shader, 0, sizeof shader);
    static uint32_t flags = 0;
    if (!flags) {
        ((TexFlags_t)FUN_GX_TEX_FLAGS)(&flags, 3, 1, 1, 0, 0, 0, 1, 0); // filtered, repeating
    }
    while (*s && shader.count < GLOW_PASSES) {
        GlowPass *pass = &shader.pass[shader.count];
        char kind = *s;
        if ((kind != 'A' && kind != 'M') || s[1] != ':') {
            break;
        }
        s += 2;
        if (kind == 'A') {
            char path[128];
            size_t len = strcspn(s, ":;");
            if (len == 0 || len >= sizeof path) {
                break;
            }
            memcpy(path, s, len);
            path[len] = 0;
            s += len;
            if (*s == ':') {
                s++;
            }
            if (!GameSFileExists(path)) {
                shader.count = 0;
                break;
            }
            pass->add = 1;
            pass->texture = GameTextureCreate(path, (void *)TEXTURE_STATUS, flags, 1, 0);
            pass->su = GlowNumber(&s);
            pass->sv = GlowNumber(&s);
            pass->ru = GlowNumber(&s);
            pass->rv = GlowNumber(&s);
            if (!pass->texture) {
                shader.count = 0;
                break;
            }
        }
        pass->r = GlowNumber(&s);
        pass->g = GlowNumber(&s);
        pass->b = GlowNumber(&s);
        shader.count++;
        s += strcspn(s, ";");
        if (*s == ';') {
            s++;
        }
    }
    if (shader.count && !g_glowShaders[n].count) {
        g_glowShaderCount++;
    }
    g_glowShaders[n] = shader;
    LuaPushNumber(L, shader.count);
    return 1;
}
// DmorphHelper_GlowShaders([on]) -> on, hooks (0-2), shaders loaded, marks seen, passes drawn, passes skipped,
// markers found on a drawn model, batches left out (not opaque).
static int GAME_FASTCALL Script_GlowShaders(void *L) {
    if (LuaIsNumber(L, 1)) {
        g_glowOn = LuaToNumber(L, 1) != 0;
    }
    LuaPushNumber(L, g_glowOn);
    LuaPushNumber(L, g_glowBatchHooked + g_glowPrimHooked);
    LuaPushNumber(L, g_glowShaderCount);
    LuaPushNumber(L, g_glowMarked);
    LuaPushNumber(L, g_glowDrawn);
    LuaPushNumber(L, g_glowSkipped);
    LuaPushNumber(L, g_glowChildFound);
    LuaPushNumber(L, g_glowNotOpaque);
    LuaPushNumber(L, g_glowMarkerFiles);
    LuaPushNumber(L, g_glowNoWeapon);
    LuaPushNumber(L, g_glowItemBatches);
    return 11;
}

// Diagnostics (1 Nov: the first test copied nothing): hook installed, updates seen, DMSKIN
// models seen, of those with a parent.
static uint32_t g_skinHooked = 0, g_skinCalls = 0, g_skinNamed = 0, g_skinParented = 0;
// Chain physics (v42, 17 Dec 2026, user: "the weapon chain is bent but stiff, it has no physics ... follow character
// movements"). A held weapon only ever plays its first sequence in 1.12, so chains baked per animation never show.
// wowport (WeapAnim.ChainMark) names a weapon with Retail physics chains "DMCHAIN <b,b,...@x,y,z> ...;<old name>":
// bones root to end, the tip below the last one (bind space). After the game places the weapon's bones (+0x94, scene
// space) each chain is a rope of point masses kept per weapon from frame to frame: pinned at the root bone's pivot,
// gravity along the carrier's down (its bone 0's z axis, so it holds in whatever space the matrices are), air damping,
// fixed link lengths, a bend limit; then each chain bone, and every bone below it, is turned so its link lies along the
// rope. Swings, runs, jumps and turns drag the chain behind and it swings back under gravity.
#define CHAIN_SLOTS 256 // v49: was 64; a raid of swinging shoulders, buckles and weapons is more
#include "ChainSim.h"
#include "HdBody.h"
#include "ChainPose.h"
typedef struct {
    void *model;
    const uint8_t *data;
    DWORD used;
    LARGE_INTEGER t;
    int count, live;
    float wrote[3];
    Chain c[CHAIN_MAX];
    int legs;
    ChainLeg leg[2];
} ChainState;
static ChainState g_chainStates[CHAIN_SLOTS];
static void *g_chainKeys[CHAIN_SLOTS]; // the models again, side by side, so finding one stays quick
static uint32_t g_chainModels = 0, g_chainSteps = 0, g_chainOff = 0, g_chainMidPatched = 0;
static float g_chainLastG[3], g_chainLastT[3];
static volatile LONG g_chainClaim = 0; // v55: ducielperf moves models on three threads at once
static ChainState *ChainStateFor(void *model, const uint8_t *data, uint32_t nb, const char *name) {
    DWORD now = GetTickCount();
    ChainState *free = NULL;
    for (int i = 0; i < CHAIN_SLOTS; i++) {
        if (g_chainKeys[i] == model && g_chainStates[i].model == model && g_chainStates[i].data == data) {
            g_chainStates[i].used = now;
            return &g_chainStates[i];
        }
    }
    while (InterlockedCompareExchange(&g_chainClaim, 1, 0) != 0) {
        Sleep(0);
    }
    for (int i = 0; i < CHAIN_SLOTS; i++) {
        ChainState *s = &g_chainStates[i];
        if (!free || (free->model && (!s->model || now - s->used > now - free->used))) {
            free = s;
        }
    }
    memset(free, 0, sizeof *free);
    free->model = model;
    g_chainKeys[free - g_chainStates] = model;
    free->data = data;
    free->used = now;
    if (ChainParse(name, nb, free->c, &free->count, free->leg, &free->legs) == 0) {
        free->count = 0;
    }
    g_chainModels++;
    InterlockedExchange(&g_chainClaim, 0);
    return free;
}
static void ChainAfter(void *model, const ModelClass *cls) {
    if (g_chainOff || (cls->flags & (MODEL_ITEM | MODEL_CHAIN)) != (MODEL_ITEM | MODEL_CHAIN)) {
        return;
    }
    const uint8_t *data = cls->data, *bones = cls->bones;
    uint32_t nb = cls->boneCount;
    float *mats = *(float **)((char *)model + 0x94);
    if (!bones || !mats) {
        return;
    }
    ChainState *st = ChainStateFor(model, data, nb, cls->chain);
    if (st->count == 0) {
        return;
    }
    #define MAT(b) (mats + (b) * 16)
    if (!ChainLayout(MAT(st->c[0].bone[0]))) {
        return;
    }
    float t0[3];
    ChainAxis(MAT(st->c[0].bone[0]), 3, t0);
    if (st->live && t0[0] == st->wrote[0] && t0[1] == st->wrote[1] && t0[2] == st->wrote[2]) {
        return; // the game did not place the bones again since our write
    }
    LARGE_INTEGER now, freq;
    QueryPerformanceCounter(&now);
    QueryPerformanceFrequency(&freq);
    float dt = st->live ? (float)(now.QuadPart - st->t.QuadPart) / (float)freq.QuadPart : 0;
    st->t = now;
    // down: the carrier's bone 0 z axis (the character stands up along it)
    float g[3] = { 0, 0, -1 };
    void *parent = *(void **)((char *)model + 0x1CC);
    float *pm = parent && !IsItemModel(parent) ? *(float **)((char *)parent + 0x94) : NULL;
    if (pm && !IsBadReadPtr(pm, 64)) {
        ChainDown(pm, g);
    }
    memcpy(g_chainLastG, g, sizeof g);
    memcpy(g_chainLastT, t0, sizeof t0);
    ChainPose(st->c, st->count, bones, mats, nb, g, dt, !st->live || dt <= 0 || dt > 0.5f, 0, NULL, 0);
    g_chainSteps++;
    ChainAxis(MAT(st->c[0].bone[0]), 3, st->wrote);
    st->live = 1;
    #undef MAT
}
// DmorphHelper_ChainPhysics([0|1]) -> on (1/0), chain weapons seen, steps run, down x, y, z, matrix layout (1 row, 0
// column, -1 not seen), last root x, y, z.
static int GAME_FASTCALL Script_ChainPhysics(void *L) {
    if (LuaIsNumber(L, 1)) {
        g_chainOff = LuaToNumber(L, 1) == 0;
        if (g_chainOff) {
            memset(g_chainStates, 0, sizeof g_chainStates);
        }
    }
    LuaPushNumber(L, g_chainOff ? 0 : 1);
    LuaPushNumber(L, g_chainModels);
    LuaPushNumber(L, g_chainSteps);
    for (int i = 0; i < 3; i++) {
        LuaPushNumber(L, g_chainLastG[i]);
    }
    LuaPushNumber(L, g_chainRowVec);
    for (int i = 0; i < 3; i++) {
        LuaPushNumber(L, g_chainLastT[i]);
    }
    LuaPushNumber(L, g_chainMidPatched);
    return 11;
}
// v45 (user 17 Dec: "the glow does not move with the weapon"): 0x714260 computes a model's bones and, in the SAME
// call, places its particle emitters, ribbons and attached models from them. Moving the chain after it returned left
// the glow at the unswung spot. The bone loop ends at 0x715966 (both exits: the loop's jb and the no-bones jbe at
// 0x714527); there ebx = the model, [ebp-0x14] = its M2 data. Those 6 bytes (mov ecx,[ebp-0x14]; mov eax,[ecx+0x54])
// become call ChainBonesStub + nop: the chain moves the bones, then everything after uses the moved ones. The
// after-return hooks still run ChainAfter, which sees its own write and does nothing.
#define CHAIN_BONES_DONE_AT 0x715966

// v46 animation layers (user 17 Dec: "build the camera shakes and AnimKit stuff next"). MoP's AnimKit plays a second
// animation on a bone set while the body keeps its own; AnimLayer.h evaluates the 1.12 M2's sequence for that set and
// overwrites its matrices here, at the end of the game's bone loop, so weapons, particles and attachments follow.
// Layers are kept per unit GUID (any unit, you too); each unit's model is unit+0xD8 (0x5FE2F0 uses it the same way),
// looked up again every 100 ms, so a rebuilt model is found and a gone one simply matches nothing.
#include "AnimLayer.h"
#define LAYER_MAX 12
#define LAYER_FADE_MS 150.0f
#define UNIT_MODEL 0xD8
typedef struct {
    uint32_t guid[2];
    uint32_t anim, part, loop;
    float speed;
    DWORD started;
    void *model;           // the unit's model at the last look-up
    const uint8_t *data;   // the M2 the set below was made from
    int seq, n;
    uint32_t start, end;
    uint16_t set[AL_MAX_BONES];
    int over;              // played out: taken off by the game's own thread
} AnimLayerState;
static AnimLayerState g_layers[LAYER_MAX];
static int g_layerCount = 0;
static uint32_t g_layerFrames = 0;
static DWORD g_layerLookup = 0, g_gameThread = 0; // v55: the game's list of units is only safe to read on its own thread
// AnimKitBoneSet 1-9 (MoP) -> 1.12 key bone: Upper Body, Right/Left Shoulder, Head, Right/Left Arm, Right/Left Hand, Jaw
static const int LAYER_KEY_BONE[10] = { -1, 4, 3, 2, 6, 1, 0, 8, 13, 7 };
static void GameThreadIs(void) { // the one that loads the game's Lua functions
    g_gameThread = GetCurrentThreadId();
}
static void *LayerModelOf(const uint32_t *guid) {
    void *unit = ObjectPtr(TYPEMASK_UNIT, NULL, ((uint64_t)guid[1] << 32) | guid[0], 0);
    if (!unit || IsBadReadPtr((char *)unit + UNIT_MODEL, 4)) {
        return NULL;
    }
    return *(void **)((char *)unit + UNIT_MODEL);
}
static void LayerRemove(int i) {
    g_layers[i] = g_layers[--g_layerCount];
}
// Sets up the bone list for the model's current M2. -> 1, or 0 when the model can't play it (no such animation or part).
static int LayerPrepare(AnimLayerState *ly, void *model, const uint8_t *data) {
    ly->data = data;
    ly->n = 0;
    uint32_t nb = *(const uint32_t *)(data + 0x34);
    const uint8_t *bones = M2Array(data, 0x38);
    if (!bones || nb == 0 || nb > AL_MAX_BONES || IsBadReadPtr(bones, nb * AL_BONE_SIZE)) {
        return 0;
    }
    float *mats = *(float **)((char *)model + 0x94);
    if (!mats || IsBadReadPtr(mats, nb * 64)) {
        return 0;
    }
    ly->seq = AL_FindSequence(data, ly->anim, &ly->start, &ly->end);
    int root = AL_KeyBone(data, LAYER_KEY_BONE[ly->part]);
    if (ly->seq < 0 || root < 0) {
        return 0;
    }
    ly->n = AL_BoneSet(data, root, ly->set, AL_MAX_BONES);
    return ly->n > 0;
}
static void LayerUnits(void) { // at most ten times a second
    DWORD now = GetTickCount();
    if (now - g_layerLookup > 100 && GetCurrentThreadId() == g_gameThread) {
        g_layerLookup = now;
        for (int i = 0; i < g_layerCount; i++) {
            if (g_layers[i].over) {
                LayerRemove(i--);
                continue;
            }
            g_layers[i].model = LayerModelOf(g_layers[i].guid);
        }
    }
}
static void AnimLayerAfter(void *model, const uint8_t *data) {
    if (g_layerCount == 0) {
        return;
    }
    if (!g_glowBatchHooked) {
        LayerUnits(); // else the drawing does it
    }
    DWORD now = GetTickCount();
    for (int i = 0; i < g_layerCount; i++) {
        AnimLayerState *ly = &g_layers[i];
        if (ly->model != model || ly->over) {
            continue;
        }
        if (ly->data != data && !LayerPrepare(ly, model, data)) {
            continue; // this model can't play it (a morph without the animation): kept for when it can
        }
        float real = (float)(now - ly->started);
        float ms = real * ly->speed;
        uint32_t len = ly->end > ly->start ? ly->end - ly->start : 1;
        float weight = real < LAYER_FADE_MS ? real / LAYER_FADE_MS : 1.0f;
        uint32_t at;
        if (ly->loop) {
            at = (uint32_t)ms % len;
        } else if (ms >= (float)len) {
            float out = (ms - (float)len) / ly->speed;
            if (out >= LAYER_FADE_MS) {
                ly->over = 1;
                continue;
            }
            weight *= 1.0f - out / LAYER_FADE_MS;
            at = len - 1;
        } else {
            at = (uint32_t)ms;
        }
        AL_Apply(data, *(float **)((char *)model + 0x94), ly->set, ly->n, ly->seq, ly->start, at, weight);
        g_layerFrames++;
    }
}

__attribute__((used)) static void ChainBonesDone(void *model) __asm__("DmorphHelper_ChainBonesDone");
static void ChainBonesDone(void *model) {
    const ModelClass *c = ModelClassOf(model);
    if (c && c->data) {
        AnimLayerAfter(model, c->data);
        ChainAfter(model, c);
    }
}

// DmorphHelper_AnimLayer(unit or GUID, animationID, part 1-9 [, speed 0.1-5 [, loop 0|1]]) -> 1 playing, 0 when the
//   unit's model can't (no such animation or part); parts are MoP's AnimKitBoneSet: 1 upper body, 2 right shoulder,
//   3 left shoulder, 4 head, 5 right arm, 6 left arm, 7 right hand, 8 left hand, 9 jaw. One layer per unit and part.
// DmorphHelper_AnimLayer(unit) -> layers taken off that unit. DmorphHelper_AnimLayer() -> layers playing, frames drawn,
//   1 when the bone-loop patch is in (else layers are drawn after the game placed particles and attachments).
#define ANIM_LAYER_USAGE "Usage: DmorphHelper_AnimLayer(unit, animationID, part 1-9[, speed 0.1-5[, loop 0|1]])"
static int GAME_FASTCALL Script_AnimLayer(void *L) {
    if (!LuaIsString(L, 1)) {
        LuaPushNumber(L, g_layerCount);
        LuaPushNumber(L, g_layerFrames);
        LuaPushNumber(L, g_chainMidPatched);
        return 3;
    }
    const char *s = LuaToString(L, 1);
    uint32_t guid[2];
    if (!ParseGuid(s, guid)) {
        uint64_t g = GetGUIDFromName(s);
        guid[0] = (uint32_t)g;
        guid[1] = (uint32_t)(g >> 32);
    }
    if (!guid[0] && !guid[1]) {
        LuaError(L, "Unit not found.");
        return 0;
    }
    if (!LuaIsNumber(L, 2)) {
        int removed = 0;
        for (int i = 0; i < g_layerCount; i++) {
            if (g_layers[i].guid[0] == guid[0] && g_layers[i].guid[1] == guid[1]) {
                LayerRemove(i--);
                removed++;
            }
        }
        LuaPushNumber(L, removed);
        return 1;
    }
    AnimLayerState ly;
    memset(&ly, 0, sizeof ly);
    memcpy(ly.guid, guid, sizeof ly.guid);
    ly.anim = NumberArg(L, 2, 0, 505, ANIM_LAYER_USAGE);
    ly.part = NumberArg(L, 3, 1, 9, ANIM_LAYER_USAGE);
    ly.speed = 1.0f;
    if (LuaIsNumber(L, 4)) {
        double v = LuaToNumber(L, 4);
        ly.speed = (float)(v < 0.1 ? 0.1 : v > 5 ? 5 : v);
    }
    ly.loop = LuaIsNumber(L, 5) && LuaToNumber(L, 5) != 0;
    ly.started = GetTickCount();
    ly.model = LayerModelOf(guid);
    const uint8_t *data = ly.model ? M2Data(ly.model) : NULL;
    if (data && !LayerPrepare(&ly, ly.model, data)) {
        LuaPushNumber(L, 0);
        return 1;
    }
    int slot = g_layerCount;
    for (int i = 0; i < g_layerCount; i++) {
        if (g_layers[i].guid[0] == guid[0] && g_layers[i].guid[1] == guid[1] && g_layers[i].part == ly.part) {
            slot = i;
        }
    }
    if (slot == LAYER_MAX) {
        LayerRemove(0); // the oldest goes
        slot = g_layerCount;
    }
    g_layers[slot] = ly;
    if (slot == g_layerCount) {
        g_layerCount++;
    }
    LuaPushNumber(L, 1);
    return 1;
}
__attribute__((naked)) static void ChainBonesStub(void) {
    __asm__ volatile(
        "pushal\n\t"
        "pushfl\n\t"
        "mov 0x30(%ebx), %eax\n\t" // v55: the file's own head again (PieceHead)
        "mov 0x130(%eax), %eax\n\t"
        "mov %eax, -0x14(%ebp)\n\t"
        "push %ebx\n\t"
        "call DmorphHelper_ChainBonesDone\n\t"
        "add $4, %esp\n\t"
        "popfl\n\t"
        "popal\n\t"
        "mov -0x14(%ebp), %ecx\n\t"
        "mov 0x54(%ecx), %eax\n\t"
        "ret\n\t");
}
static void PatchChainBones(void) {
    static BOOL tried = FALSE;
    if (tried) {
        return;
    }
    tried = TRUE;
    static const uint8_t stock[6] = { 0x8B, 0x4D, 0xEC, 0x8B, 0x41, 0x54 };
    g_chainMidPatched = WriteCall(CHAIN_BONES_DONE_AT, stock, sizeof stock, (void *)&ChainBonesStub) ? 1 : 0;
}
#include "VariantModel.h"
#include "ModelPlace.h"
#include "SpellPoints.h"
// CM2Cache's "get model" (0x706A50, only on the game's own thread): open the file (0x706AFD), take the file's name for the cache
// (0x706B35, kept at shared+0x20); the pictures are made when the file has arrived (0x71DA72: ecx = name, ebx = shared).
#define VARIANT_OPEN_AT 0x706AFD
#define VARIANT_NAME_AT 0x706B35
#define VARIANT_PICTURE_AT 0x71DA72
// v50: the one call (0x71D663) of the step that picks the view and builds its batches (0x71D6C0, thiscall shared; +0x130 the file, pointers done).
#define VARIANT_PARTS_AT 0x71D663
static char g_variantName[260];
static int g_variantOn = 0;
static uint32_t g_variantModels = 0, g_variantPictures = 0, g_variantParts = 0, g_variantPlaced = 0;
static int __stdcall VariantOpen(void *archive, const char *name, uint32_t flags, void **file) {
    char plain[260], mark[2];
    float place[8];
    g_variantName[0] = 0;
    if (name && (PlaceStrip(name, plain, sizeof plain, place) || VariantStrip(name, plain, sizeof plain, mark))) {
        int ok = ((int(__stdcall *)(void *, const char *, uint32_t, void **))0x6477C0)(archive, plain, flags, file);
        if (ok) {
            strcpy(g_variantName, name);
            g_variantModels++;
        }
        return ok;
    }
    return ((int(__stdcall *)(void *, const char *, uint32_t, void **))0x6477C0)(archive, name, flags, file);
}
static int __stdcall VariantFileName(void *file, char *out, uint32_t size) {
    if (g_variantName[0] && strlen(g_variantName) < size) {
        strcpy(out, g_variantName);
        g_variantName[0] = 0;
        return 1;
    }
    return ((int(__stdcall *)(void *, char *, uint32_t))0x6487B0)(file, out, size);
}
__attribute__((used)) static const char *VariantPictureFor(const char *shared, const char *name) __asm__("DmorphHelper_VariantPicture");
static const char *VariantPictureFor(const char *shared, const char *name) {
    static char out[260];
    char mark[2];
    if (shared && VariantStrip(shared + 0x20, NULL, 260, mark) && name && VariantPicture(name, mark, out, sizeof out) && GameSFileExists(out)) {
        g_variantPictures++;
        return out;
    }
    return name;
}
__attribute__((naked)) static void VariantPictureStub(void) {
    __asm__ volatile(
        "push %edx\n\t"
        "push %ecx\n\t"
        "push %ebx\n\t"
        "call DmorphHelper_VariantPicture\n\t"
        "add $8, %esp\n\t"
        "mov %eax, %ecx\n\t"
        "pop %edx\n\t"
        "mov $0x449D90, %eax\n\t"
        "jmp *%eax\n\t");
}
// Creature and character models without spell hands or chest point get them (SpellPoints.h). One room per file name, used again when the game
// loads the file again.
static uint32_t g_spellPointed = 0;
static void GiveSpellPoints(const char *name, uint8_t *data, uint32_t size) {
    typedef struct Kept {
        struct Kept *next;
        char name[260];
        SpellPointsRoom room;
    } Kept;
    static Kept *kept[256];
    if (_strnicmp(name, "creature\\", 9) != 0 && _strnicmp(name, "character\\", 10) != 0) {
        return;
    }
    if (strlen(name) >= 260 || !SpellPointsLack(data, size, (uint32_t)(uintptr_t)data)) {
        return;
    }
    uint32_t h = 0;
    for (const char *c = name; *c; c++) {
        h = h * 31 + (uint8_t)(*c | 32);
    }
    Kept *k = kept[h & 255];
    while (k && _stricmp(k->name, name) != 0) {
        k = k->next;
    }
    if (!k) {
        k = (Kept *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(Kept));
        if (!k) {
            return;
        }
        strcpy(k->name, name);
        k->next = kept[h & 255];
        kept[h & 255] = k;
    }
    uint32_t list = 0, points = SpellPointsMake(data, size, (uint32_t)(uintptr_t)data, &k->room, &list);
    if (points) {
        uint32_t to[4] = { points, (uint32_t)(uintptr_t)k->room.points, list, (uint32_t)(uintptr_t)k->room.list };
        memcpy(data + 0x104, to, 16);
        g_spellPointed++;
    }
}
static int GAME_FASTCALL VariantBuild(char *shared) {
    char mark[2];
    float place[8];
    const uint8_t *data = shared ? *(const uint8_t **)(shared + 0x130) : NULL;
    if (data && PlaceStrip(shared + 0x20, NULL, 260, place)) {
        PlaceModel((uint8_t *)data, *(const uint32_t *)(shared + 0x134), (uint32_t)(uintptr_t)data, place); // v50, worn looks placed per body
        g_variantPlaced++;
    }
    if (data) {
        GiveSpellPoints(shared + 0x20, (uint8_t *)data, *(const uint32_t *)(shared + 0x134));
    }
    if (data && VariantStrip(shared + 0x20, NULL, 260, mark)) {
        uint32_t views = *(const uint32_t *)(data + 0x4C);
        uint8_t *view = *(uint8_t **)(data + 0x50);
        for (uint32_t i = 0; view && i < views && i < 8; i++, view += 44) {
            uint32_t subs = *(uint32_t *)(view + 0x18), count = *(uint32_t *)(view + 0x20);
            uint8_t *sub = *(uint8_t **)(view + 0x1C), *batches = *(uint8_t **)(view + 0x24);
            if (!sub || !batches || count > 4096 || subs > 4096) {
                continue;
            }
            uint32_t left = VariantBatches(mark, batches, count, sub, subs);
            if (left != count) {
                *(uint32_t *)(view + 0x20) = left;
                g_variantParts += count - left;
            }
        }
    }
    return ((int(GAME_FASTCALL *)(char *))0x71D6C0)(shared);
}
static void PatchVariantModels(void) {
    static BOOL tried = FALSE;
    if (tried) {
        return;
    }
    tried = TRUE;
    static const uint8_t open[5] = { 0xE8, 0xBE, 0x0C, 0xF4, 0xFF }, name[5] = { 0xE8, 0x76, 0x1C, 0xF4, 0xFF }, picture[5] = { 0xE8, 0x19, 0xC3, 0xD2, 0xFF },
                         parts[5] = { 0xE8, 0x58, 0x00, 0x00, 0x00 };
    if (memcmp((const void *)VARIANT_OPEN_AT, open, 5) != 0 || memcmp((const void *)VARIANT_NAME_AT, name, 5) != 0 ||
        memcmp((const void *)VARIANT_PICTURE_AT, picture, 5) != 0 || memcmp((const void *)VARIANT_PARTS_AT, parts, 5) != 0) {
        return; // all four or none
    }
    g_variantOn = WriteCall(VARIANT_PICTURE_AT, picture, 5, (void *)&VariantPictureStub) &&
                  WriteCall(VARIANT_NAME_AT, name, 5, (void *)&VariantFileName) &&
                  WriteCall(VARIANT_PARTS_AT, parts, 5, (void *)&VariantBuild) &&
                  WriteCall(VARIANT_OPEN_AT, open, 5, (void *)&VariantOpen);
}
// DmorphHelper_GlowVariants() -> on (1/0), models opened for another colour, glow pictures swapped, layers of hidden parts left out,
// looks placed for a body, models given spell points.
static int GAME_FASTCALL Script_GlowVariants(void *L) {
    LuaPushNumber(L, (double)g_variantOn);
    LuaPushNumber(L, (double)g_variantModels);
    LuaPushNumber(L, (double)g_variantPictures);
    LuaPushNumber(L, (double)g_variantParts);
    LuaPushNumber(L, (double)g_variantPlaced);
    LuaPushNumber(L, (double)g_spellPointed);
    return 6;
}

// v49 (24 Dec 2026, user: "build the swinging cloth trial"): buckles whose cloth, chains and pouches hang. The piece has
// the body's bones, then its own (parents first): those start where their parent is, then swing like a weapon's chain,
// in front of the wearer's legs. Both hooks come here in one frame; the second only puts the same swing back.
static uint32_t g_clothPieces = 0;
static void SkinChain(void *model, const ModelClass *cls, void *parent, uint32_t pn) {
    const uint8_t *data = cls->data, *bones = cls->bones;
    uint32_t nb = cls->boneCount;
    float *mats = *(float **)((char *)model + 0x94), *pm = *(float **)((char *)parent + 0x94);
    if (!bones || !mats || !pm) {
        return;
    }
    ChainState *st = ChainStateFor(model, data, nb, cls->chain);
    uint32_t own = pn; // its own bones start at the lowest chain bone, also on a body that has more bones
    for (int i = 0; i < st->count; i++) {
        for (int k = 0; k < st->c[i].n; k++) {
            own = st->c[i].bone[k] < own ? st->c[i].bone[k] : own;
        }
    }
    ChainFollow(bones, mats, own, nb); // also with the swinging switched off
    if (g_chainOff) {
        st->live = 0;
        return;
    }
    if (st->count == 0 || !ChainLayout(mats)) {
        return;
    }
    LARGE_INTEGER now, freq;
    QueryPerformanceCounter(&now);
    QueryPerformanceFrequency(&freq);
    float dt = st->live ? (float)(now.QuadPart - st->t.QuadPart) / (float)freq.QuadPart : 0;
    int again = st->live && dt < 0.0015f;
    if (!again) {
        st->t = now;
    }
    float g[3] = { 0, 0, -1 };
    ChainDown(pm, g);
    ChainPose(st->c, st->count, bones, mats, nb, g, dt, !st->live || dt > 0.5f, again, st->leg, st->legs);
    st->live = 1;
    g_clothPieces++;
}
static uint32_t g_hdBodies = 0; // pieces that followed an HD body
static uint32_t g_animHooked = 0, g_animCalls = 0, g_pieceShort = 0, g_piecePatched = 0;
// The bones a piece takes over from its wearer. -> their number (0: it takes none), *hd the HD body they are turned from.
static uint32_t PieceWearer(void *model, const ModelClass *c, void **parent, const HdBody **hd) {
    *parent = *(void **)((char *)model + 0x1CC);
    const ModelClass *p = ModelClassOf(*parent);
    *hd = NULL;
    if (!p || !p->data) {
        return 0;
    }
    uint32_t pn = *(const uint32_t *)(p->data + 0x34);
    void *dst = *(void **)((char *)model + 0x94), *src = *(void **)((char *)*parent + 0x94);
    if (!dst || !src || c->boneCount == 0 || pn == 0) {
        return 0;
    }
    if (p->body && ChainLayout((const float *)src)) { // v54: the HD pack's bodies have other bones
        *hd = p->body;
        return p->body->own;
    }
    return pn;
}
static void SkinAfter(void *model) {
    const ModelClass *c = ModelClassOf(model);
    if (!c) {
        return;
    }
    if (c->glow) {
        GlowMarkAfter(model, c->glow);
    }
    if (!c->data) {
        return;
    }
    if (!g_chainMidPatched) { // no bone-loop patch: at least the body and the chains move
        AnimLayerAfter(model, c->data);
        ChainAfter(model, c);
    }
    if (!(c->flags & MODEL_PIECE)) {
        return;
    }
    g_skinNamed++;
    void *parent;
    const HdBody *hd;
    uint32_t pn = PieceWearer(model, c, &parent, &hd);
    g_skinParented += parent != NULL;
    if (!pn) {
        return;
    }
    void *dst = *(void **)((char *)model + 0x94), *src = *(void **)((char *)parent + 0x94);
    if (hd) {
        HdBodyFollow(hd, (float *)dst, c->boneCount, (const float *)src, g_chainRowVec);
        g_hdBodies++;
    } else {
        memcpy(dst, src, 64 * (c->boneCount < pn ? c->boneCount : pn));
    }
    if (c->flags & MODEL_SWING) {
        SkinChain(model, c, parent, pn);
    }
    g_skinCopies++;
}
// v55 (user: "make this fast as possible"): a 3D armour piece has all bones of its wearer's body, 120 to 250, and the game worked
// out every one of them each frame only for SkinAfter to put the wearer's over them. Its bone loop (0x714530-0x715960)
// reads three fields of the file's head: 0x20 the sequences, 0x34 how many bones, 0x38 the bones. A piece whose bones
// are all replaced and that carries nothing on them gets a head that says one bone (ModelClass.one); bone 0 is still
// worked out, its clock also runs the colours and moving pictures. ChainBonesStub gives the real head back at the end.
#define PIECE_BONES_AT 0x71451C // mov edi,[edi+0x34]; cmp edi,esi
__attribute__((used)) static const void *PieceHead(void *model, const uint8_t *data) __asm__("DmorphHelper_PieceHead");
static const void *PieceHead(void *model, const uint8_t *data) {
    const ModelClass *c = ModelClassOf(model);
    if (!c || (c->flags & (MODEL_PIECE | MODEL_PLAIN)) != (MODEL_PIECE | MODEL_PLAIN) || c->data != data ||
        *(void **)((char *)model + 0x1DC)) { // something hangs on it
        return data;
    }
    void *parent;
    const HdBody *hd;
    uint32_t pn = PieceWearer(model, c, &parent, &hd);
    // (a swinging piece's own bones start from the wearer's: SkinChain)
    if (!pn || (c->boneCount > pn && !((c->flags & MODEL_SWING) && c->rootsTo <= pn))) {
        return data;
    }
    g_pieceShort++;
    return c->one;
}
__attribute__((naked)) static void PieceHeadStub(void) {
    __asm__ volatile(
        "push %edi\n\t"
        "push %ebx\n\t"
        "call DmorphHelper_PieceHead\n\t"
        "add $8, %esp\n\t"
        "mov %eax, -0x14(%ebp)\n\t"
        "mov 0x34(%eax), %edi\n\t"
        "cmp %esi, %edi\n\t"
        "ret\n\t");
}
static void PatchPieceBones(void) {
    static BOOL tried = FALSE;
    static const uint8_t stock[5] = { 0x8B, 0x7F, 0x34, 0x3B, 0xFE };
    if (tried || !g_animHooked || !g_chainMidPatched) { // the head is given back by the one, the bones are filled by the other
        return;
    }
    tried = TRUE;
    g_piecePatched = WriteCall(PIECE_BONES_AT, stock, sizeof stock, (void *)&PieceHeadStub) ? 1 : 0;
}
static void GAME_THISCALL M2UpdateBones_h(void *model) {
    M2UpdateBones_o(model);
    g_skinCalls++;
    if (g_animCalls && g_chainMidPatched) {
        return; // v55: it goes through 0x714260 itself, where all is done already; here it was done a second time
    }
    SkinAfter(model);
}
// 0x714260 animates one model (thiscall: placement matrix, scale, position, alpha; ret 0x10);
// children attached to a model may be animated from their parent's update through it alone.
#define FUN_M2_ANIMATE 0x714260
typedef void(GAME_THISCALL *M2Animate_t)(void *model, void *a, void *b, void *c, uint32_t d);
static M2Animate_t M2Animate_o = NULL;
static void GAME_THISCALL M2Animate_h(void *model, void *a, void *b, void *c, uint32_t d) {
    M2Animate_o(model, a, b, c, d);
    g_animCalls++;
    SkinAfter(model);
}
// -> copies, hook installed (1/0), bone updates seen, DMSKIN updates, DMSKIN updates with a
// parent, animate hook installed (1/0), animate calls seen.
static int GAME_FASTCALL Script_GetSkinCopies(void *L) {
    LuaPushNumber(L, g_skinCopies);
    LuaPushNumber(L, g_skinHooked);
    LuaPushNumber(L, g_skinCalls);
    LuaPushNumber(L, g_skinNamed);
    LuaPushNumber(L, g_skinParented);
    LuaPushNumber(L, g_animHooked);
    LuaPushNumber(L, g_animCalls);
    LuaPushNumber(L, g_piecePatched); // v55
    LuaPushNumber(L, g_pieceShort);
    return 9;
}

static void InstallHook(void) {
    if (MH_Initialize() != MH_OK) {
        return;
    }
#ifndef DMORPH_DIAG
    QuietHook(); // v26: the pop log sees every rebuild of you from the start
#endif
    {
        static const uint8_t stock[9] = { 0x55, 0x8B, 0xEC, 0x83, 0xEC, 0x58, 0x53, 0x8B, 0xD9 };
        if (memcmp((const void *)FUN_M2_UPDATE_BONES, stock, sizeof stock) == 0 &&
            MH_CreateHook((LPVOID)FUN_M2_UPDATE_BONES, (LPVOID)&M2UpdateBones_h, (LPVOID *)&M2UpdateBones_o) == MH_OK) {
            g_skinHooked = MH_EnableHook((LPVOID)FUN_M2_UPDATE_BONES) == MH_OK ? 1 : 0;
        }
        static const uint8_t animate[9] = { 0x55, 0x8B, 0xEC, 0x81, 0xEC, 0x9C, 0x01, 0x00, 0x00 };
        if (memcmp((const void *)FUN_M2_ANIMATE, animate, sizeof animate) == 0 &&
            MH_CreateHook((LPVOID)FUN_M2_ANIMATE, (LPVOID)&M2Animate_h, (LPVOID *)&M2Animate_o) == MH_OK) {
            g_animHooked = MH_EnableHook((LPVOID)FUN_M2_ANIMATE) == MH_OK ? 1 : 0;
        }
        if (g_skinHooked || g_animHooked) {
            GlowHook(); // the markers are seen through the bone hooks
        }
    }
    if (MH_CreateHook((LPVOID)FUN_LOAD_SCRIPT_FUNCTIONS, (LPVOID)&LoadScriptFunctions_h,
                      (LPVOID *)&LoadScriptFunctions_o) == MH_OK) {
        MH_EnableHook((LPVOID)FUN_LOAD_SCRIPT_FUNCTIONS);
    }
    // Without them DmorphHelper_SetOwnRace says so; everything else still works.
    if (MH_CreateHook((LPVOID)FUN_CHAT_MESSAGE_HANDLER, (LPVOID)&ChatHandler_h,
                      (LPVOID *)&ChatHandler_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_CHAT_MESSAGE_HANDLER) != MH_OK) {
        ChatHandler_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_BUILD_BASE_REPUTATION, (LPVOID)&BuildReputation_h,
                      (LPVOID *)&BuildReputation_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_BUILD_BASE_REPUTATION) != MH_OK) {
        BuildReputation_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_TAXI_BUILD_ROUTES, (LPVOID)&TaxiBuildRoutes_h,
                      (LPVOID *)&TaxiBuildRoutes_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_TAXI_BUILD_ROUTES) != MH_OK) {
        TaxiBuildRoutes_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_SKILL_RACE_CLASS_INFO, (LPVOID)&SkillRaceClass_h,
                      (LPVOID *)&SkillRaceClass_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_SKILL_RACE_CLASS_INFO) != MH_OK) {
        SkillRaceClass_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_SKILL_RACE_CLASS_FIND, (LPVOID)&SkillRaceClassFind_h,
                      (LPVOID *)&SkillRaceClassFind_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_SKILL_RACE_CLASS_FIND) != MH_OK) {
        SkillRaceClassFind_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_CWEATHER_SET_WEATHER, (LPVOID)&SetWeather_h, (LPVOID *)&SetWeather_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_CWEATHER_SET_WEATHER) != MH_OK) {
        SetWeather_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_PLAY_WEATHER_SOUND, (LPVOID)&WeatherSound_h, (LPVOID *)&WeatherSound_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_PLAY_WEATHER_SOUND) != MH_OK) {
        WeatherSound_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_GAME_TIME_MINUTES, (LPVOID)&GameTimeMinutes_h, (LPVOID *)&GameTimeMinutes_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_GAME_TIME_MINUTES) != MH_OK) {
        GameTimeMinutes_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_GAME_TIME_DAY_PROGRESS, (LPVOID)&GameTimeProgress_h, (LPVOID *)&GameTimeProgress_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_GAME_TIME_DAY_PROGRESS) != MH_OK) {
        GameTimeProgress_o = NULL;
    }
    if (MH_CreateHook((LPVOID)FUN_DBCACHE_ITEM_STATS_GET_RECORD, (LPVOID)&GetItemRecord_h, (LPVOID *)&GetItemRecord_o) != MH_OK ||
        MH_EnableHook((LPVOID)FUN_DBCACHE_ITEM_STATS_GET_RECORD) != MH_OK) {
        GetItemRecord_o = NULL;
    }
#ifdef DMORPH_DIAG
    DiagInstall();
#endif
}

// HD switch (1 Jan 2027, TEST): turns the HD packs on and off while you play (hdswitch/HdSwitch.c, from OctoWoW HD Switch,
// MIT). Only with DmorphHelper_HDSwitch.txt next to WoW.exe, and never beside HD Switch's own HDToggle.dll.
#include "RowGuard.h"
#include "MissingMips.h"
int HdSwitchStart(HMODULE self, int minScale);
extern void (*HdTablesHook)(int done);
static int g_rowGuards = 0, g_hdSwitch = 0; // 0 off, 1 on, 2 HDToggle.dll is there, 3 its hooks didn't fit
static void HdSwitchMaybe(HMODULE self) {
    char path[MAX_PATH];
    DWORD n = GetModuleFileNameA(NULL, path, MAX_PATH);
    char *slash = n && n < MAX_PATH ? strrchr(path, '\\') : NULL;
    if (!slash || (size_t)(slash - path) + 30 >= MAX_PATH) {
        return;
    }
    strcpy(slash + 1, "DmorphHelper_HDSwitch.txt");
    if (GetFileAttributesA(path) == INVALID_FILE_ATTRIBUTES) {
        return;
    }
    if (GetModuleHandleA("HDToggle.dll")) {
        g_hdSwitch = 2;
        return;
    }
    HdTablesHook = HornsAroundSwitch;
    g_hdSwitch = HdSwitchStart(self, g_hdSkin ? 1 : 0) ? 1 : 3;
}
// DmorphHelper_GetHdSwitch() -> state, guarded places, rows missing, then site/race/sex/colour of the first one
static int GAME_FASTCALL Script_GetHdSwitch(void *L) {
    LuaPushNumber(L, g_hdSwitch);
    LuaPushNumber(L, g_rowGuards);
    LuaPushNumber(L, g_rowMissing);
    for (int i = 0; i < 4; i++) {
        LuaPushNumber(L, g_rowWho[0][i]);
    }
    return 7;
}

static BOOL Ready(void) {
    return GetModuleHandleA("VanillaHelpers.dll") && VanillaHelpersHooked();
}

// VanillaFixes loads the DLLs in dlls.txt one after another before the game
// runs. If VanillaHelpers comes later in the list, wait for it and its hooks
// (the game only loads its UI's functions well after starting).
static DWORD WINAPI WaitForVanillaHelpers(LPVOID unused) {
    (void)unused;
    for (int i = 0; i < 600; i++) {
        if (Ready()) {
            InstallHook();
            return 0;
        }
        Sleep(100);
    }
    return 0;
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(instance);
        if (!GameLooksRight()) {
            return TRUE;
        }
        // Before anything else: the skin size can only change before the game sets it up.
        // v48: neither without VanillaHelpers: the HD skin can crash without its paint check, and the packs' double-size
        // pictures need the HD skin. The game then looks as it always did.
        if (VanillaHelpersComing()) {
            HdSkinStart();
            ArchiveStart();
        } else {
            NoVanillaHelpersLog();
        }
        g_rowGuards = RowGuardStart();
        MissingMipsStart(); // pictures without their smaller copies stay whole after a graphics restart
        HdSwitchMaybe(instance);
        if (Ready()) {
            InstallHook();
        } else {
            HANDLE thread = CreateThread(NULL, 0, WaitForVanillaHelpers, NULL, 0, NULL);
            if (thread) {
                CloseHandle(thread);
            }
        }
    }
    // Never stop the game from starting: without the hook, DMorph just says
    // the helper isn't loaded.
    return TRUE;
}
