// The game's own picture re-read (0x4489A0) on real files, without and with MissingMips.h. WoW.exe is only read.
//   test_mips.exe <WoW.exe> <list of .blp> bad|good [biggest side the card takes, default 4096]
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include "MissingMips.h"
__attribute__((section(".wow"))) char wow[0x8c0000];
static uint8_t *g_file; static uint32_t caps[64]; static int g_bad, g_n, g_over;
#define OK(c, ...) do { g_n++; if (!(c)) { if (g_bad++ < 25) { printf("FAIL " __VA_ARGS__); puts(""); } } } while (0)
static LONG CALLBACK veh(EXCEPTION_POINTERS *e) { printf("FAULT at %p touching %p\n", e->ExceptionRecord->ExceptionAddress, (void *)e->ExceptionRecord->ExceptionInformation[1]); fflush(stdout); ExitProcess(3); }
static void *Caps(void) { return caps; }
static void *__stdcall Alloc(uint32_t n, const char *f, int l, int flags) { uint8_t *p = malloc(n + 72); *(uint32_t *)p = n; memset(p + 8 + n, 0xA5, 64); return p + 8; }
static int __stdcall Free(uint8_t *q, const char *f, int l, int flags) { uint8_t *p = q - 8; uint32_t n = *(uint32_t *)p; for (int i = 0; i < 64; i++) if (p[8 + n + i] != 0xA5) { g_over++; break; } free(p); return 1; }
static int __fastcall Open(uint8_t *blp, void *edx, const char *name, int flag) { return ((int(__fastcall *)(uint8_t *, void *, uint8_t *))0x5A83B0)(blp, 0, g_file); }
static void hook(uintptr_t a, void *to) { *(uint8_t *)a = 0xE9; *(int32_t *)(a + 1) = (intptr_t)to - (intptr_t)(a + 5); }
typedef int(__fastcall *Reread_t)(const char *, int, uint8_t ***, uint32_t *, uint32_t *, uint32_t *, uint32_t *, uint32_t *, uint32_t *);
static uint32_t Bytes(uint32_t w, uint32_t h, uint32_t f) { return f == MM_ARGB ? w * h * 4 : ((w + 3) / 4) * ((h + 3) / 4) * (f == MM_DXT1 ? 8 : 16); }
static uint8_t *Plain(const uint8_t *s, uint32_t w, uint32_t h, uint32_t f) { uint8_t *o = malloc(w * h * 4); if (f == MM_ARGB) { memcpy(o, s, w * h * 4); return o; }
    for (uint32_t y = 0; y < h; y++) for (uint32_t x = 0; x < w; x++) { uint8_t px[16][4]; MmUnpack(s + (y / 4 * ((w + 3) / 4) + x / 4) * (f == MM_DXT1 ? 8 : 16), f, px); memcpy(o + (y * w + x) * 4, px[y % 4 * 4 + x % 4], 4); } return o; }
int main(int c, char **v) { setvbuf(stdout, 0, _IONBF, 0); AddVectoredExceptionHandler(1, veh); FILE *f = fopen(v[1], "rb"); DWORD old; VirtualProtect((void *)0x401000, 0x3ff000, PAGE_EXECUTE_READWRITE, &old);
    fseek(f, 0x1000, SEEK_SET); if (fread((void *)0x401000, 1, 0x3fe000, f) < 0x3f0000) return 2; fseek(f, 0x3ff000, SEEK_SET); VirtualProtect((void *)0x7ff000, 0x50000, PAGE_READWRITE, &old); fread((void *)0x7ff000, 1, 0x50000, f); fclose(f);
    for (int i = 0; i < 64; i++) caps[i] = c > 4 ? atoi(v[4]) : 4096; hook(0x58A230, Caps); hook(0x6462E0, Alloc); hook(0x646430, Free); hook(0x5A7B40, Open);
    int expectBad = v[3][0] == 'b'; Reread_t Re = (Reread_t)0x4489A0; char line[600]; int white = 0, after = 0, skipped = 0, files = 0, kinds[8] = {0}; double sum = 0, top = 0; long made = 0; char worst[600] = "";
    for (int pass = 0; pass < 2; pass++) { if (pass) { OK(MissingMipsStart() == 1, "the hook didn't go in"); OK(MissingMipsStart() == 0, "the hook went in twice"); }
        FILE *l = fopen(v[2], "r"); while (fgets(line, sizeof line, l)) { line[strcspn(line, "\r\n")] = 0; if (!*line) continue; FILE *m = fopen(line, "rb"); if (!m) { OK(0, "cannot open %s", line); continue; }
            fseek(m, 0, SEEK_END); uint32_t z = ftell(m); fseek(m, 0, SEEK_SET); uint8_t *b = malloc(z), *keep = malloc(z); fread(b, 1, z, m); fclose(m); memcpy(keep, b, z); g_file = b;
            uint8_t **lv = 0; uint32_t w = 0, h = 0, gx = 0, op = 0, al = 0, fmt = 0; int r = Re("x", 0, &lv, &w, &h, &gx, &op, &al, &fmt);
            if (!pass) { files++; white += !r; OK(r == !expectBad, "without the fix: %s gave %d", line, r); }
            else { after += r; OK(r == 1 && lv, "with the fix still white: %s", line); OK(!memcmp(b, keep, z), "file changed: %s", line);
                if (r && lv) { kinds[fmt & 7]++; uint32_t *at = (uint32_t *)(b + 20), *sz = (uint32_t *)(b + 84); uint32_t W = *(uint32_t *)(b + 12), H = *(uint32_t *)(b + 16); int n = 1, s = 0; while (b[11] && (MmSide(W, n - 1) > 1 || MmSide(H, n - 1) > 1)) n++; while (MmSide(W, s) != w || MmSide(H, s) != h) s++; skipped += s > 0; w = W, h = H; uint8_t *mine = 0;
                    lv -= s; for (int i = s; i < n; i++) { uint32_t a = MmSide(w, i), d = MmSide(h, i);
                        if (sz[i]) { int same = 1; if (b[8] == 2) same = !memcmp(lv[i], b + at[i], Bytes(a, d, fmt)); else for (uint32_t k = 0; k < a * d && same; k++) { const uint8_t *q = b + at[i], *pal = b + 148 + q[k] * 4; same = !memcmp(lv[i] + k * 4, pal, 3) && (b[9] != 8 || lv[i][k * 4 + 3] == q[a * d + k]); } OK(same, "copy %d is not the file's own: %s", i, line); }
                        else { uint32_t pw = MmSide(w, i - 1), ph = MmSide(h, i - 1); if (i == s) { int q = i; while (!sz[q]) q--; if (b[8] != 2) continue; mine = malloc(1 << 22); uint8_t *t2 = malloc(1 << 22); memcpy(mine, b + at[q], sz[q]); for (q++; q < i; q++) { MmHalve(mine, MmSide(w, q - 1), MmSide(h, q - 1), t2, fmt); memcpy(mine, t2, 1 << 20); } free(t2); } uint8_t *big = Plain(i == s ? mine : lv[i - 1], pw, ph, fmt), *got = Plain(lv[i], a, d, fmt); double e = 0;
                            for (uint32_t y = 0; y < d; y++) for (uint32_t x = 0; x < a; x++) { uint32_t x1 = x * 2 + 1 < pw ? x * 2 + 1 : x * 2, y1 = y * 2 + 1 < ph ? y * 2 + 1 : y * 2; const uint8_t *p[4] = {big + (y * 2 * pw + x * 2) * 4, big + (y * 2 * pw + x1) * 4, big + (y1 * pw + x * 2) * 4, big + (y1 * pw + x1) * 4}; uint8_t o[4]; MmAverage(p, o, fmt == MM_DXT1); uint8_t *g = got + (y * a + x) * 4; for (int k = 0; k < 4; k++) e += abs(g[k] - o[k]) * (o[3] >= 128 || fmt != MM_DXT1); }
                            e /= a * d * 4; sum += e; made++; if (e > top) { top = e; snprintf(worst, sizeof worst, "%s copy %d", line, i); } free(big); free(got); } } lv += s; free(mine); } }
            if (r && lv) Free((uint8_t *)lv, 0, 0, 0); free(b); free(keep); } fclose(l); }
    OK(!g_over, "wrote past the end %d times", g_over);
    printf("%d files, %d started at a smaller copy. Without the fix: %d white. With it: %d white. Made %ld copies, mean error %.2f of 255, worst %.1f (%s). Formats DXT1 %d DXT3 %d ARGB %d DXT5 %d. %d of %d checks ok\n", files, skipped, white, files - after, made, made ? sum / made : 0, top, worst, kinds[0], kinds[1], kinds[2], kinds[7], g_n - g_bad, g_n);
    return g_bad != 0; }
