// Which SkillRaceClassInfo row a lookup gets during a race morph (pure C, checked by test_skillrow.c).
//
// 25 Dec 2026, #132 at 0x004D38AE: the skill list (GetSkillLineInfo) reads the row it looked up without
// checking that there is one; the game's nine other lookups do check. The table has rows for races 1-11 only,
// so with an added race (Void Elf 16...) in your race byte, and your own race not known to the helper at that
// moment, the first class skill crashed the game. Two nets under that:
// - no row, and the race asked for is an added one: the row another race has for the same class and skill
//   (class skills have the same row for every race);
// - still no row, and the skill list is asking: an empty row (no flags), never NULL.
#ifndef SKILLROW_H
#define SKILLROW_H
#include <stdint.h>

#define SKILLROW_LAST_RACE 11 // the last race the table knows
typedef void *(*SkillRowFind_t)(uint32_t race, uint32_t cls, uint32_t skill);

static uint32_t g_emptySkillRow[8]; // ID, skill, races, classes, flags, level, tier, cost: all 0

static void *SkillRowFor(SkillRowFind_t find, uint32_t race, uint32_t cls, uint32_t skill, int fromSkillList) {
    void *row = find(race, cls, skill);
    if (!row && race > SKILLROW_LAST_RACE) {
        for (uint32_t r = 1; r <= SKILLROW_LAST_RACE && !row; r++) {
            row = find(r, cls, skill);
        }
    }
    return row ? row : fromSkillList ? (void *)g_emptySkillRow : 0;
}
#endif
