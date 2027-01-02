// What a model file is to us, worked out once per loaded file (2 Jan 2027, user: "anything that is read twice, anything that adds
// load"). Every model on the screen passes the bone and draw hooks each frame, and each time its names were read and compared again:
// is it an item, one of our armour pieces (DMSKIN), a weapon with chains (DMCHAIN), a glow marker (dmglow_<n>)? Now that is kept
// per shared model (CM2Shared: +0x20 file name, +0x130 file data, +0x134 its size), and a place that holds another file since is
// noticed by its data, its size and the end of its name. The game's animation thread and ducielperf's three ask at the same
// time, so an answer is written in a fresh place first and then put in the list in one step; a place is used again only after
// MODEL_ROOM other files.
#ifndef MODELCLASS_H
#define MODELCLASS_H
#include <windows.h>
#include <stdint.h>
#include <string.h>
#include "HdBody.h"
#ifndef GLOW_SHADERS
#define GLOW_SHADERS 512
#endif
enum { MODEL_ITEM = 1, MODEL_PIECE = 2, MODEL_CHAIN = 4, MODEL_SWING = 8, MODEL_PLAIN = 16 };
typedef struct {
    const char *shared;
    const uint8_t *data;
    uint32_t size, start[2], tail[2], points; // parts of its file name and its point count: what tells two files apart
    uint16_t length, glow;  // of the file name; the marker's number or 0
    uint32_t flags;
    const char *chain;      // the DMCHAIN part of its name (CHAIN: a weapon, SWING: an armour piece)
    const uint8_t *bones;   // its bone list, readable, at most 512 bones; else NULL
    const HdBody *body;     // an HD pack's character body, else NULL
    uint32_t boneCount, rootsTo; // bones; one more than the last bone that hangs on no earlier one
    uint32_t one[16];       // PIECE + PLAIN: the head of its file with one bone (see PieceHead)
} ModelClass;
#define MODEL_CLASSES 4096 // a power of two; a busy city has about 700 files loaded
#define MODEL_ROOM 4096
static ModelClass *volatile g_modelClasses[MODEL_CLASSES];
static ModelClass g_modelRoom[MODEL_ROOM];
static volatile LONG g_modelRead = 0; // files looked at (not: questions asked)
static const uint8_t *M2Array(const uint8_t *data, uint32_t field) {
    uint32_t v = *(const uint32_t *)(data + field);
    if (v == 0) {
        return NULL;
    }
    return v >= (uint32_t)(uintptr_t)data ? (const uint8_t *)(uintptr_t)v : data + v;
}
// The model's inner name, when it is at least `least` long and starts with `mark`. The game may leave it as a file offset.
static const char *ModelInnerName(const uint8_t *data, uint32_t least, uint32_t most, const char *mark, uint32_t *length) {
    uint32_t len = *(const uint32_t *)(data + 0x8), at = *(const uint32_t *)(data + 0xC);
    size_t n = strlen(mark);
    if (len < least || len > most || at == 0) {
        return NULL;
    }
    *length = len;
    const char *pointer = (const char *)(uintptr_t)at, *offset = (const char *)data + at;
    if (!IsBadReadPtr(pointer, len) && memcmp(pointer, mark, n) == 0) {
        return pointer;
    }
    return at < 0x4000000 && !IsBadReadPtr(offset, len) && memcmp(offset, mark, n) == 0 ? offset : NULL;
}
static int ModelNumber(const char *s, const char *end) {
    int n = 0;
    for (; s < end && *s >= '0' && *s <= '9' && n < 100000; s++) {
        n = n * 10 + (*s - '0');
    }
    return n;
}
// A place in memory gets used again for another file, and what stood there stays behind the end of a shorter name.
static void ModelClassMark(const char *shared, const uint8_t *data, uint32_t length, uint32_t *start, uint32_t *tail, uint32_t *points) {
    start[0] = start[1] = tail[0] = tail[1] = 0;
    if (length >= 16) { // (not the first letter: the HD switch writes over it)
        memcpy(start, shared + 0x20 + 7, 8);
        memcpy(tail, shared + 0x20 + length - 8, 8);
    }
    *points = data ? *(const uint32_t *)(data + 0x44) ^ *(const uint32_t *)(data + 0xC) : 0;
}
static void ModelClassRead(ModelClass *c, const char *shared, const uint8_t *data, uint32_t size) {
    *(const char *volatile *)&c->shared = NULL; // first, last written
    memset(c, 0, sizeof *c);
    const char *name = shared + 0x20;
    uint32_t len = 0;
    while (len < 259 && name[len]) {
        len++;
    }
    c->length = (uint16_t)len;
    ModelClassMark(shared, data, len, c->start, c->tail, &c->points);
    // (the HD switch writes a 1 over the first letter of a file it has replaced)
    if (((name[0] | 32) == 'i' || name[0] == 1) && len > 4 && _strnicmp(name + 1, "tem", 3) == 0) {
        c->flags |= MODEL_ITEM;
    }
    int n = 0;
    for (uint32_t i = 0; i + 7 < len; i++) {
        if (_strnicmp(name + i, "dmglow_", 7) == 0 && name[i + 7] >= '0' && name[i + 7] <= '9') {
            n = ModelNumber(name + i + 7, name + len);
            break;
        }
    }
    uint32_t inner = 0;
    const char *s;
    if (data && (n <= 0 || n > GLOW_SHADERS)) {
        s = ModelInnerName(data, 7, 16, "DMGLOW", &inner);
        n = s ? ModelNumber(s + 6, s + inner) : 0;
    }
    c->glow = (uint16_t)(n > 0 && n <= GLOW_SHADERS ? n : 0);
    if (data) {
        uint32_t nb = c->boneCount = *(const uint32_t *)(data + 0x34);
        const uint8_t *bones = M2Array(data, 0x38);
        if (bones && nb && nb <= 512 && !IsBadReadPtr(bones, nb * 108)) {
            c->bones = bones;
            for (uint32_t b = 0; b < nb; b++) {
                int16_t up = *(const int16_t *)(bones + b * 108 + 8);
                if (up < 0 || (uint32_t)up >= b) {
                    c->rootsTo = b + 1;
                }
            }
        }
        c->body = HdBodyFind(*(const uint32_t *)(data + 0x44), nb);
        if (ModelInnerName(data, 6, 2048, "DMSKIN", &inner)) {
            c->flags |= MODEL_PIECE;
            // v49: a piece that swings, "DMSKIN_... DMCHAIN ...;": the marker inside its name
            s = ModelInnerName(data, 16, 2048, "DMSKIN", &inner);
            for (uint32_t i = 6; s && i + 8 < inner && s[i]; i++) {
                if (memcmp(s + i, "DMCHAIN", 7) == 0) {
                    if (s[inner - 1] == 0) {
                        c->chain = s + i;
                        c->flags |= MODEL_SWING;
                    }
                    break;
                }
            }
        } else if ((s = ModelInnerName(data, 8, 2048, "DMCHAIN", &inner)) != NULL) {
            c->chain = s;
            c->flags |= MODEL_CHAIN;
        }
        // nothing that hangs on a bone: no attachment points, events, lights, cameras, ribbons or particles
        static const uint16_t hanging[6] = { 0x104, 0x114, 0x11C, 0x124, 0x134, 0x13C };
        uint32_t any = 0;
        for (int i = 0; i < 6; i++) {
            any |= *(const uint32_t *)(data + hanging[i]);
        }
        if (!any && c->bones) {
            c->flags |= MODEL_PLAIN;
            memcpy(c->one, data, sizeof c->one);
            c->one[0x34 / 4] = 1;
        }
    }
    c->size = size;
    c->data = data;
    *(const char *volatile *)&c->shared = shared;
}
static const ModelClass *ModelClassOf(const void *model) {
    const char *shared = model ? *(const char *const *)((const char *)model + 0x30) : NULL;
    if (!shared) {
        return NULL;
    }
    const uint8_t *data = *(const uint8_t *const *)(shared + 0x130);
    uint32_t size = *(const uint32_t *)(shared + 0x134), h = (((uint32_t)(uintptr_t)shared >> 4) * 2654435761u) >> 20;
    int room = -1;
    for (uint32_t i = 0; i < 4; i++) {
        uint32_t at = (h + i) & (MODEL_CLASSES - 1);
        const ModelClass *c = g_modelClasses[at];
        if (!c || !c->shared) {
            room = room < 0 ? (int)at : room;
        } else if (c->shared == shared) {
            if (c->data == data && c->size == size) {
                uint32_t start[2], tail[2], points;
                ModelClassMark(shared, data, c->length, start, tail, &points);
                if (start[0] == c->start[0] && start[1] == c->start[1] && tail[0] == c->tail[0] && tail[1] == c->tail[1] && points == c->points) {
                    return c;
                }
            }
            room = (int)at; // another file lives there now
            break;
        }
    }
    uint32_t turn = (uint32_t)InterlockedIncrement(&g_modelRead);
    ModelClass *c = &g_modelRoom[turn & (MODEL_ROOM - 1)];
    ModelClassRead(c, shared, data, size);
    g_modelClasses[room < 0 ? (h + (turn & 3)) & (MODEL_CLASSES - 1) : (uint32_t)room] = c;
    return c;
}
static BOOL IsItemModel(const void *model) {
    const ModelClass *c = ModelClassOf(model);
    return c && (c->flags & MODEL_ITEM) != 0;
}
#endif
