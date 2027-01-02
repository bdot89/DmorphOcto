// Tests for the HD switch next to a full DMorph install (1 Jan 2027). Uses HD Switch's own fake game (hdswitch/harness.c)
// with 84 archives, and the real code of WoW.exe around the empty-row crash. Run: sh helper/test_hdswitch.sh <WoW.exe>
#define main harness_main
#include "hdswitch/harness.c"
#undef main
#include "PackNames.h"
#include "RowGuard.h"
#define OK(c, name) do { g_count++; if (c) printf("ok    %s\n", name); else { g_fail++; printf("FAIL  %s\n", name); } } while (0)

static int yes(const char *p, int b) { (void)p; (void)b; return 1; }
static int no(const char *p, int b) { (void)p; (void)b; return 0; }

#define BIG 84
typedef struct { char path[64]; const char *files[6]; } Big;
static Big g_big[BIG];
static uint8_t *g_bigArc[BIG];
#define MODELS "DBFilesClient\\CreatureModelData.dbc"
#define SOUNDS "DBFilesClient\\SoundEntries.dbc"
static int big_has(int i, const char *name) {
    for (int k = 0; k < 6 && g_big[i].files[k]; k++) if (!_stricmp(g_big[i].files[k], name)) return 1;
    return 0;
}
static int __fastcall big_search(void *arc, const char *name, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t a4, uint32_t a5) {
    (void)a1; (void)a2; (void)a4; (void)a5;
    for (int i = 0; i < BIG; i++) {
        if (arc && arc != g_bigArc[i]) continue;
        if (big_has(i, name)) { if (a3) *(int *)(uintptr_t)a3 = i; return 1; }
    }
    return 0;
}
// 0 C's tables merged with DMorph's, 1 HD A with its tables, 61-62 S and C's tables with the server's, 2-62 DMorph, 63 lava W, 64 login l, 65 HD C, 66 HD B, 67 login c, 68-72 server, 83 model.MPQ
static void big_world(const char *nameB) {
    static const char *const fixed[][2] = { { "0", "patch-Z-zhd-C2.mpq" }, { "1", "patch-Z-zhd-A2.mpq" }, { "61", "patch-hd-S2.mpq" }, { "63", "patch-W.mpq" },
        { "64", "patch-l.mpq" }, { "65", "patch-hd-C.mpq" }, { "67", "Patch-c.mpq" }, { "68", "patch-5.mpq" }, { "83", "model.MPQ" } };
    memset(g_big, 0, sizeof g_big);
    for (int i = 0; i < BIG; i++) sprintf(g_big[i].path, i < 63 ? "Data\\patch-Z-octo-%d.mpq" : "Data\\base%d.MPQ", i);
    for (size_t k = 0; k < sizeof fixed / sizeof fixed[0]; k++) sprintf(g_big[atoi(fixed[k][0])].path, "Data\\%s", fixed[k][1]);
    sprintf(g_big[66].path, "Data\\%s", nameB);
    const char *hut = "World\\Hut.m2", *cs = "DBFilesClient\\CharSections.dbc", *skin = "Character\\Human\\Male\\HumanMaleSkin00_00.blp";
    g_big[1].files[0] = cs; g_big[1].files[1] = skin; g_big[1].files[2] = "VanillaHelpers\\ResizeCharacterSkin.txt";
    g_big[2].files[0] = cs; g_big[3].files[0] = skin;
    g_big[64].files[0] = "Interface\\GlueXML\\AccountLogin.lua"; g_big[67].files[0] = "Interface\\GlueXML\\AccountLogin.lua";
    g_big[66].files[0] = hut; g_big[66].files[1] = "World\\OnlyHd.m2";
    strcpy(g_big[62].path, "Data\\patch-hd-C2.mpq"); g_big[61].files[0] = SOUNDS; g_big[69].files[0] = SOUNDS;
    g_big[0].files[0] = g_big[2].files[1] = g_big[62].files[0] = g_big[65].files[0] = g_big[68].files[0] = MODELS;
    g_big[83].files[0] = hut; g_big[83].files[1] = skin; g_big[83].files[2] = cs;
    for (int i = 0; i < BIG; i++) {
        if (!g_bigArc[i]) g_bigArc[i] = VirtualAlloc(NULL, 0x400, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        strcpy((char *)g_bigArc[i] + 0x3C, g_big[i].path);
        *(int *)(g_bigArc[i] + 0x148) = 200 - i;
    }
    for (int i = 0; i < BIG; i++) *(uintptr_t *)(g_bigArc[i] + 4) = i + 1 < BIG ? (uintptr_t)g_bigArc[i + 1] : 1;
    *(uintptr_t *)0x00C53FE0 = (uintptr_t)g_bigArc[0];
    put_jmp(0x006549AC, (void *)big_search);
}
static int at(const char *name) { int out = -1; return SEARCH(0, name, 0, 0, (uint32_t)(uintptr_t)&out, 0, 0) == 1 ? out : -1; }
static void list(char *out) {
    FakeL L; lua_reset(&L); int n = call_lua("HDPack_List", &L); *out = 0;
    for (int i = 0; i < n; i += 2) strcat(out, L.v[i].s);
}
static void start_dir(const char *dll) {
    GetFullPathNameA(dll, sizeof g_gameDir, g_gameDir, NULL); *strrchr(g_gameDir, '\\') = 0;
    write_server("play.octowow.st", "N'Zoth"); build_world();
}
// A copy of what ducielperf.dll does (read from its code): a 5-byte jump on the search, remembers name -> archive for good,
// "not found" too, and answers from that without asking anyone.
typedef int (__fastcall *Search7)(void *, const char *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
static struct { char name[128]; int r, arc; } g_cache[64];
static int g_cached, g_cacheHits; static Search7 g_cacheNext;
static int __fastcall cache_search(void *arc, const char *name, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t a4, uint32_t a5) {
    if (arc || !name) return g_cacheNext(arc, name, a1, a2, a3, a4, a5);
    for (int i = 0; i < g_cached; i++) if (!_stricmp(g_cache[i].name, name)) { g_cacheHits++; if (a3) *(int *)(uintptr_t)a3 = g_cache[i].arc; return g_cache[i].r; }
    int from = -1, r = g_cacheNext(arc, name, a1, a2, (uint32_t)(uintptr_t)&from, a4, a5);
    strcpy(g_cache[g_cached].name, name); g_cache[g_cached].r = r; g_cache[g_cached++].arc = from;
    if (a3) *(int *)(uintptr_t)a3 = from;
    return r;
}
static void cache_install(void) {
    uint8_t *p = (uint8_t *)0x006549A0, *t = VirtualAlloc(NULL, 32, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE); DWORD old;
    if (*p == 0xE9) { t[0] = 0xE9; *(int *)(t + 1) = (int)((uintptr_t)p + 5 + *(int *)(p + 1) - ((uintptr_t)t + 5)); }
    else { memcpy(t, p, 9); t[9] = 0xE9; *(int *)(t + 10) = (int)((uintptr_t)p + 9 - ((uintptr_t)t + 14)); }
    g_cacheNext = (Search7)t; VirtualProtect(p, 16, PAGE_EXECUTE_READWRITE, &old);
    *p = 0xE9; *(int *)(p + 1) = (int)((uintptr_t)cache_search - ((uintptr_t)p + 5));
}
// order: 1 the cache loads after the helper (this PC), 0 before it (Octo Installer's list)
static int with_cache(const char *dll, int after, int startOff) {
    char ini[MAX_PATH + 32], packs[64], what[160]; start_dir(dll); big_world("patch-hd-B.mpq");
    sprintf(ini, "%s\\DmorphHelper_HDSwitch.ini", g_gameDir); DeleteFileA(ini);
    if (startOff) WritePrivateProfileStringA("HDToggle", "off", "B", ini);
    if (!after) cache_install();
    HMODULE h = LoadLibraryA(dll); int (*start)(HMODULE, int) = h ? (void *)GetProcAddress(h, "HdSwitchStart") : NULL;
    const char *say = after ? "cache after us" : "cache before us";
#define OKC(c, s) do { sprintf(what, "%s%s: %s", say, startOff ? ", started with B off" : "", s); OK(c, what); } while (0)
    OKC(start && start(h, 1), "starts");
    if (!start) return 1;
    if (after) cache_install();
    const char *hut = "World\\Hut.m2", *login = "Interface\\GlueXML\\AccountLogin.lua", *skin = "Character\\Human\\Male\\HumanMaleSkin00_00.blp", *cs = "DBFilesClient\\CharSections.dbc";
    at("Some\\First.file"); ((void (*)(void))0x0048FE9C)(); list(packs);
    OKC(!strcmp(packs, "ABCS"), "packs listed");
    if (!startOff) { OKC(at(hut) == 66 && at(hut) == 66 && at(skin) == 1 && at(cs) == 1, "all on: HD"); set_pack("B", 0); apply_packs(); }
    OKC(at(hut) == 83, "B off: the game's own building");
    OKC(at("World\\OnlyHd.m2") == 66, "B off: a file only HD has still opens");
    set_pack("B", 1); apply_packs(); OKC(at(hut) == 66, "B on again: HD building");
    for (int i = 0; i < 6; i++) { set_pack("B", i & 1); apply_packs(); if (at(hut) != (i & 1 ? 66 : 83)) { OKC(0, "switching six times"); break; } if (i == 5) OKC(1, "switching six times"); }
    set_pack("A", 0); apply_packs(); OKC(at(skin) == 3 && at(cs) == 2, "A off: DMorph's skin and tables");
    set_pack("A", 1); apply_packs(); OKC(at(skin) == 1 && at(cs) == 1, "A on again: HD skin, merged tables");
    at(login); int hits = g_cacheHits; OKC(at(login) == 64 && g_cacheHits == hits + 1, "other files keep the cache's speed");
    OKC(at("VanillaHelpers\\ResizeCharacterSkin.txt") == -1, "skin-size file hidden");
    return g_fail != 0;
}
static int original(const char *dll) {   // HD Switch 1.2.7 as released, its own pack name, 84 archives
    char ini[MAX_PATH + 32], packs[64]; start_dir(dll); big_world("patch-B.mpq");
    sprintf(ini, "%s\\HDToggle.ini", g_gameDir); DeleteFileA(ini); WritePrivateProfileStringA("HDToggle", "updatecheck", "0", ini);
    if (!LoadLibraryA(dll)) return 1;
    ((void (*)(void))0x0048FE9C)(); list(packs); set_pack("B", 0); apply_packs();
    printf("original HD Switch: lists '%s'; building with B off comes from archive %d (the game's own is 83)\n", packs, at("World\\Hut.m2"));
    return 0;
}
static int ours(const char *dll) {
    char ini[MAX_PATH + 32], packs[64]; start_dir(dll); big_world("patch-hd-B.mpq");
    sprintf(ini, "%s\\DmorphHelper_HDSwitch.ini", g_gameDir); DeleteFileA(ini);
    HMODULE h = LoadLibraryA(dll); int (*start)(HMODULE, int) = h ? (void *)GetProcAddress(h, "HdSwitchStart") : NULL;
    OK(start && start(h, 1), "starts from the helper");
    if (!start) return 1;
    ((void (*)(void))0x0048FE9C)(); list(packs);
    OK(!strcmp(packs, "ABCS"), "only the HD packs are listed: no login screens, no lava pack");
    OK(at("World\\Hut.m2") == 66, "B on: HD building");
    OK(set_pack("B", 0), "B can be switched off"); apply_packs();
    OK(at("World\\Hut.m2") == 83, "B off: the game's own building, archive 84 of 84");
    OK(at("World\\OnlyHd.m2") == 66, "B off: a file only HD has still opens");
    OK(at("Interface\\GlueXML\\AccountLogin.lua") == 64, "login screen untouched");
    const char *skin = "Character\\Human\\Male\\HumanMaleSkin00_00.blp", *cs = "DBFilesClient\\CharSections.dbc";
    OK(at(skin) == 1 && at(cs) == 1, "A on: HD skin, merged tables");
    set_pack("A", 0); apply_packs();
    OK(at(skin) == 3, "A off: DMorph's skin, not the old 1.12 one");
    OK(at(cs) == 2, "A off: DMorph's tables");
    OK(!set_pack("Z", 0), "the old merged tables can't be switched by hand");
    OK(at("VanillaHelpers\\ResizeCharacterSkin.txt") == -1, "skin-size file hidden: the skin is enlarged once only");
    OK(at(MODELS) == 0, "creatures on, with DMorph: the tables merged with DMorph's");
    set_pack("S", 0); apply_packs(); OK(at(MODELS) == 0 && at(SOUNDS) == 69, "sounds off: the creatures keep their tables"); set_pack("S", 1); apply_packs(); OK(at(SOUNDS) == 61, "sounds on again");
    set_pack("C", 0); apply_packs(); OK(at(MODELS) == 2, "creatures off, with DMorph: DMorph's own table");
    g_big[0].files[0] = g_big[2].files[1] = NULL; // the same game without any DMorph pack
    *(uint32_t *)(g_bigArc[0] + 0x140) = *(uint32_t *)(g_bigArc[2] + 0x140) = 7; // (other files opened: what a name was found in is remembered per archive)
    OK(at(MODELS) == 68, "creatures off, without DMorph: the server's table");
    set_pack("C", 1); apply_packs(); OK(at(MODELS) == 62, "creatures on, without DMorph: server + HD");
    // the skin as DMorph sets it up, every HD pack off
    static const uintptr_t v512[] = { 0x477930, 0x477935, 0x4760A8, 0x4760AD, 0x476792, 0x476797 }, v1024[] = { 0x477CA1, 0x477DD1, 0x477F43 };
    commit_at(0x0044AF00, 0x100); commit_at(0x00476000, 0x2000); commit_at(0x00B42400, 0x100);
    for (int i = 0; i < 6; i++) *(uint32_t *)v512[i] = 512;
    for (int i = 0; i < 3; i++) *(uint32_t *)v1024[i] = 1024;
    for (int i = 0; i < 40; i++) ((uint32_t *)0x00B42450)[i] = (uint32_t)(i + 1) * 2;
    ((void (*)(void))0x00402B07)(); set_pack("C", 0); apply_packs();
    int ok = 1;
    for (int i = 0; i < 2; i++) ok &= *(uint32_t *)v512[i] == 512;
    for (int i = 0; i < 40; i++) ok &= ((uint32_t *)0x00B42450)[i] == (uint32_t)(i + 1) * 2;
    OK(ok, "all HD off: DMorph's skin size stays");
    {
        LARGE_INTEGER f, a, b; QueryPerformanceFrequency(&f); QueryPerformanceCounter(&a);
        for (int i = 0; i < 20000; i++) at("World\\Hut.m2");
        QueryPerformanceCounter(&b);
        printf("      a file lookup with packs off: %.1f microseconds (fake archives)\n", (double)(b.QuadPart - a.QuadPart) * 1e6 / f.QuadPart / 20000);
    }
    return g_fail != 0;
}
static uint32_t g_ecx, g_edi; static int g_zf;
static void __attribute__((noinline)) enter(uintptr_t to, uint32_t eax, uint32_t edi, void *frame) {
    uint32_t c, d; uint8_t z;
    __asm__ volatile("pushl %%ebp\n pushl %%esi\n movl %4,%%esi\n movl %4,%%ebp\n call *%3\n sete %2\n popl %%esi\n popl %%ebp\n"
        : "=c"(c), "+D"(edi), "=b"(z) : "d"(to), "S"(frame), "a"(eax) : "memory", "cc");
    d = edi; g_ecx = c; g_edi = d; g_zf = z;
}
static int guard(const char *exe, int on) {
    FILE *f = fopen(exe, "rb");
    if (!f) { printf("FAIL  no %s\n", exe); return 1; }
    fseek(f, 0x77000, SEEK_SET); commit_at(0x477000, 0x2000);
    if (fread((void *)0x477000, 1, 0x2000, f) != 0x2000) return 1;
    fclose(f);
    if (on) OK(RowGuardStart() == 4, "all four places guarded in the real WoW.exe code");
    // one race, skin colours 0-1; colour 1 has no row
    static uint32_t colours[2] = { 0, 1 }, vars[3] = { 2, 0, 0 }, sects[10] = { 1, 0 }, comp[32]; static const void *rows[2];
    vars[2] = (uint32_t)(uintptr_t)colours; sects[1] = (uint32_t)(uintptr_t)vars;
    commit_at(0xB42300, 0x100); commit_at(0xC0DF60, 0x20);
    *(uint32_t *)0xB4231C = (uint32_t)(uintptr_t)sects; *(const void **)0xC0DF6C = rows; *(int *)0xC0DF70 = 0;
    comp[9] = 1;
    if (!on) printf("without the guard: calling the game's code with a missing row...\n"), fflush(stdout);
    ((void (__thiscall *)(void *))0x478160)(comp);
    if (!on) { printf("no crash?\n"); return 1; }
    OK(g_rowMissing == 1 && g_rowWho[0][0] == 1 && g_rowWho[0][3] == 1, "missing row: no crash, noted with its colour");
    static uint32_t frame[200]; frame[3] = 1; frame[0x208 / 4] = 77;
    for (int i = 1; i < 4; i++) *(uint8_t *)(uintptr_t)g_rowBack[i] = 0xC3;
    enter(0x47827A, 0, 0, frame); OK(g_ecx == (uint32_t)(uintptr_t)g_rowEmpty && g_zf, "second place: empty picture");
    enter(0x478366, 0, 0, frame); OK(g_ecx == (uint32_t)(uintptr_t)g_rowEmpty && g_edi == 1, "third place: empty picture");
    enter(0x4787FD, 0, 0, frame); OK(g_ecx == 77 && g_edi == (uint32_t)(uintptr_t)g_rowNone, "fourth place: empty row");
    OK(g_rowMissing == 4, "all four noted");
    return g_fail != 0;
}
int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0); SetErrorMode(SEM_NOGPFAULTERRORBOX | SEM_FAILCRITICALERRORS);
    if (argc < 2) return 2;
    if (!strcmp(argv[1], "names")) {
        OK(PackBit("Data\\patch-hd-B.mpq", no) == 1, "patch-hd-B"); OK(PackBit("Data\\PATCH-HD-c.MPQ", no) == 2, "any case");
        OK(PackBit("Data\\patch-Z-zhd-A.mpq", no) == 0, "patch-Z-zhd-A"); OK(PackBit("Data\\patch-Z-zzhd.mpq", no) == 25 && PackBit("Data\\patch-hd-zz.mpq", no) == 25, "the first test builds' tables");
        OK(PackBit("Data\\patch-hd-C2.mpq", no) == 2 && PackBit("Data\\patch-Z-zhd-A2.mpq", no) == 0, "a pack's own repairs count as that pack"); OK(PackBit("Data\\patch-hd-C3.mpq", no) == -1 && PackBit("Data\\patch-hd-22.mpq", no) == -1, "other endings don't");
        OK(PackBit("Data\\patch-A.mpq", yes) == 0 && PackBit("Data\\patch-A.mpq", no) == -1, "plain letter only when allowed");
        OK(PackBit("Data\\patch-Z-octo-core.mpq", yes) == -1 && PackBit("Data\\patch-Z-octo-zskin.mpq", yes) == -1, "never a DMorph pack");
        OK(PackBit("Data\\patch-5.mpq", yes) == -1 && PackBit("Data\\patch.MPQ", yes) == -1 && PackBit("", yes) == -1, "never a server or game archive");
    } else if (!strcmp(argv[1], "original")) return original(argv[2]);
    else if (!strcmp(argv[1], "switch")) ours(argv[2]);
    else if (!strcmp(argv[1], "cache")) with_cache(argv[2], argv[3][0] == '1', argv[3][1] == 'o');
    else if (!strcmp(argv[1], "guard")) guard(argv[2], 1);
    else if (!strcmp(argv[1], "noguard")) return guard(argv[2], 0);
    printf("%d of %d passed\n", g_count - g_fail, g_count);
    return g_fail != 0;
}
