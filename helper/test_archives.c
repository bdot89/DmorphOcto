// Which packs the game opens, with its OWN start-up function (0x403740) running on a made-up Data folder: without our files, with
// DMorph's packs, with the HD packs alone.   test_archives.exe <WoW.exe>   (only read; own files go to the folder of this program)
#include <stdlib.h>
#define g_checks x_checks
#include "test_wowexe.h"
#include "DmorphHelper.c"
void (*HdTablesHook)(int done); int HdSwitchStart(HMODULE self, int minScale) { return 0; }
static char t_dir[MAX_PATH], t_open[64000]; static int t_opened;
static int __stdcall Open(const char *name, DWORD prio, DWORD flags, void **out) { if (strncmp(name, "Data\\", 5) == 0) { strcat(t_open, name + 5); strcat(t_open, " "); } *out = (void *)(0x1000 + ++t_opened); return 1; }
static int __fastcall Need(const char *name, int prio, int at) { t_opened++; return 1; }
static int __fastcall Disk(const char *name, int x) { return 2; } // no CD
static void __stdcall Free(void *p, const char *f, int line, int x) {} // the strings stay: a test ends soon
static void *__stdcall Get(size_t n, const char *f, int line, int x) { return calloc(1, n); }
static void *__stdcall More(void *p, size_t n, const char *f, int line, int x) { return 0; } // "not in place": the game then makes a new one and copies
static char *__stdcall Dup(const char *s, const char *f, int line) { return strdup(s); }
static int __stdcall Cmp(const char *a, const char *b, size_t n) { return _strnicmp(a, b, n); }
static void put(const char *name, int there) { char p[MAX_PATH + 64]; snprintf(p, sizeof p, "%s%s", t_dir, name); if (there) { FILE *f = fopen(p, "wb"); fputs("x", f); fclose(f); } else DeleteFileA(p); }
static const char *NAMES[] = { "patch.MPQ", "patch-2.MPQ", "patch-5.mpq", "patch-C.mpq", "patch-Z.mpq", "patch-3-old.mpq", "patch-hd-B.mpq", "patch-hd-C2.mpq", "patch-HD-i.MPQ", "patch-Z-octo-core.mpq", "patch-Z-zhd-C2.mpq", "patch-10.mpq", "patch-hd-B.mpq.part", "dbc.MPQ" };
static int line(const char *what) { char p[MAX_PATH + 64], l[300]; int n = 0; snprintf(p, sizeof p, "%sDmorphHelper_Archives.log", t_dir); FILE *f = fopen(p, "r"); while (f && fgets(l, sizeof l, f)) n += strstr(l, what) != 0; if (f) fclose(f); return n; }
int main(int c, char **v) {
    setvbuf(stdout, NULL, _IONBF, 0); if (c < 3 || !WowMap(v[1])) return 2; int mode = atoi(v[2]), many = c > 3 ? atoi(v[3]) : 0; // 0 nothing, 1 DMorph, 2 HD alone, 3 both files, 4 HD alone but another WoW.exe
    GetModuleFileNameA(NULL, t_dir, sizeof t_dir); strrchr(t_dir, '\\')[1] = 0; SetCurrentDirectoryA(t_dir); CreateDirectoryA("Data", NULL); char n[300];
    for (int i = 0; i < sizeof NAMES / sizeof *NAMES; i++) { snprintf(n, sizeof n, "Data\\%s", NAMES[i]); put(n, 1); } for (int i = 0; i < 80; i++) { snprintf(n, sizeof n, "Data\\patch-hd-X%02d.mpq", i); put(n, i < many); }
    put("DmorphHelper_Archives.txt", mode == 1 || mode == 3); put("DmorphHelper_HDSwitch.txt", mode >= 2); put("DmorphHelper_Archives.log", 0);
    WowHook(0x648DD0, Open); WowHook(0x403B00, Need); WowHook(0x4022D0, Disk); WowHook(0x646430, Free); WowHook(0x6462E0, Get); WowHook(0x646320, More); WowHook(0x64A620, Dup); WowHook(0x64A4C0, Cmp);
    *(void **)0x88246C = GetProcAddress(GetModuleHandleA("kernel32"), "FindFirstFileW"); *(void **)0x882470 = GetProcAddress(GetModuleHandleA("kernel32"), "FindNextFileW");
    if (mode == 4) *(uint8_t *)0x403764 = 0x90;
    ArchiveStart(); if (mode == 4) *(uint8_t *)0x403764 = 0x68; ((void (*)(void))0x403740)();
    // A to Z: a later one wins
    static const char *WANT[] = { "patch.MPQ patch-2.MPQ patch-5.mpq patch-C.mpq patch-Z.mpq ", "patch.MPQ patch-10.mpq patch-2.MPQ patch-3-old.mpq patch-5.mpq patch-C.mpq patch-hd-B.mpq patch-hd-C2.mpq patch-HD-i.MPQ patch-Z-octo-core.mpq patch-Z-zhd-C2.mpq patch-Z.mpq ",
        "patch.MPQ patch-2.MPQ patch-5.mpq patch-C.mpq patch-hd-B.mpq patch-hd-C2.mpq patch-HD-i.MPQ patch-Z.mpq " };
    const char *want = WANT[mode == 4 ? 0 : mode == 3 ? 1 : mode]; printf("mode %d: %s\n", mode, many ? "many packs" : t_open);
    if (!many) OK(!strcmp(t_open, want), "opened\n  %s\nwanted\n  %s", t_open, want); else { int k = 0; for (char *p = t_open; (p = strstr(p, "patch-hd-X")); p++) k++; OK(k == (mode ? many : 0), "%d of %d", k, many); }
    OK(*(uint32_t *)0x8826B4 >= (uint32_t)t_opened, "room %u for %d", *(uint32_t *)0x8826B4, t_opened); OK(*(uint32_t *)0x8826B8 <= *(uint32_t *)0x8826B4, "more in use than room");
    OK(line(" ON") == (mode >= 1 && mode <= 3), "log on"); OK(line("HD packs alone") == (mode == 2), "log which"); OK(line("NOT DONE") == (mode == 4), "log not done"); OK(memcmp((void *)0x82EDBC, mode >= 1 && mode <= 3 ? "patch-*.MPQ" : "patch-?.MPQ", 12) == 0, "the pattern"); OK(*(uint32_t *)0x403765 == (mode == 2 ? (uint32_t)&ArchiveFound : 0x4039B0), "the finder");
    printf("%d of %d checks ok\n", x_checks - g_bad, x_checks); return g_bad != 0;
}
