// Every look from the slim tables + LookRows.h against the same look from the full tables, both loaded by the game's own code.
//   test_looks.exe <WoW.exe> <folder with the full tables> <folder from slimlooks.js>      WoW.exe is only read.
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include "LookRows.h"
__attribute__((section(".wow"))) char wow[0x8c0000];
static const char *g_dir; static int g_opens, g_bad, g_n; static double g_mem;
#define OK(c, ...) do { g_n++; if (!(c)) { if (g_bad++ < 25) { printf("FAIL " __VA_ARGS__); puts(""); } } } while (0)
static LONG CALLBACK veh(EXCEPTION_POINTERS *e) { printf("FAULT at %p touching %p\n", e->ExceptionRecord->ExceptionAddress, (void *)e->ExceptionRecord->ExceptionInformation[1]); fflush(stdout); ExitProcess(3); }
static int __stdcall Open2(int z, const char *name, int flag, void **h) { char p[600]; snprintf(p, sizeof p, "%s\\%s", g_dir, name); for (char *c = p; *c; c++) if (*c == '\\') *c = '/'; *h = fopen(p, "rb"); g_opens++; return *h != 0; }
static int __stdcall Open1(const char *name, void **h) { return Open2(0, name, 0, h); }
static uint32_t __stdcall Size(FILE *f, uint32_t *hi) { long a = ftell(f); fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, a, SEEK_SET); if (hi) *hi = 0; return n; }
static int __stdcall Read(FILE *f, void *b, uint32_t n, uint32_t *got, void *o, int u) { uint32_t g = fread(b, 1, n, f); if (got) *got = g; return g == n; }
static int __stdcall Close(FILE *f) { fclose(f); return 1; }
static void *__stdcall Alloc(uint32_t n, const char *f, int l, int flags) { g_mem += n; void *p = malloc(n); if (!p) { printf("no room for %u\n", n); ExitProcess(4); } return p; }
static int __cdecl Oops1(uint32_t code, const char *fmt, const char *a, uint32_t b, uint32_t c) { printf("the game's loader complained: "); printf(fmt, a, b, c); puts(""); ExitProcess(5); return 0; }
static int __cdecl Oops2(const char *fmt, const char *a) { return Oops1(0, fmt, a, 0, 0); }
static void hook(uintptr_t a, void *to) { *(uint8_t *)a = 0xE9; *(int32_t *)(a + 1) = (intptr_t)to - (intptr_t)(a + 5); }
static const struct { const char *name; uintptr_t load, at; int cols; } T[4] = { { "Spell", 0x54FFD0, 0xC0D780, 173 }, { "SpellVisual", 0x5508E0, 0xC0D730, 16 }, { "SpellVisualKit", 0x550690, 0xC0D744, 35 }, { "SpellVisualEffectName", 0x550460, 0xC0D758, 5 } };
static int Text(int t, int c) { return t == 0 ? LookIsText(c) : t == 3 ? c == 1 || c == 2 : 0; }
static void Load(const char *dir) { g_dir = dir; g_mem = 0; for (int t = 0; t < 4; t++) { LookTable *L = (LookTable *)T[t].at; memset(L, 0, sizeof *L); ((void(__fastcall *)(void *, void *))T[t].load)(L, 0); OK(L->loaded, "%s did not load", T[t].name); } }
int main(int c, char **v) { setvbuf(stdout, 0, _IONBF, 0); AddVectoredExceptionHandler(1, veh); FILE *f = fopen(v[1], "rb"); DWORD old; static uint8_t head[0x1000]; fread(head, 1, sizeof head, f);
    IMAGE_NT_HEADERS32 *nt = (void *)(head + *(uint32_t *)(head + 0x3C)); IMAGE_SECTION_HEADER *s = IMAGE_FIRST_SECTION(nt); VirtualProtect((void *)0x401000, sizeof wow - 0x1000, PAGE_EXECUTE_READWRITE, &old);
    for (int i = 0; i < nt->FileHeader.NumberOfSections; i++) { uint32_t at = 0x400000 + s[i].VirtualAddress, n = s[i].SizeOfRawData; if (at + n > 0x401000 + sizeof wow) continue; fseek(f, s[i].PointerToRawData, SEEK_SET); fread((void *)at, 1, n, f); } fclose(f);
    hook(0x6477A0, Open1); hook(0x6477C0, Open2); hook(0x6487F0, Size); hook(0x648460, Read); hook(0x648730, Close); hook(0x6462E0, Alloc); hook(0x64CF80, Oops1); hook(0x64D0E0, Oops2);
    LookTable full[4], slim[4]; DWORD t0 = GetTickCount(); Load(v[2]); DWORD t1 = GetTickCount(); double mFull = g_mem; for (int t = 0; t < 4; t++) full[t] = *(LookTable *)T[t].at;
    DWORD t2 = GetTickCount(); Load(v[3]); DWORD t3 = GetTickCount(); double mSlim = g_mem; for (int t = 0; t < 4; t++) { slim[t] = *(LookTable *)T[t].at; OK(slim[t].highest == full[t].highest, "%s: highest number %d, was %d", T[t].name, (int)slim[t].highest, (int)full[t].highest); }
    printf("WoW's own loader: full tables %.1f MB (%lu ms), slim %.1f MB (%lu ms), saved %.1f MB\n", mFull / 1048576, t1 - t0, mSlim / 1048576, t3 - t2, (mFull - mSlim) / 1048576);
    // the lists the game makes from all rows at the start (0x61F5B0: 14 effects by name) must come out the same
    uint32_t pick[2][14]; for (int k = 0; k < 2; k++) { *(LookTable *)T[3].at = k ? slim[3] : full[3]; ((int(__cdecl *)(void))0x61F5B0)(); memcpy(pick[k], (void *)0xC4DF30, sizeof pick[k]); } OK(!memcmp(pick[0], pick[1], sizeof pick[0]), "the game's own 14 effects differ"); int have = 0; for (int i = 0; i < 14; i++) have += pick[1][i] != 0; printf("the game's own effects by name: %d of 14 found, the same in both\n", have);
    // junk numbers must not be made
    int32_t junk[] = { 0, 1, 949999, 969000, 1399999, full[0].highest + 1, 0x7FFFFFFF, -5 }; for (int i = 0; i < 8; i++) OK(LookMake(junk[i]) == (junk[i] > 0 && junk[i] <= full[0].highest && full[0].by[junk[i]] != 0), "number %d", (int)junk[i]);
    int looks = 0, wrong = 0; DWORD t4 = GetTickCount(); g_opens = 0; for (int id = 1; id <= full[0].highest; id++) if (full[0].by[id] && !slim[0].by[id]) { looks++; if (!LookMake(id)) { wrong++; OK(0, "look %d was not made", id); } } DWORD t5 = GetTickCount();
    printf("%d looks made in %lu ms (%d files read), %.0f bytes each\n", looks, t5 - t4, g_opens, (double)g_lookBytes / (looks ? looks : 1)); OK(looks > 1000, "only %d looks", looks); uint32_t made = g_lookMade; for (int id = 1; id <= full[0].highest; id += 97) if (full[0].by[id]) LookMake(id); OK(g_lookMade == made, "a look was made twice");
    long rows = 0, cells = 0; for (int t = 0; t < 4; t++) { LookTable *now = (LookTable *)T[t].at; for (int id = 0; id <= full[t].highest; id++) { uint32_t *a = full[t].by[id], *b = now->by[id]; if (!a && !b) continue; rows++; if (!a || !b) { OK(0, "%s %d only in the %s", T[t].name, id, a ? "full tables" : "slim ones"); continue; }
        int same = 1, at = -1; for (int k = 0; k < T[t].cols; k++) { cells++; if (Text(t, k) ? strcmp((char *)a[k], (char *)b[k]) != 0 : a[k] != b[k]) { same = 0; at = k; break; } } OK(same, "%s %d column %d differs", T[t].name, id, at); } }
    printf("%ld rows, %ld values compared. %d of %d checks ok\n", rows, cells, g_n - g_bad, g_n); return g_bad != 0; }
