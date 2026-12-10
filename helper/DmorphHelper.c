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

#include "MinHook.h"

#define GAME_FASTCALL __attribute__((fastcall))
#define GAME_THISCALL __attribute__((thiscall))

#define HELPER_VERSION 31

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
#define PLAYER_BYTES 0xC1
#define PLAYER_BYTES_2 0xC2
#define PLAYER_VISIBLE_ITEM_1_0 0x104 // item ID, then 7 enchant IDs (permanent, temporary, ...)
#define VISIBLE_ITEM_STRIDE 0xC
// PLAYER_AMMO_ID (UNIT_END 0xBC + 0x40D), only in your own player's fields.
#define PLAYER_AMMO_ID 0x4C9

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
static void *PlayerArg(void *L, int index, const char *usage) {
    if (!LuaIsString(L, index)) {
        LuaError(L, usage);
        return NULL;
    }
    uint64_t guid = GetGUIDFromName(LuaToString(L, index));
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
    return g_ownRace && GetActivePlayer() == g_ownGuid ? g_ownRace : 0;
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

static void *GAME_FASTCALL SkillRaceClass_h(uint32_t race, uint32_t cls, uint32_t skill) {
    return SkillRaceClass_o(LookupRace(race), cls, skill);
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
static const char *SET_RACE_USAGE = "Usage: DmorphHelper_SetRace(unit, race 1-20)";
static const char *OWN_RACE_USAGE = "Usage: DmorphHelper_SetOwnRace(race 0-20)";
static const char *REBUILD_USAGE = "Usage: DmorphHelper_Rebuild(unit)";

static int GAME_FASTCALL Script_GetRace(void *L) {
    void *unit = PlayerArg(L, 1, RACE_USAGE);
    LuaPushNumber(L, Fields(unit)[UNIT_FIELD_BYTES_0] & 0xFF);
    return 1;
}

// Writes a race byte without rebuilding the model.
static int GAME_FASTCALL Script_SetRace(void *L) {
    void *unit = PlayerArg(L, 1, SET_RACE_USAGE);
    WriteRace(unit, NumberArg(L, 2, 1, 20, SET_RACE_USAGE));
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
static const char *AURA_USAGE = "Usage: DmorphHelper_SetAura(unit, index 0-47, spellID or 0)";
static int GAME_FASTCALL Script_SetAura(void *L) {
    void *unit = PlayerArg(L, 1, AURA_USAGE);
    uint32_t index = NumberArg(L, 2, 0, 47, AURA_USAGE);
    uint32_t spell = NumberArg(L, 3, 0, 2147483647.0, AURA_USAGE);
    if (!unit) {
        return 0;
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
#define MAX_VIRTUAL_ITEMS 131072
#define VIRTUAL_HASH_SIZE 262144               // a power of two, twice the most items
typedef struct {
    uint32_t id, templateId, displayId, sheath; // displayId / sheath 0: the template's
    uint8_t *record;                      // our copy, made when the game first asks; kept
} VirtualItem;
static VirtualItem g_virtual[MAX_VIRTUAL_ITEMS];
static int g_virtualCount = 0;
static uint32_t g_virtualMin = 0xFFFFFFFF, g_virtualMax = 0; // quick test before looking up
static uint32_t g_virtualHash[VIRTUAL_HASH_SIZE];            // item index + 1, 0 = empty

static VirtualItem *FindVirtual(uint32_t id) {
    for (uint32_t h = (id * 2654435761u) & (VIRTUAL_HASH_SIZE - 1);; h = (h + 1) & (VIRTUAL_HASH_SIZE - 1)) {
        uint32_t slot = g_virtualHash[h];
        if (slot == 0) {
            return NULL;
        }
        if (g_virtual[slot - 1].id == id) {
            return &g_virtual[slot - 1];
        }
    }
}

static VirtualItem *AddVirtual(uint32_t id) {
    if (g_virtualCount >= MAX_VIRTUAL_ITEMS) {
        return NULL;
    }
    uint32_t h = (id * 2654435761u) & (VIRTUAL_HASH_SIZE - 1);
    while (g_virtualHash[h] != 0) {
        h = (h + 1) & (VIRTUAL_HASH_SIZE - 1);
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
typedef struct {
    uint32_t virtualId;
    ItemCallback_t callback;
    void *userData;
} VirtualWait;

static void GAME_FASTCALL VirtualArrived(uint32_t id, const uint64_t *guid, void *userData, uint32_t success) {
    (void)id;
    VirtualWait *w = (VirtualWait *)userData;
    if (!w) {
        return;
    }
    ItemCallback_t cb = w->callback;
    void *ud = w->userData;
    uint32_t vid = w->virtualId;
    HeapFree(GetProcessHeap(), 0, w);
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
    // The template's record. The game only asks the server for an uncached
    // record when a callback is given, so always pass ours: it tells the
    // caller (if it gave a callback) under the virtual ID once it arrives.
    VirtualWait *w = (VirtualWait *)HeapAlloc(GetProcessHeap(), 0, sizeof(VirtualWait));
    uint8_t *t;
    if (w) {
        w->virtualId = id;
        w->callback = (ItemCallback_t)callback;
        w->userData = userData;
        t = (uint8_t *)GetItemRecord_o(cache, v->templateId, guid, (void *)&VirtualArrived, w, askServer);
        if (t) {
            HeapFree(GetProcessHeap(), 0, w); // cached: the callback isn't kept
        }
    } else {
        t = (uint8_t *)GetItemRecord_o(cache, v->templateId, guid, NULL, NULL, askServer);
    }
    if (!t) {
        return NULL;
    }
    if (!v->record) {
        v->record = (uint8_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, 1024);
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
// of the table (from the highest ID down), one per weapon visual + missile.
#define SHOT_ROW_SIZE 64
#define MAX_SHOT_MIXES 64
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
    int32_t id = highest;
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
// -> 1/0, and why: 0 no DmorphHelper_HD.txt, 1 on, 2 too late, 3 unexpected WoW.exe.
static int GAME_FASTCALL Script_GetSkinCopies(void *L);   // skinned pieces, further down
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

static void GAME_FASTCALL LoadScriptFunctions_h(void) {
    LoadScriptFunctions_o();
    GrowWorldLineCells();
    PatchRiderPoses();
    PatchShotVisual();
    RegisterFunction("DmorphHelper_Version", (uintptr_t)&Script_Version);
    RegisterFunction("DmorphHelper_GetItemEnchants", (uintptr_t)&Script_GetItemEnchants);
    RegisterFunction("DmorphHelper_SetItemEnchants", (uintptr_t)&Script_SetItemEnchants);
    RegisterFunction("DmorphHelper_HoldItemEnchants", (uintptr_t)&Script_HoldItemEnchants);
    RegisterFunction("DmorphHelper_GetRealItemEnchants", (uintptr_t)&Script_GetRealItemEnchants);
    RegisterFunction("DmorphHelper_QuietItemBegin", (uintptr_t)&Script_QuietItemBegin);
    RegisterFunction("DmorphHelper_QuietItemEnd", (uintptr_t)&Script_QuietItemEnd);
    RegisterFunction("DmorphHelper_GetQuietItems", (uintptr_t)&Script_GetQuietItems);
    RegisterFunction("DmorphHelper_WriteSlotItem", (uintptr_t)&Script_WriteSlotItem);
    RegisterFunction("DmorphHelper_BatchBegin", (uintptr_t)&Script_BatchBegin);
    RegisterFunction("DmorphHelper_BatchEnd", (uintptr_t)&Script_BatchEnd);
    RegisterFunction("DmorphHelper_QuietGlows", (uintptr_t)&Script_QuietGlows);
    RegisterFunction("DmorphHelper_HoldLook", (uintptr_t)&Script_HoldLook);
    RegisterFunction("DmorphHelper_GetRealLook", (uintptr_t)&Script_GetRealLook);
    RegisterFunction("DmorphHelper_RedrawSlot", (uintptr_t)&Script_RedrawSlot);
    RegisterFunction("DmorphHelper_GetPops", (uintptr_t)&Script_GetPops);
    RegisterFunction("DmorphHelper_GetPop", (uintptr_t)&Script_GetPop);
    RegisterFunction("DmorphHelper_GetLook", (uintptr_t)&Script_GetLook);
    RegisterFunction("DmorphHelper_SetLook", (uintptr_t)&Script_SetLook);
    RegisterFunction("DmorphHelper_GetScale", (uintptr_t)&Script_GetScale);
    RegisterFunction("DmorphHelper_SetScale", (uintptr_t)&Script_SetScale);
    RegisterFunction("DmorphHelper_GetRace", (uintptr_t)&Script_GetRace);
    RegisterFunction("DmorphHelper_SetRace", (uintptr_t)&Script_SetRace);
    RegisterFunction("DmorphHelper_SetOwnRace", (uintptr_t)&Script_SetOwnRace);
    RegisterFunction("DmorphHelper_Rebuild", (uintptr_t)&Script_Rebuild);
    RegisterFunction("DmorphHelper_SetAura", (uintptr_t)&Script_SetAura);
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
    RegisterFunction("DmorphHelper_GetHDSkin", (uintptr_t)&Script_GetHDSkin);
    RegisterFunction("DmorphHelper_GetSkinCopies", (uintptr_t)&Script_GetSkinCopies);
    RegisterFunction("DmorphHelper_SetUnitShotVisual", (uintptr_t)&Script_SetUnitShotVisual);
    RegisterFunction("DmorphHelper_GetRiderPose", (uintptr_t)&Script_GetRiderPose);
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
static const uint8_t *M2Data(void *model) {
    const uint8_t *shared = *(const uint8_t **)((const char *)model + 0x30);
    return shared ? *(const uint8_t *const *)(shared + 0x130) : NULL;
}
static BOOL IsSkinPiece(const uint8_t *data) {
    uint32_t len = *(const uint32_t *)(data + 0x8);
    uint32_t at = *(const uint32_t *)(data + 0xC);
    if (len < 6 || len > 256 || at == 0) {
        return FALSE;
    }
    // The game may leave the name as a file offset (not every array is turned into a pointer).
    const char *as_ptr = (const char *)(uintptr_t)at, *as_ofs = (const char *)data + at;
    if (!IsBadReadPtr(as_ptr, 6) && memcmp(as_ptr, "DMSKIN", 6) == 0) {
        return TRUE;
    }
    return at < 0x4000000 && !IsBadReadPtr(as_ofs, 6) && memcmp(as_ofs, "DMSKIN", 6) == 0;
}
// Diagnostics (1 Nov: the first test copied nothing): hook installed, updates seen, DMSKIN
// models seen, of those with a parent.
static uint32_t g_skinHooked = 0, g_skinCalls = 0, g_skinNamed = 0, g_skinParented = 0;
static void SkinAfter(void *model) {
    const uint8_t *data = M2Data(model);
    if (!data || !IsSkinPiece(data)) {
        return;
    }
    g_skinNamed++;
    void *parent = *(void **)((char *)model + 0x1CC);
    if (!parent) {
        return;
    }
    g_skinParented++;
    const uint8_t *pdata = M2Data(parent);
    if (!pdata) {
        return;
    }
    uint32_t n = *(const uint32_t *)(data + 0x34), pn = *(const uint32_t *)(pdata + 0x34);
    void *dst = *(void **)((char *)model + 0x94), *src = *(void **)((char *)parent + 0x94);
    if (!dst || !src || n == 0 || pn == 0) {
        return;
    }
    memcpy(dst, src, 64 * (n < pn ? n : pn));
    g_skinCopies++;
}
static void GAME_THISCALL M2UpdateBones_h(void *model) {
    M2UpdateBones_o(model);
    g_skinCalls++;
    SkinAfter(model);
}
// 0x714260 animates one model (thiscall: placement matrix, scale, position, alpha; ret 0x10);
// children attached to a model may be animated from their parent's update through it alone.
#define FUN_M2_ANIMATE 0x714260
typedef void(GAME_THISCALL *M2Animate_t)(void *model, void *a, void *b, void *c, uint32_t d);
static M2Animate_t M2Animate_o = NULL;
static uint32_t g_animHooked = 0, g_animCalls = 0;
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
    return 7;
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
        HdSkinStart();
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
