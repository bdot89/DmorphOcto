// White pictures after the graphics restart (2 Jan 2027, user: DMorph's race buttons were white squares).
//
// A picture file carries smaller copies of itself, down to one pixel. Some promise them and don't have them: twenty race
// icons of ours hold only the full size, and about 2,700 item and skin pictures lack the last one or two pixel copies. The first load puts
// up with that. After a graphics restart (video options, UpsiUI's text repair, another window size) the game reads each
// picture again (0x4489A0), wants every copy (0x5A8240 stops at the first missing one, 0x5A7F00) and paints the whole
// picture white instead (0x448920).
// Here the one call of 0x5A8240 in that path goes through us: a missing copy borrows the entry of the next bigger one, so
// the game's own code runs to the end, and is then made properly, from the copy above it. Complete pictures: untouched.
#ifndef MISSINGMIPS_H
#define MISSINGMIPS_H
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define MM_CALL 0x00448B22u // in 0x4489A0: call 0x5A8240
#define MM_COPY 0x005A8240u // thiscall(picture, format, copies, first), ret 0xC
enum { MM_DXT1 = 0, MM_DXT3 = 1, MM_ARGB = 2, MM_DXT5 = 7 };
typedef int(__fastcall *MmCopy_t)(uint8_t *blp, void *edx, uint32_t format, uint8_t ***copies, uint32_t first);
static MmCopy_t g_mmCopy = (MmCopy_t)MM_COPY;
static volatile LONG g_mmMade = 0; // pictures completed so far

static uint32_t MmSide(uint32_t side, uint32_t level) { return side >> level ? side >> level : 1; }

static void MmColours(const uint8_t *b, int dxt1, uint8_t c[4][4]) { // the four colours of a block
    for (int i = 0; i < 2; i++) {
        uint32_t v = b[i * 2] | b[i * 2 + 1] << 8, r = v >> 11, g = v >> 5 & 63, l = v & 31;
        c[i][0] = (uint8_t)(r << 3 | r >> 2), c[i][1] = (uint8_t)(g << 2 | g >> 4), c[i][2] = (uint8_t)(l << 3 | l >> 2), c[i][3] = 255;
    }
    int four = !dxt1 || (b[0] | b[1] << 8) > (b[2] | b[3] << 8);
    for (int k = 0; k < 3; k++) {
        c[2][k] = (uint8_t)(four ? (2 * c[0][k] + c[1][k] + 1) / 3 : (c[0][k] + c[1][k]) / 2);
        c[3][k] = (uint8_t)(four ? (c[0][k] + 2 * c[1][k] + 1) / 3 : 0);
    }
    c[2][3] = 255, c[3][3] = four ? 255 : 0;
}
static void MmAlphas(const uint8_t *b, uint8_t a[8]) {
    a[0] = b[0], a[1] = b[1];
    for (int i = 1; i < 7; i++) {
        a[i + 1] = (uint8_t)(b[0] > b[1] ? ((7 - i) * b[0] + i * b[1] + 3) / 7 : i < 5 ? ((5 - i) * b[0] + i * b[1] + 2) / 5 : i == 5 ? 0 : 255);
    }
}
static void MmUnpack(const uint8_t *b, uint32_t format, uint8_t px[16][4]) {
    const uint8_t *col = format == MM_DXT1 ? b : b + 8;
    uint8_t c[4][4], a[8];
    MmColours(col, format == MM_DXT1, c);
    uint32_t bits = col[4] | col[5] << 8 | col[6] << 16 | (uint32_t)col[7] << 24;
    for (int i = 0; i < 16; i++) {
        memcpy(px[i], c[bits >> i * 2 & 3], 4);
    }
    if (format == MM_DXT3) {
        for (int i = 0; i < 16; i++) {
            px[i][3] = (uint8_t)((b[i / 2] >> (i & 1) * 4 & 15) * 17);
        }
    } else if (format == MM_DXT5) {
        uint64_t v = 0;
        for (int i = 0; i < 6; i++) {
            v |= (uint64_t)b[2 + i] << i * 8;
        }
        MmAlphas(b, a);
        for (int i = 0; i < 16; i++) {
            px[i][3] = a[v >> i * 3 & 7];
        }
    }
}
static int MmFar(const uint8_t *p, const uint8_t *q) {
    int r = p[0] - q[0], g = p[1] - q[1], b = p[2] - q[2];
    return r * r + g * g + b * b;
}
static void MmPack(uint8_t px[16][4], uint32_t format, uint8_t *b) {
    uint8_t *col = format == MM_DXT1 ? b : b + 8, c[4][4], a[8];
    int clear = 0, e0 = -1, e1 = -1, far_ = -1;
    for (int i = 0; i < 16; i++) {
        clear |= format == MM_DXT1 && px[i][3] < 128;
    }
    for (int i = 0; i < 16; i++) { // the two colours that lie furthest apart
        for (int j = i; j < 16 && !(clear && px[i][3] < 128); j++) {
            if (!(clear && px[j][3] < 128) && MmFar(px[i], px[j]) > far_) {
                far_ = MmFar(px[i], px[j]), e0 = i, e1 = j;
            }
        }
    }
    uint32_t v[2] = {0, 0};
    for (int i = 0; i < 2 && e0 >= 0; i++) {
        const uint8_t *p = px[i ? e1 : e0];
        v[i] = (uint32_t)((p[0] * 31 + 127) / 255) << 11 | (uint32_t)((p[1] * 63 + 127) / 255) << 5 | (uint32_t)((p[2] * 31 + 127) / 255);
    }
    if (clear ? v[0] > v[1] : v[0] < v[1]) { // the order says whether a block can have see-through points
        uint32_t t = v[0];
        v[0] = v[1], v[1] = t;
    }
    for (int i = 0; i < 2; i++) {
        col[i * 2] = (uint8_t)v[i], col[i * 2 + 1] = (uint8_t)(v[i] >> 8);
    }
    MmColours(col, format == MM_DXT1, c);
    uint32_t bits = 0;
    for (int i = 0; i < 16; i++) {
        int best = 0;
        if (clear && px[i][3] < 128) {
            best = 3;
        } else {
            for (int k = 1; k < 4; k++) {
                if (c[k][3] && MmFar(px[i], c[k]) < MmFar(px[i], c[best])) {
                    best = k;
                }
            }
        }
        bits |= (uint32_t)best << i * 2;
    }
    for (int i = 0; i < 4; i++) {
        col[4 + i] = (uint8_t)(bits >> i * 8);
    }
    if (format == MM_DXT3) {
        memset(b, 0, 8);
        for (int i = 0; i < 16; i++) {
            b[i / 2] |= (uint8_t)((px[i][3] * 15 + 127) / 255 << (i & 1) * 4);
        }
    } else if (format == MM_DXT5) {
        uint64_t w = 0;
        b[0] = 0, b[1] = 255;
        for (int i = 0; i < 16; i++) {
            b[0] = px[i][3] > b[0] ? px[i][3] : b[0], b[1] = px[i][3] < b[1] ? px[i][3] : b[1];
        }
        MmAlphas(b, a);
        for (int i = 0; i < 16; i++) {
            int best = 0;
            for (int k = 1; k < 8 && b[0] > b[1]; k++) {
                int d = a[k] - px[i][3], e = a[best] - px[i][3];
                best = d * d < e * e ? k : best;
            }
            w |= (uint64_t)best << i * 3;
        }
        for (int i = 0; i < 6; i++) {
            b[2 + i] = (uint8_t)(w >> i * 8);
        }
    }
}
static void MmAverage(const uint8_t *p[4], uint8_t *out, int cut) { // cut: see-through points don't darken the edge
    uint32_t sum[4] = {0, 0, 0, 0}, seen = 0;
    for (int i = 0; i < 4; i++) {
        int use = !cut || p[i][3] >= 128;
        seen += (uint32_t)use;
        for (int k = 0; k < 3; k++) {
            sum[k] += use ? p[i][k] : 0u;
        }
        sum[3] += p[i][3];
    }
    for (int k = 0; k < 3; k++) {
        out[k] = (uint8_t)(seen ? (sum[k] + seen / 2) / seen : 0);
    }
    out[3] = (uint8_t)((sum[3] + 2) / 4);
}
// The copy below sw x sh, half as wide and high. 0: a format we don't know, the borrowed one stays.
static int MmHalve(const uint8_t *src, uint32_t sw, uint32_t sh, uint8_t *dst, uint32_t format) {
    uint32_t dw = sw > 1 ? sw / 2 : 1, dh = sh > 1 ? sh / 2 : 1;
    if (format == MM_ARGB) {
        for (uint32_t y = 0; y < dh; y++) {
            for (uint32_t x = 0; x < dw; x++) {
                uint32_t x0 = x * 2, y0 = y * 2, x1 = x0 + 1 < sw ? x0 + 1 : x0, y1 = y0 + 1 < sh ? y0 + 1 : y0;
                const uint8_t *p[4] = {src + (y0 * sw + x0) * 4, src + (y0 * sw + x1) * 4, src + (y1 * sw + x0) * 4, src + (y1 * sw + x1) * 4};
                MmAverage(p, dst + (y * dw + x) * 4, 0);
            }
        }
        return 1;
    }
    if (format != MM_DXT1 && format != MM_DXT3 && format != MM_DXT5) {
        return 0;
    }
    uint32_t size = format == MM_DXT1 ? 8 : 16, sbw = (sw + 3) / 4, sbh = (sh + 3) / 4;
    for (uint32_t by = 0; by < (dh + 3) / 4; by++) {
        for (uint32_t bx = 0; bx < (dw + 3) / 4; bx++) {
            uint8_t part[2][2][16][4], px[16][4];
            for (uint32_t j = 0; j < 2; j++) {
                for (uint32_t i = 0; i < 2; i++) {
                    uint32_t x = bx * 2 + i < sbw ? bx * 2 + i : sbw - 1, y = by * 2 + j < sbh ? by * 2 + j : sbh - 1;
                    MmUnpack(src + (y * sbw + x) * size, format, part[j][i]);
                }
            }
            for (uint32_t i = 0; i < 16; i++) {
                uint32_t x = bx * 4 + i % 4, y = by * 4 + i / 4;
                x = x < dw ? x : dw - 1, y = y < dh ? y : dh - 1;
                uint32_t xs[2] = {x * 2, x * 2 + 1 < sw ? x * 2 + 1 : x * 2}, ys[2] = {y * 2, y * 2 + 1 < sh ? y * 2 + 1 : y * 2};
                const uint8_t *p[4];
                for (int k = 0; k < 4; k++) {
                    uint32_t u = xs[k & 1] - bx * 8, w = ys[k >> 1] - by * 8;
                    p[k] = part[w / 4][u / 4][w % 4 * 4 + u % 4];
                }
                MmAverage(p, px[i], format == MM_DXT1);
            }
            MmPack(px, format, dst + (by * ((dw + 3) / 4) + bx) * size);
        }
    }
    return 1;
}

// Low texture detail starts at a smaller copy. When that one is missing too, it is made from the last one the file has.
static void MmFirst(uint8_t *blp, uint32_t format, uint32_t from, uint32_t first, uint8_t *out) {
    uint32_t w = *(uint32_t *)(blp + 0x10), h = *(uint32_t *)(blp + 0x14);
    if (blp[0x0C] != 2 || (format != MM_DXT1 && format != MM_DXT3 && format != MM_DXT5)) {
        return;
    }
    const uint8_t *src = *(uint8_t **)(blp + 0x498) + *(uint32_t *)(blp + 0x18 + from * 4);
    uint32_t room = ((MmSide(w, from + 1) + 3) / 4) * ((MmSide(h, from + 1) + 3) / 4) * 16;
    uint8_t *a = malloc(room), *b = malloc(room), *last = NULL;
    for (uint32_t i = from + 1; a && b && i <= first; i++) {
        uint8_t *dst = i == first ? out : last == a ? b : a;
        MmHalve(last ? last : src, MmSide(w, i - 1), MmSide(h, i - 1), dst, format);
        last = dst;
    }
    free(a), free(b);
}

static int __fastcall MmCopyAll(uint8_t *blp, void *edx, uint32_t format, uint8_t ***copies, uint32_t first) {
    uint32_t *at = (uint32_t *)(blp + 0x18), *size = (uint32_t *)(blp + 0x58), count = *(uint32_t *)(blp + 0x4A0), made = 0, real = 0;
    uint32_t w = *(uint32_t *)(blp + 0x10), h = *(uint32_t *)(blp + 0x14);
    if (*(void **)(blp + 0x498) && count <= 16) {
        for (uint32_t i = 1; i < count; i++) {
            if (size[i] && i < first) {
                real = i;
            }
            if (!size[i] && size[i - 1]) {
                at[i] = at[i - 1], size[i] = size[i - 1], made |= 1u << i;
            }
        }
    }
    int ok = g_mmCopy(blp, edx, format, copies, first);
    if (ok && made && copies && *copies) {
        if (made >> first & 1) {
            MmFirst(blp, format, real, first, (*copies)[0]);
        }
        for (uint32_t i = first + 1; i < count; i++) {
            if (made >> i & 1) {
                MmHalve((*copies)[i - 1 - first], MmSide(w, i - 1), MmSide(h, i - 1), (*copies)[i - first], format);
            }
        }
        InterlockedIncrement(&g_mmMade);
    }
    return ok;
}

// 1: in. 0: another mod has that call already, nothing was changed.
static int MissingMipsStart(void) {
    uint8_t *site = (uint8_t *)MM_CALL;
    if (site[0] != 0xE8 || MM_CALL + 5 + *(int32_t *)(site + 1) != MM_COPY) {
        return 0;
    }
    DWORD old;
    if (!VirtualProtect(site, 5, PAGE_EXECUTE_READWRITE, &old)) {
        return 0;
    }
    *(int32_t *)(site + 1) = (int32_t)((uintptr_t)&MmCopyAll - (MM_CALL + 5));
    VirtualProtect(site, 5, old, &old);
    FlushInstructionCache(GetCurrentProcess(), site, 5);
    return 1;
}
#endif
