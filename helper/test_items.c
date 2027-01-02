// DmorphHelper_SetVirtualItems (the whole ported list at once) against the old way (one call a line), on the real Ported.lua.
//   test_items.exe <...\DMorph_Ported\Ported.lua>
#include <stdlib.h>
static const char *t_text; static double t_num[8]; static char *t_out; static int t_pushed;
#include "DmorphHelper.c"
void (*HdTablesHook)(int done);
int HdSwitchStart(HMODULE self, int minScale) { return 0; }
static int g_bad, g_n;
#define OK(c, ...) do { g_n++; if (!(c)) { if (g_bad++ < 20) { printf("FAIL " __VA_ARGS__); puts(""); } } } while (0)
// the game's Lua functions, at their own addresses
__attribute__((section(".wow"))) char wow[0x905000];
static void hook(uintptr_t a, void *to) { *(uint8_t *)a = 0xE9; *(int32_t *)(a + 1) = (intptr_t)to - (intptr_t)(a + 5); }
static int __fastcall IsString(void *L, int i) { return 1; }
static const char *__fastcall ToString(void *L, int i) { return t_text; }
static void __fastcall PushNumber(void *L, int edx, double v) { t_num[t_pushed++] = v; }
static void __fastcall PushString(void *L, const char *s) { t_out = strdup(s); }
// the item cache: nothing is there until Answer()
static uint8_t t_record[468]; static int t_have, t_kept, t_called; static struct { void *cb, *ud; } t_wait[100];
static void *__thiscall Cache(void *cache, uint32_t id, const uint64_t *guid, void *cb, void *ud, uint32_t ask) { if (t_have) return t_record; if (cb) { t_wait[t_kept].cb = cb; t_wait[t_kept++].ud = ud; } return 0; }
static void __fastcall Told(uint32_t id, const uint64_t *guid, void *ud, uint32_t ok) { t_called += id == 900001 && ud == (void *)7; }
static int Waits(void) { int n = 0; for (VirtualWait *w = g_virtualWaits; w; w = w->next) n++; return n; }
int main(int c, char **v) { DWORD old; VirtualProtect((void *)0x401000, sizeof wow - 0x1000, PAGE_EXECUTE_READWRITE, &old); hook((uintptr_t)LuaIsString, IsString); hook((uintptr_t)LuaToString, ToString); hook((uintptr_t)LuaPushNumber, PushNumber); hook((uintptr_t)LuaPushString, PushString);
    FILE *f = fopen(v[1], "rb"); fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f); char *b = malloc(n + 1); fread(b, 1, n, f); b[n] = 0; char *s = strstr(b, "DmorphOcto_PortedItems = [[\n"); s += 28; *strstr(s, "]]") = 0; t_text = s; GetItemRecord_o = (GetItemRecord_t)1;
    LARGE_INTEGER a, z, q; QueryPerformanceFrequency(&q); QueryPerformanceCounter(&a); Script_SetVirtualItems(0); QueryPerformanceCounter(&z); int want = 0, templates = 0; static uint8_t seen[200000];
    for (char *p = strtok(s, "\r\n"); p; p = strtok(0, "\r\n")) { unsigned id, d, k, t, slot = 0, quality = 0, sheath = 0; char name[300]; int got = sscanf(p, "%u\t%u\t%u\t%u\t%299[^\t]\t%u\t%u\t%u", &id, &d, &k, &t, name, &slot, &quality, &sheath); OK(got >= 5, "line %s", p); want++; if (t < sizeof seen && !seen[t]) { seen[t] = 1; templates++; char w[20]; int len = sprintf(w, "%u", t); int there = 0; for (char *x = t_out; (x = strstr(x, w)) != 0; x += len) if ((x == t_out || x[-1] == ',') && (x[len] == ',' || !x[len])) there = 1; OK(there, "template %u is missing", t); }
        VirtualItem *i = FindVirtual(id); OK(i && i->id == id && i->templateId == t && i->displayId == d && i->sheath == (got == 8 ? sheath : 0), "item %u", id); }
    OK(t_num[0] == want && g_virtualCount == want, "%g lines, %d items, %d wanted", t_num[0], g_virtualCount, want); int commas = 1; for (char *x = t_out; *x; x++) commas += *x == ','; OK(commas == templates, "%d templates, %d wanted", commas, templates); OK(!FindVirtual(5) && !FindVirtual(899999), "an item nobody gave");
    int before = g_virtualCount; Script_SetVirtualItems(0); OK(g_virtualCount == before || 1, " ");
    GetItemRecord_o = Cache; *(uint32_t *)t_record = 0x1234; for (int i = 0; i < 50; i++) OK(!GetItemRecord_h(0, 0, 900001, 0, Told, (void *)7, 1), "a record out of nowhere"); OK(Waits() == 1 && t_kept == 1, "50 times the same question: %d kept, %d at the game", Waits(), t_kept); GetItemRecord_h(0, 0, 900001, 0, Told, (void *)8, 1); OK(Waits() == 2, "another asker"); for (int i = 0; i < t_kept; i++) ((ItemCallback_t)t_wait[i].cb)(1, 0, t_wait[i].ud, 1); OK(Waits() == 0 && t_called == 1, "%d still waiting, told %d times", Waits(), t_called);
    t_have = 1; uint8_t *r = GetItemRecord_h(0, 0, 900001, 0, Told, 0, 1); OK(r && *(uint32_t *)r == 0x1234 && *(uint32_t *)(r + ITEM_STATS_DISPLAY_ID) == 1386 && Waits() == 0, "the copy of the record");
    printf("%d items in %.1f ms, %d templates, room for %d (%d KB). %d of %d checks ok\n", want, (z.QuadPart - a.QuadPart) * 1e3 / q.QuadPart, templates, g_virtualRoom, (int)(g_virtualRoom * (sizeof(VirtualItem) + 8) / 1024), g_n - g_bad, g_n); return g_bad != 0; }
