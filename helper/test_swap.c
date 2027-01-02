// A changed texture on a toggle: taken over whole (adopt_gxtex) against read a second time at the next draw, with the
// game's own code (read, decode, create, upload, bind) on real .blp files and a made-up Direct3D device that keeps
// what it is given. WoW.exe is only read.   test_swap.exe <WoW.exe> <list of .blp files>
static int g_swap = 1;
#define SWAP_TEXTURES g_swap
#include "test_wowexe.h"
#include "hdswitch/HdSwitch.c"
#undef OK
#define OK(c, ...) do { g_checks++; if (!(c)) { if (g_bad++ < 30) { printf("FAIL  " __VA_ARGS__); puts(""); } } } while (0)
#include "MissingMips.h"

// --- the made-up Direct3D ---
typedef struct Tex { void **vt; int ref; uint32_t w, h, levels, usage, fmt; uint8_t *bits[16]; uint32_t size[16]; struct { void **vt; struct Tex *t; int level; } surf[16]; } Tex;
static int g_live, g_created, g_sets; static Tex *g_bound[8]; static uint64_t g_uploaded;
static uint32_t Row(uint32_t w, uint32_t fmt) { return fmt == 0x31545844 ? (w + 3) / 4 * 8 : fmt >> 24 ? (w + 3) / 4 * 16 : fmt == 21 || fmt == 22 ? w * 4 : w * 2; }
static uint32_t Rows(uint32_t h, uint32_t fmt) { return fmt >> 24 ? (h + 3) / 4 : h; }
static int __stdcall TexRelease(Tex *t) { if (--t->ref) return t->ref; for (int i = 0; i < 16; i++) free(t->bits[i]); free(t); g_live--; return 0; }
static int __stdcall TexSurface(Tex *t, uint32_t level, void **out) { if (level >= t->levels) return -1; t->ref++; *out = &t->surf[level]; return 0; }
typedef struct { void **vt; Tex *t; int level; } Surf;
static int __stdcall SurfRelease(Surf *s) { return TexRelease(s->t); }
static int __stdcall SurfLock(Surf *s, struct { int32_t pitch; uint8_t *bits; } *out, const RECT *r, uint32_t flags) {
    Tex *t = s->t; uint32_t w = max(t->w >> s->level, 1), pitch = Row(w, t->fmt); out->pitch = pitch; out->bits = t->bits[s->level];
    if (r) { OK(r->left == 0 && r->top == 0, "a part of the picture is locked"); } g_uploaded += t->size[s->level]; return 0; }
static int __stdcall SurfUnlock(Surf *s) { return 0; }
static void *g_texVt[40], *g_surfVt[40], *g_devVt[130];
static int __stdcall DevCreate(void *d, uint32_t w, uint32_t h, uint32_t levels, uint32_t usage, uint32_t fmt, uint32_t pool, Tex **out, void *sh) {
    Tex *t = calloc(1, sizeof *t); t->vt = g_texVt, t->ref = 1, t->w = w, t->h = h, t->levels = levels, t->usage = usage, t->fmt = fmt; g_live++, g_created++;
    for (uint32_t i = 0; i < levels && i < 16; i++) { t->size[i] = Row(max(w >> i, 1), fmt) * Rows(max(h >> i, 1), fmt); t->bits[i] = malloc(t->size[i]); memset(t->bits[i], 0xCD, t->size[i]); t->surf[i].vt = g_surfVt, t->surf[i].t = t, t->surf[i].level = i; }
    *out = t; return 0; }
static int __stdcall DevSetTexture(void *d, uint32_t stage, Tex *t) { if (t) t->ref++; if (g_bound[stage]) TexRelease(g_bound[stage]); g_bound[stage] = t; g_sets++; return 0; }
static int __stdcall DevSet3(void *d, uint32_t a, uint32_t b, uint32_t c) { return 0; }

// --- what the game's code needs around it ---
static char g_files[6000][300]; static int g_nFiles; static int g_reads; static uint64_t g_readBytes;
typedef struct { uint8_t *b; uint32_t n; } File;
static int __stdcall FileOpen(void *a, const char *name, int flag, File **out) { FILE *f = fopen(g_files[atoi(name)], "rb"); if (!f) return 0; File *o = malloc(sizeof *o); fseek(f, 0, SEEK_END); o->n = ftell(f); fseek(f, 0, SEEK_SET); o->b = malloc(o->n); fread(o->b, 1, o->n, f); fclose(f); *out = o; g_reads++; return 1; }
static uint32_t __stdcall FileSize(File *f, uint32_t *hi) { if (hi) *hi = 0; return f->n; }
static int __stdcall FileRead(File *f, void *to, uint32_t n, uint32_t *got, void *a, void *b) { if (n > f->n) n = f->n; memcpy(to, f->b, n); g_readBytes += n; if (got) *got = n; return 1; }
static int __stdcall FileClose(File *f) { free(f->b); free(f); return 1; }
static void *__stdcall MemAlloc(uint32_t n, const char *f, int l, int flags) { return calloc(1, n + 64); }
static int __stdcall MemFree(void *p, const char *f, int l, int flags) { free(p); return 1; }
static void *__stdcall MemReAlloc(void *p, uint32_t n, const char *f, int l, int flags) { return realloc(p, n + 64); }
static int Nothing(void) { return 0; }
static void *g_statusVt[8] = {Nothing, Nothing, Nothing, Nothing, Nothing, Nothing, Nothing, Nothing};
static uint8_t *g_dev;
typedef void(__thiscall *RsSet_t)(void *dev, int state, void *value); typedef void(__thiscall *Flush_t)(void *dev, int all);
static void Draw(void *gx, int stage) { ((RsSet_t)0x593710)(g_dev, 0x17 + stage, gx); ((Flush_t)0x594210)(g_dev, 0); }
static uint8_t *NewTexture(int file) { // the game's first load
    uint8_t *t = calloc(1, 0x400); sprintf((char *)t + TEX_NAME, "%d", file); *(void **)(t + 0x124) = g_statusVt;
    File *f; FileOpen(0, (char *)t + TEX_NAME, 0, &f); void *fake[8] = {0}; fake[1] = f->b; *(void **)(t + TEX_ASYNC) = fake;
    int r = ((TexProcess_t)ADDR_TEX_PROCESS)(t); *(void **)(t + TEX_ASYNC) = NULL; FileClose(f);
    if (!r || !*(void **)(t + TEX_GX)) { free(t); return NULL; } return t; }
static void EndTexture(uint8_t *t) { Draw(NULL, 0); ((GxTexRelease_t)ADDR_GXTEX_DESTROY)(*(void **)(t + TEX_GX)); free(t); }
static int SamePicture(const Tex *a, const Tex *b) { if (!a || !b || a->w != b->w || a->h != b->h || a->levels != b->levels || a->usage != b->usage || a->fmt != b->fmt) return 0; for (uint32_t i = 0; i < a->levels; i++) if (memcmp(a->bits[i], b->bits[i], a->size[i])) return 0; return 1; }
static Tex *Copy(const Tex *a) { Tex *t; DevCreate(0, a->w, a->h, a->levels, a->usage, a->fmt, 0, &t, 0); g_created--, g_live--; for (uint32_t i = 0; i < a->levels; i++) memcpy(t->bits[i], a->bits[i], a->size[i]); return t; }
static void Rename(uint8_t *t, int file) { sprintf((char *)t + TEX_NAME, "%d", file); }
static void EmptyPool(void) { ((void (*)(void))0x449010)(); }
int main(int c, char **v) {
    setvbuf(stdout, 0, _IONBF, 0); if (!WowMap(v[1])) return 2;
    FILE *l = fopen(v[2], "r"); while (g_nFiles < 6000 && fgets(g_files[g_nFiles], 300, l)) { g_files[g_nFiles][strcspn(g_files[g_nFiles], "\r\n")] = 0; g_nFiles += *g_files[g_nFiles] != 0; } fclose(l);
    WowHook(0x6462E0, MemAlloc), WowHook(0x646430, MemFree), WowHook(0x6477C0, FileOpen), WowHook(0x6487F0, FileSize), WowHook(0x648460, FileRead), WowHook(0x648730, FileClose);
    WowHook(0x409AEF, Nothing), WowHook(0x4420B0, Nothing), WowHook(0x42B790, Nothing), WowHook(0x59FC50, 0), *(uint8_t *)0x59FC50 = 0xB8, *(uint32_t *)0x59FC51 = 0x100000, *(uint8_t *)0x59FC55 = 0xC2, *(uint16_t *)0x59FC56 = 4;
    *(uint32_t *)0xC15C4C = 0x100000, *(uint32_t *)0xC15C40 = 64 << 20, *(void **)0xC15C48 = malloc(64 << 20); // the buffer files are read into
    ((void (*)(void))0x447C40)(), ((void (*)(void))0x447D50)(); *(void **)0xB05D14 = calloc(1, 64 << 20);
    g_texVt[2] = TexRelease, g_texVt[18] = TexSurface, g_surfVt[2] = SurfRelease, g_surfVt[13] = SurfLock, g_surfVt[14] = SurfUnlock;
    g_devVt[23] = DevCreate, g_devVt[65] = DevSetTexture, g_devVt[67] = DevSet3, g_devVt[69] = DevSet3; static void *d3d[1]; d3d[0] = g_devVt;
    g_dev = calloc(1, 0x4000); *(uint8_t **)ADDR_GX_DEVICE = g_dev; *(uint32_t *)g_dev = 0x809EF8; *(void **)(g_dev + 0x38A8) = d3d; *(int *)(g_dev + 0xF2C) = 1; static void *stub; stub = &stub; *(void **)(g_dev + GXDEV_TEXSTUB) = stub;
    uint32_t *caps = (uint32_t *)(g_dev + 0x23C); caps[0] = 8, caps[0x40 / 4] = caps[0x44 / 4] = caps[0x48 / 4] = 1, caps[0xA8 / 4] = 1; for (int i = 0; i < 4; i++) caps[0x50 / 4 + i] = 1, caps[0x60 / 4 + i] = 4096;
    *(uint32_t *)(g_dev + 0x24) = 4096, *(void **)(g_dev + 0x2C) = calloc(4096, 4), *(uint32_t *)(g_dev + 0x30) = 64, *(void **)(g_dev + GXDEV_STATES) = calloc(0x100, 24), *(void **)(g_dev + GXDEV_SENT) = calloc(0x100, 16);
    *(uint32_t *)(g_dev + 0x2834) = 0x4C, *(uint8_t **)(g_dev + 0x2838) = g_dev + 0x2838, *(uint32_t *)(g_dev + 0x283C) = (uint32_t)(g_dev + 0x2838) | 1;
    OK(MissingMipsStart() == 1, "MissingMips.h did not go in");

    int pairs = 0, whole = 0, refused = 0; /* 1024 and more a side: the game has no room for them (0x4484BF) */ double time[2] = {0, 0}; uint64_t bytes[2] = {0, 0}; int reads[2] = {0, 0}, creates[2] = {0, 0};
    for (int i = 0; i < g_nFiles; i++) {
        int from = (i * 7 + 13) % g_nFiles; uint8_t *first = NewTexture(i); if (!first) { refused++; continue; } EmptyPool();
        Tex *got[2] = {0, 0}; uint32_t mem[2], live[2], count[2]; int base = g_live; uint32_t baseMem = *(uint32_t *)(g_dev + GXDEV_TEXMEM), fields[2][7];
        for (g_swap = 0; g_swap < 2; g_swap++) {
            uint8_t *t = NewTexture(from); if (!t) break; uint8_t *gx = *(uint8_t **)(t + TEX_GX); Draw(gx, 0);
            OK(g_bound[0] == *(Tex **)(gx + GXTEX_D3D), "the draw did not bind the texture"); Draw(NULL, 0); Rename(t, i);
            g_reads = g_created = 0, g_readBytes = g_uploaded = 0; int had = g_texSwapped; double t0 = WowNow();
            OK(reload_texture(t) == 1, "reload failed: %s", g_files[i]); Draw(gx, 0); time[g_swap] += WowNow() - t0;
            reads[g_swap] += g_reads, creates[g_swap] += g_created, bytes[g_swap] += g_uploaded; if (g_swap) { int w = g_texSwapped - had; whole += w; OK(g_reads == (w ? 1 : 2), "%d reads", g_reads); }
            OK(*(uint8_t **)(t + TEX_GX) == gx && *(uint8_t **)(gx + GXTEX_USERARG) == t && *(uint32_t *)(gx + GXTEX_USERFUNC) == ADDR_TEX_BLP_CALLBACK, "the object or its callback changed");
            OK(g_bound[0] && g_bound[0] == *(Tex **)(gx + GXTEX_D3D) && !gx[GXTEX_RECREATE] && !gx[GXTEX_DIRTY], "not ready after the draw");
            got[g_swap] = Copy(g_bound[0]); memcpy(fields[g_swap], gx + GXTEX_DESC, 28); EmptyPool(); mem[g_swap] = *(uint32_t *)(g_dev + GXDEV_TEXMEM), live[g_swap] = g_live, count[g_swap] = *(uint32_t *)(g_dev + 0x84);
            EndTexture(t); EmptyPool(); OK(g_live == base && *(uint32_t *)(g_dev + GXDEV_TEXMEM) == baseMem, "something is left over: %d textures, %u bytes", g_live - base, *(uint32_t *)(g_dev + GXDEV_TEXMEM) - baseMem); }
        g_swap = 1; if (!got[1]) { EndTexture(first); continue; } pairs++;
        OK(SamePicture(got[0], got[1]), "not the same picture as before: %s", g_files[i]); OK(!memcmp(fields[0], fields[1], 28), "other description: %s", g_files[i]);
        OK(mem[0] == mem[1] && live[0] == live[1] && count[0] == count[1], "other counters: %u %u, %u %u, %u %u", mem[0], mem[1], live[0], live[1], count[0], count[1]);
        for (int k = 0; k < 2; k++) { g_live++; TexRelease(got[k]); } EndTexture(first); EmptyPool(); }
    OK(refused * 20 < g_nFiles, "%d of %d files do not load", refused, g_nFiles);
    printf("%d changes: %d taken over whole, %d (small copies missing in the file) the old way. Before: %d reads, %d textures made, %.0f MB written, %.2f ms each. Now: %d, %d, %.0f MB, %.2f ms\n", pairs, whole, pairs - whole,
        reads[0], creates[0], bytes[0] / 1048576.0, time[0] / 1000 / pairs, reads[1], creates[1], bytes[1] / 1048576.0, time[1] / 1000 / pairs);
    SAY(g_bad == 0, "same picture in every copy, same description, same counters, nothing left over");

    // a stage that goes on holding the texture: the game sends a texture only when the value changes
    int bad = g_bad, good = -1; for (int i = 0; i < g_nFiles && good < 0; i++) { uint8_t *t = NewTexture(i); if (!t) continue; Rename(t, i); int had = g_texSwapped; reload_texture(t); if (g_texSwapped > had) good = i; EndTexture(t); } int other = good + 1;
    for (int way = 0; way < 3 && good >= 0; way++) { uint8_t *t = NewTexture(other), *o = NewTexture(good); uint8_t *gx = *(uint8_t **)(t + TEX_GX), *ogx = *(uint8_t **)(o + TEX_GX); Draw(gx, 3); Tex *old = g_bound[3];
        if (way == 1) ((RsSet_t)0x593710)(g_dev, 0x1A, NULL); // the value is on its way to "none" when the switch happens
        if (way == 2) ((RsSet_t)0x593710)(g_dev, 0x1A, ogx);
        Rename(t, good); int had = g_texSwapped; reload_texture(t); OK(g_texSwapped == had + 1, "not taken over"); OK(g_bound[3] == old, "the device changed before the draw");
        Draw(gx, 3); OK(g_bound[3] == *(Tex **)(gx + GXTEX_D3D), "way %d: the stage still shows the old picture", way); int sets = g_sets; Draw(gx, 3); OK(g_sets == sets, "sent again without need"); Draw(NULL, 3); EndTexture(t), EndTexture(o); }
    SAY(good >= 0 && g_bad == bad, "a stage that held the texture shows the new picture at the next draw"); bad = g_bad;

    // the texture pool emptied while a stage still remembers a texture of it: a new one at the same address is another picture
    { int wrong[2] = {0, 0}, same = 0; for (int way = 0; way < 2; way++) for (int i = 0; i < 1000 && good >= 0; i++) { uint8_t *t = NewTexture(good); uint8_t *gx = *(uint8_t **)(t + TEX_GX); Draw(gx, 3); ((GxTexRelease_t)ADDR_GXTEX_RELEASE)(gx); free(t); if (way) empty_texture_pool(); else EmptyPool();
        uint8_t *n = NewTexture(other), *ngx = *(uint8_t **)(n + TEX_GX); same += way && ngx == gx; Draw(ngx, 3); wrong[way] += g_bound[3] != *(Tex **)(ngx + GXTEX_D3D); Draw(NULL, 3); Draw(NULL, 0); EndTexture(n); }
      printf("      pool emptied: %d of 1000 new textures at the old address; the old picture shown %d times without, %d times with the stages set to none\n", same, wrong[0], wrong[1]); SAY(!wrong[1], "emptying the pool never leaves an old picture on a new texture"); }
    bad = g_bad;

    // device lost: nothing can be made; today's way, and the picture is there when the device is back
    { uint8_t *t = NewTexture(other), *r = NewTexture(good); uint8_t *gx = *(uint8_t **)(t + TEX_GX); EmptyPool(); *(int *)(g_dev + 0xF2C) = 0; Rename(t, good); int had = g_texSwapped; OK(reload_texture(t) == 1, "reload"); OK(g_texSwapped == had && gx[GXTEX_RECREATE], "took over an unfinished texture");
      *(int *)(g_dev + 0xF2C) = 1; Draw(gx, 0); OK(SamePicture(g_bound[0], *(Tex **)(*(uint8_t **)(r + TEX_GX) + GXTEX_D3D)), "device back: not the new picture"); EndTexture(t), EndTexture(r); EmptyPool(); }
    // twice before a draw, and a switch on a texture that still waits to be made again
    { uint8_t *t = NewTexture(other), *r = NewTexture(good); uint8_t *gx = *(uint8_t **)(t + TEX_GX); g_swap = 0; Rename(t, good); reload_texture(t); OK(gx[GXTEX_RECREATE], "waits"); g_swap = 1; int had = g_texSwapped; reload_texture(t), reload_texture(t); OK(g_texSwapped == had + 2, "twice"); Draw(gx, 0); OK(SamePicture(g_bound[0], *(Tex **)(*(uint8_t **)(r + TEX_GX) + GXTEX_D3D)), "twice: not the new picture"); EndTexture(t), EndTexture(r); EmptyPool(); }
    OK(g_live == 0 && *(uint32_t *)(g_dev + GXDEV_TEXMEM) == 0 && *(uint32_t *)(g_dev + 0x84) == 0, "left over at the end: %d textures, %u bytes, %u objects", g_live, *(uint32_t *)(g_dev + GXDEV_TEXMEM), *(uint32_t *)(g_dev + 0x84));
    SAY(g_bad == bad, "device lost, two switches in a row, a texture that was still waiting");
    printf("%d of %d passed\n", g_checks - g_bad, g_checks); return g_bad != 0; }
