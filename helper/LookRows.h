// DMorph's looks as spells, made only when somebody puts one on (2 Jan 2027).
// A look (armour piece, wings, hat...) is a spell with a visual, a kit and one or more effects. All 352,000 of them used to
// stand in the four spell tables, which WoW loads whole at the start: 361 MB of its 4 GB. The core pack now carries them as
// small files (DMorph\Looks\<spell / 1024>.lok, moulds in base.lok, made by tools/looks/slimlooks.js) and the tables hold
// only the other rows. LookMake writes the rows of one look exactly as the game's own loader would have and hangs them in
// the number lists, where the game looks everything up. A row that is already there (an old core pack) is left alone.
#ifndef LOOKROWS_H
#define LOOKROWS_H
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { uint8_t *rows; int32_t count; void **by; int32_t highest; int32_t loaded; } LookTable; // WowClientDB
#define LOOK_SPELLS  ((LookTable *)0xC0D780)
#define LOOK_VISUALS ((LookTable *)0xC0D730)
#define LOOK_KITS    ((LookTable *)0xC0D744)
#define LOOK_EFFECTS ((LookTable *)0xC0D758)
enum { LOOK_SPELL_COLS = 173, LOOK_VISUAL_COLS = 16, LOOK_KIT_COLS = 35, LOOK_EFFECT_COLS = 5, LOOK_BASE_HEAD = 20, LOOK_GROUP_HEAD = 20 };
#define LOOK_NAME   0xFFFFFFFFu // in a spell mould's text: the look's own name
#define LOOK_EFFECT 0xFFFFFFFEu // in a kit mould: the look's next effect
typedef struct { uint32_t spell, visual, kit, name, firstEffect; uint8_t mould, kitMould, effects, pad; } Look;
typedef struct { uint32_t id, text; } LookEffect; // text with the top bit: one word, "ew<word>" and "spells\<word>.mdx"
static uint8_t *g_lookBase = NULL, *g_lookGroup = NULL;
static uint32_t g_lookBaseSize = 0, g_lookGroupSize = 0, g_lookGroupNo = 0xFFFFFFFFu;
static uint8_t *g_lookRoom = NULL;
static uint32_t g_lookLeft = 0;
static uint32_t g_lookMade = 0, g_lookBytes = 0; // looks made and the memory they took
static uint8_t *LookFile(const char *name, uint32_t *size) {
    void *h = NULL;
    if (!((int(__stdcall *)(int, const char *, int, void **))0x6477C0)(0, name, 0, &h) || !h) {
        return NULL;
    }
    uint32_t high = 0, got = 0, n = ((uint32_t(__stdcall *)(void *, uint32_t *))0x6487F0)(h, &high);
    uint8_t *b = n >= 20 && n < 0x4000000 ? malloc(n + 1) : NULL;
    if (b && (!((int(__stdcall *)(void *, void *, uint32_t, uint32_t *, void *, int))0x648460)(h, b, n, &got, NULL, 0) || got != n)) {
        free(b);
        b = NULL;
    }
    ((int(__stdcall *)(void *))0x648730)(h);
    if (b) {
        b[n] = 0; // so that the last text always ends
        *size = n;
    }
    return b;
}
// Room that is never given back: the game keeps pointers to rows. Zeroed, in pieces of 64 KB.
static void *LookRoom(uint32_t n) {
    n = (n + 3) & ~3u;
    if (n > g_lookLeft) {
        uint32_t piece = n > 0x10000 ? n : 0x10000;
        uint8_t *p = calloc(1, piece);
        if (!p) {
            return NULL;
        }
        g_lookRoom = p;
        g_lookLeft = piece;
        g_lookBytes += piece;
    }
    void *out = g_lookRoom;
    g_lookRoom += n;
    g_lookLeft -= n;
    return out;
}
static BOOL LookFits(const LookTable *t, uint32_t id) {
    return t->loaded && t->by && t->highest > 0 && id > 0 && id <= (uint32_t)t->highest;
}
static uint32_t LookU(const uint8_t *b, uint32_t i) {
    return ((const uint32_t *)b)[i];
}
// The moulds stay in memory (a few KB). Every number in the files is checked before it is used.
static BOOL LookBaseLoad(void) {
    if (g_lookBase) {
        return TRUE;
    }
    uint32_t n = 0;
    uint8_t *b = LookFile("DMorph\\Looks\\base.lok", &n);
    if (!b) {
        return FALSE;
    }
    uint32_t moulds = LookU(b, 2), kits = LookU(b, 3), text = LookU(b, 4);
    if (memcmp(b, "LOKB", 4) != 0 || LookU(b, 1) != 1 || !moulds || moulds > 255 || !kits || kits > 255 || !text || text > n
        || n != LOOK_BASE_HEAD + (moulds * LOOK_SPELL_COLS + LOOK_VISUAL_COLS + kits * LOOK_KIT_COLS + 2) * 4 + text) {
        free(b);
        return FALSE;
    }
    g_lookBase = b;
    g_lookBaseSize = n;
    return TRUE;
}
static BOOL LookGroupLoad(uint32_t no) {
    if (g_lookGroup && g_lookGroupNo == no) {
        return TRUE;
    }
    char name[64];
    snprintf(name, sizeof name, "DMorph\\Looks\\%u.lok", (unsigned)no);
    uint32_t n = 0;
    uint8_t *b = LookFile(name, &n);
    if (!b) {
        return FALSE;
    }
    uint32_t looks = LookU(b, 2), effects = LookU(b, 3), text = LookU(b, 4);
    if (memcmp(b, "LOKG", 4) != 0 || LookU(b, 1) != 1 || looks > 1024 || effects > 0x10000 || !text || text > n
        || n != LOOK_GROUP_HEAD + looks * sizeof(Look) + effects * sizeof(LookEffect) + text) {
        free(b);
        return FALSE;
    }
    free(g_lookGroup);
    g_lookGroup = b;
    g_lookGroupSize = n;
    g_lookGroupNo = no;
    return TRUE;
}
static const char *LookCopy(const char *a, const char *b, const char *c) {
    size_t x = strlen(a), y = strlen(b), z = strlen(c);
    char *out = LookRoom((uint32_t)(x + y + z + 1));
    if (out) {
        memcpy(out, a, x);
        memcpy(out + x, b, y);
        memcpy(out + x + y, c, z + 1);
    }
    return out;
}
static BOOL LookIsText(int col) { // four texts of eight languages each
    return (col >= 120 && col < 128) || (col >= 129 && col < 137) || (col >= 138 && col < 146) || (col >= 147 && col < 155);
}
// Returns 1 when the spell is in the game's table (already, or made now), 0 when nobody knows it.
static int LookMake(uint32_t spell) {
    LookTable *S = LOOK_SPELLS, *V = LOOK_VISUALS, *K = LOOK_KITS, *E = LOOK_EFFECTS;
    if (!LookFits(S, spell)) {
        return 0;
    }
    if (S->by[spell]) {
        return 1;
    }
    if (!LookBaseLoad() || !LookGroupLoad(spell >> 10)) {
        return 0;
    }
    uint32_t looks = LookU(g_lookGroup, 2), effects = LookU(g_lookGroup, 3), textSize = LookU(g_lookGroup, 4);
    const Look *list = (const Look *)(g_lookGroup + LOOK_GROUP_HEAD), *k = NULL;
    const LookEffect *fx = (const LookEffect *)(list + looks);
    const char *text = (const char *)(fx + effects);
    for (uint32_t lo = 0, hi = looks; lo < hi;) {
        uint32_t mid = (lo + hi) / 2;
        if (list[mid].spell == spell) {
            k = &list[mid];
            break;
        }
        if (list[mid].spell < spell) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    uint32_t moulds = LookU(g_lookBase, 2), kits = LookU(g_lookBase, 3), baseTextSize = LookU(g_lookBase, 4);
    if (!k || k->mould >= moulds || k->kitMould >= kits || k->name >= textSize || k->firstEffect > effects
        || k->effects > effects - k->firstEffect || !LookFits(V, k->visual) || !LookFits(K, k->kit)) {
        return 0;
    }
    const uint32_t *spellMould = (const uint32_t *)(g_lookBase + LOOK_BASE_HEAD) + k->mould * LOOK_SPELL_COLS;
    const uint32_t *visualMould = (const uint32_t *)(g_lookBase + LOOK_BASE_HEAD) + moulds * LOOK_SPELL_COLS;
    const uint32_t *kitMould = visualMould + LOOK_VISUAL_COLS + k->kitMould * LOOK_KIT_COLS;
    const uint32_t *effectMould = visualMould + LOOK_VISUAL_COLS + kits * LOOK_KIT_COLS;
    const char *baseText = (const char *)(effectMould + 2);
    const LookEffect *own = fx + k->firstEffect;
    for (uint32_t i = 0; i < k->effects; i++) {
        if (!LookFits(E, own[i].id) || (own[i].text & 0x7FFFFFFFu) >= textSize) {
            return 0;
        }
        if (E->by[own[i].id]) {
            continue;
        }
        const char *word = text + (own[i].text & 0x7FFFFFFFu);
        uint32_t *row = LookRoom(LOOK_EFFECT_COLS * 4);
        const char *name, *file;
        if (own[i].text & 0x80000000u) {
            name = LookCopy("ew", word, "");
            file = LookCopy("spells\\", word, ".mdx");
        } else {
            const char *second = word + strlen(word) + 1;
            name = LookCopy(word, "", "");
            file = second < text + textSize ? LookCopy(second, "", "") : NULL;
        }
        if (!row || !name || !file) {
            return 0;
        }
        row[0] = own[i].id;
        row[1] = (uint32_t)(uintptr_t)name;
        row[2] = (uint32_t)(uintptr_t)file;
        row[3] = effectMould[0];
        row[4] = effectMould[1];
        E->by[own[i].id] = row;
    }
    uint32_t *kit = LookRoom(LOOK_KIT_COLS * 4), *visual = LookRoom(LOOK_VISUAL_COLS * 4), *row = LookRoom(LOOK_SPELL_COLS * 4);
    const char *title = LookCopy(text + k->name, "", "");
    if (!kit || !visual || !row || !title) {
        return 0;
    }
    uint32_t next = 0;
    for (int i = 1; i < LOOK_KIT_COLS; i++) {
        kit[i] = kitMould[i];
        if (kitMould[i] == LOOK_EFFECT) {
            if (next >= k->effects) {
                return 0;
            }
            kit[i] = own[next++].id;
        }
    }
    kit[0] = k->kit;
    memcpy(visual, visualMould, LOOK_VISUAL_COLS * 4);
    visual[0] = k->visual;
    visual[4] = k->kit;
    for (int i = 0; i < LOOK_SPELL_COLS; i++) {
        row[i] = spellMould[i];
        if (LookIsText(i)) {
            if (spellMould[i] != LOOK_NAME && spellMould[i] >= baseTextSize) {
                return 0;
            }
            row[i] = (uint32_t)(uintptr_t)(spellMould[i] == LOOK_NAME ? title : baseText + spellMould[i]);
        }
    }
    row[0] = spell;
    row[115] = k->visual;
    if (!K->by[k->kit]) {
        K->by[k->kit] = kit;
    }
    if (!V->by[k->visual]) {
        V->by[k->visual] = visual;
    }
    S->by[spell] = row; // last, so that nobody ever finds half a look
    g_lookMade++;
    return 1;
}
#endif
