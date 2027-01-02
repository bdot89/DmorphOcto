// The name cache of the HD switch against the way it was done before, with WoW.exe's own archive search (0x6549A0) and the
// name tables of the real packs: every name, many switch settings, the same answer; then the time of both.
//   test_hdnames.exe <WoW.exe> <Data folder> <file with names, one per line>      (all only read)
#include "test_wowexe.h"
#include "hdswitch/HdSwitch.c"
#define BEFORE_ARCHIVES 200
static uint8_t *g_list[BEFORE_ARCHIVES]; static char g_path[BEFORE_ARCHIVES][MAX_PATH]; static int g_nlist;
// --- as it was until 2 Jan 2027 ---
static int old_bit(const void *arc, const char *path) {
    static struct { const void *arc; int bit; char path[MAX_PATH]; } seen[MAX_ARCHIVES]; static int n;
    for (int i = 0; i < n; i++) if (seen[i].arc == arc) { if (strcmp(seen[i].path, path) != 0) seen[i].bit = PackBit(path, plain_ok); return seen[i].bit; }
    int bit = PackBit(path, plain_ok); if (n < MAX_ARCHIVES) { seen[n].arc = arc; seen[n].bit = bit; snprintf(seen[n].path, MAX_PATH, "%s", path); n++; } return bit;
}
static int old_snapshot(ArcInfo *out, int max) {
    int n = 0; EnterCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK);
    for (uintptr_t a = *(uintptr_t *)ADDR_ARCHIVE_HEAD; a && !(a & 1) && n < max; a = *(uintptr_t *)(a + ARC_NEXT)) { out[n].arc = (void *)a; out[n].bit = old_bit((void *)a, (char *)(a + ARC_NAME)); out[n].prio = *(int *)(a + ARC_PRIO); n++; }
    LeaveCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK); return n;
}
static void *old_resolve(const char *name, LONG mask) {
    ArcInfo list[MAX_ARCHIVES]; int n = old_snapshot(list, MAX_ARCHIVES), i, inOff = 0, firstOff = 0;
    for (i = 0; i < n && !inOff; i++) if (list[i].bit >= 0 && (mask & (1L << list[i].bit)) && archive_lookup(list[i].arc, name)) inOff = 1;
    if (!inOff) return NULL;
    mask |= (1L << MERGE_PACK_BIT) | FIX_PACKS;
    for (i = 0; i < n; i++) { if (!archive_lookup(list[i].arc, name)) continue; if (list[i].bit < 0 || !(mask & (1L << list[i].bit))) return firstOff ? list[i].arc : NULL; firstOff = 1; }
    return NULL;
}
static void *old_owner(const char *name, LONG mask) {
    void *a = old_resolve(name, mask); if (a) return a;
    ArcInfo list[MAX_ARCHIVES]; int n = old_snapshot(list, MAX_ARCHIVES);
    for (int i = 0; i < n; i++) { int r = archive_lookup(list[i].arc, name); if (r) return r == 1 ? list[i].arc : NULL; }
    return NULL;
}
static int old_touched(const char *name, LONG changed) {
    ArcInfo list[MAX_ARCHIVES]; int n = old_snapshot(list, MAX_ARCHIVES);
    for (int i = 0; i < n; i++) if (list[i].bit >= 0 && (changed & (1L << list[i].bit)) && archive_lookup(list[i].arc, name)) return 1;
    return 0;
}
static int old_in_hd(const char *name) { return old_touched(name, 0x3FFFFFF); }
// --- the packs: header, name table and block table, as 0x655BF0 leaves them in memory ---
static uint32_t g_all[0x500];
static void crypt(uint32_t *p, uint32_t n, const char *key) { uint32_t k = 0x7FED7FED, s = 0xEEEEEEEE;
    for (; *key; key++) { uint32_t c = (uint8_t)*key; if (c >= 'a' && c <= 'z') c -= 32; k = g_all[0x300 + c] ^ (k + s); s = c + k + s * 33 + 3; } s = 0xEEEEEEEE;
    for (uint32_t i = 0; i < n; i++) { s += g_all[0x400 + (k & 0xFF)]; uint32_t v = p[i] ^ (k + s); k = ((~k << 21) + 0x11111111) | (k >> 11); s = v + s * 33 + 3; p[i] = v; } }
static int add_pack(const char *dir, const char *file) {
    char path[MAX_PATH]; snprintf(path, sizeof path, "%s\\%s", dir, file); HANDLE h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    uint32_t head[8]; DWORD got; if (h == INVALID_HANDLE_VALUE) return 0;
    if (!ReadFile(h, head, sizeof head, &got, NULL) || got != sizeof head || head[0] != 0x1A51504D) { CloseHandle(h); return 0; }
    uint32_t hashes = head[6], blocks = head[7], *ht = malloc(hashes * 16), *bt = malloc(blocks * 16); LARGE_INTEGER at;
    at.QuadPart = head[4]; SetFilePointerEx(h, at, NULL, FILE_BEGIN); ReadFile(h, ht, hashes * 16, &got, NULL); at.QuadPart = head[5]; SetFilePointerEx(h, at, NULL, FILE_BEGIN); ReadFile(h, bt, blocks * 16, &got, NULL); CloseHandle(h);
    crypt(ht, hashes * 4, "(hash table)"); crypt(bt, blocks * 4, "(block table)");
    for (uint32_t i = 0; i < hashes; i++) { ((uint8_t *)(ht + i * 4))[11] = ht[i * 4 + 3] < blocks && (bt[ht[i * 4 + 3] * 4 + 3] & 0x02000000); }
    uint8_t *a = calloc(1, 0x2A0); *(uint32_t *)(a + 0x38) = 1; snprintf((char *)a + 0x3C, 260, "Data\\%s", file); *(uint32_t *)(a + 0x140) = 0x1000 + g_nlist; *(int *)(a + 0x148) = 1000 - g_nlist;
    *(uint32_t *)(a + 0x164) = hashes; *(uint32_t *)(a + 0x168) = blocks; uint8_t *b2 = calloc(blocks, 0x2C); for (uint32_t i = 0; i < blocks; i++) memcpy(b2 + i * 0x2C, bt + i * 4, 16); free(bt);
    *(void **)(a + 0x290) = b2; *(void **)(a + 0x294) = ht; snprintf(g_path[g_nlist], MAX_PATH, "%s", file); g_list[g_nlist++] = a; return 1;
}
static int later(const void *a, const void *b) { const char *x = a, *y = b; int px = !_strnicmp(x, "patch", 5), py = !_strnicmp(y, "patch", 5); return px != py ? py - px : -_stricmp(x, y); }
static char **g_name; static int g_names_n;
static void **g_want; static volatile LONG g_wrong, g_stop, g_done; // the game opens files from several threads
static DWORD WINAPI opener(void *arg) { uint32_t x = (uint32_t)(uintptr_t)arg * 7919 + 1; while (!g_stop) { x = x * 1103515245 + 12345; int i = (int)((x >> 8) % (uint32_t)g_names_n); if (resolve(g_name[i], 0x1F) != g_want[i]) InterlockedIncrement(&g_wrong); InterlockedIncrement(&g_done); } return 0; }
int main(int c, char **v) {
    setvbuf(stdout, NULL, _IONBF, 0); if (c < 4 || !WowMap(v[1])) return 2;
    uint32_t seed = 0x00100001; for (int i = 0; i < 256; i++) for (int k = 0; k < 5; k++) { seed = (seed * 125 + 3) % 0x2AAAAB; uint32_t hi = (seed & 0xFFFF) << 16; seed = (seed * 125 + 3) % 0x2AAAAB; g_all[k * 256 + i] = hi | (seed & 0xFFFF); }
    *(uint32_t **)0xC53FBC = g_all; InitializeCriticalSection((LPCRITICAL_SECTION)0xC53FF0); InitializeCriticalSection((LPCRITICAL_SECTION)0xC54008); InitializeCriticalSection(&g_logLock); name_table_init();
    char pat[MAX_PATH]; static char files[BEFORE_ARCHIVES][MAX_PATH]; int nf = 0; snprintf(pat, sizeof pat, "%s\\*.mpq", v[2]); WIN32_FIND_DATAA fd; HANDLE fh = FindFirstFileA(pat, &fd);
    if (fh != INVALID_HANDLE_VALUE) do { if (nf < BEFORE_ARCHIVES) strcpy(files[nf++], fd.cFileName); } while (FindNextFileA(fh, &fd));
    qsort(files, nf, sizeof files[0], later); for (int i = 0; i < nf; i++) add_pack(v[2], files[i]);
    for (int i = 0; i < g_nlist; i++) *(uintptr_t *)(g_list[i] + 4) = i + 1 < g_nlist ? (uintptr_t)g_list[i + 1] : 1;
    *(uintptr_t *)ADDR_ARCHIVE_HEAD = (uintptr_t)g_list[0]; g_stormSearch = (StormSearch_t)ADDR_STORM_SEARCH;
    int hd = 0; for (int i = 0; i < g_nlist; i++) hd += old_bit(g_list[i], (char *)g_list[i] + 0x3C) >= 0; printf("%d archives, %d of them HD packs\n", g_nlist, hd); SAY(g_nlist > 20 && hd > 3, "the real packs are there");
    char line[600]; FILE *f = fopen(v[3], "rb"); while (f && fgets(line, sizeof line, f)) { line[strcspn(line, "\r\n")] = 0; if (!*line) continue; if (!(g_names_n & 4095)) g_name = realloc(g_name, (g_names_n + 4096) * sizeof *g_name); g_name[g_names_n++] = strdup(line); }
    SAY(g_names_n > 100, "names read"); int n = g_names_n;
    // the same answers, whatever is switched off
    static const LONG masks[] = { 1 << 1, 1 << 0, 1 << 2, (1 << 0) | (1 << 6) | (1 << 19), (1 << 1) | (1 << 3) | (1 << 4), 0x1FFFFFF & ~(1 << 25), 1 << 18, 1 << 7 }; int in = 0, two = 0; static long by[4]; double t0 = WowNow();
    for (int pass = 0; pass < 2; pass++) for (int i = 0; i < n; i++) { const char *s = g_name[i]; Holders h; holders(s, &h); int was = old_in_hd(s); in += !pass && was; two += !pass && h.n > 2; OK((h.packs != 0) == was, "in an HD pack: %s", s);
        LONG a = masks[(i + pass) & 7], b = i & 8 ? 0 : masks[(i + pass + 3) & 7]; void *o1 = old_resolve(s, a), *n1 = resolve(s, a); OK(o1 == n1, "resolve %s: %s, before %s", s, arc_label(n1), arc_label(o1));
        if (was) { void *w, *l; int m = file_moved(s, a ^ b, a, b, &w, &l); by[m]++; int t = old_touched(s, a ^ b); OK((m != 0) == t, "touched %s", s); if (t) { void *ow = old_owner(s, a), *ol = old_owner(s, b); OK(w == ow && l == ol && (m == 2) == (ow != ol), "owner %s: %s, before %s", s, arc_label(l), arc_label(ol)); } } }
    printf("      %d names, %d in an HD pack, %d in three archives or more; %ld moved, %ld stayed, %ld not touched (%.1f s)\n", n, in, two, by[2], by[1], by[0], (WowNow() - t0) / 1e6); SAY(!g_bad, "same answers as before for every name and every setting tried");
    for (int i = 0; i < 2000 && i < n; i++) { char up[600]; int k = 0; for (const char *s = g_name[i]; *s; s++, k++) up[k] = *s == '\\' ? '/' : (char)(k & 1 ? toupper(*s) : tolower(*s)); up[k] = 0; OK(resolve(up, 2) == old_resolve(up, 2), "other spelling %s", up); uint32_t hits = g_nameHits; Holders h; holders(g_name[i], &h); OK(g_nameHits == hits + 1, "other spelling is not the same entry: %s", up); }
    SAY(!g_bad, "upper/lower case and / are the same file");
    { char odd[] = "World\\\xFC\xE4.blp"; OK(resolve(odd, 2) == old_resolve(odd, 2), "odd letters"); }
    // an archive opens and closes: nothing old may be remembered
    { const char *probe = NULL; for (int i = 0; i < n && !probe; i++) if (old_resolve(g_name[i], 1 << 1)) probe = g_name[i];
      if (probe) { void *a = resolve(probe, 1 << 1); int k = 0; while (g_list[k] != a) k++; uintptr_t *before = k ? (uintptr_t *)(g_list[k - 1] + 4) : (uintptr_t *)ADDR_ARCHIVE_HEAD, next = *(uintptr_t *)(g_list[k] + 4); uint16_t e = g_arcs.epoch; *before = next; void *o = old_resolve(probe, 1 << 1); SAY(a && resolve(probe, 1 << 1) == o && o != a && g_arcs.epoch == (uint16_t)(e + 1), "an archive closed: the remembered answers are gone"); *before = (uintptr_t)a; SAY(resolve(probe, 1 << 1) == a, "opened again: the old answer"); } else SAY(0, "no name to try closing with"); }
    { int held = 0, yes = 0; for (int i = 0; i < n && i < 20000; i++) { uint32_t key[3]; name_key(g_name[i], key); for (int k = i % 7; k < g_nlist; k += 7) { int m = may_hold(g_list[k], key), r = g_stormSearch(g_list[k], g_name[i], 0, 0, 0, 0, 0); held += r != 0; yes += m; OK(m || !r, "name table says no, Storm yes: %s", g_name[i]); } } printf("      name table asked first: %d yes, Storm found %d\n", yes, held); }
    SAY(!g_bad, "never a wrong no from the name tables");
    { g_want = calloc(n, sizeof *g_want); for (int i = 0; i < n; i++) g_want[i] = old_resolve(g_name[i], 0x1F); HANDLE t[6]; for (int i = 0; i < 6; i++) t[i] = CreateThread(NULL, 0, opener, (void *)(uintptr_t)i, 0, NULL);
      for (int i = 0; i < 60; i++) { Sleep(20); EnterCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK); g_arcs.sig[0] ^= 1; LeaveCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK); } g_stop = 1; WaitForMultipleObjects(6, t, TRUE, 20000); printf("      six threads at once: %ld lookups, %ld wrong\n", g_done, g_wrong); SAY(!g_wrong && g_done > 10000, "several threads, the memory thrown away 60 times meanwhile"); }
    // time, per name: 4,000 names spread over the list
    int m = n < 4000 ? n : 4000, step = n / m; volatile int sink = 0; double a, b;
#define TIME(what, ...) do { a = WowNow(); for (int i = 0; i < m; i++) { const char *s = g_name[i * step]; __VA_ARGS__; } b = WowNow(); printf("      %-62s %7.2f us per name\n", what, (b - a) / m); } while (0)
    TIME("the game's own search (always there, for comparison)", sink += g_stormSearch(0, s, 0, 0, 0, 0, 0)); TIME("the game's own search, again", sink += g_stormSearch(0, s, 0, 0, 0, 0, 0));
    TIME("open with a pack off, before (cache in front of us: twice)", sink += old_in_hd(s); sink += old_resolve(s, 2) != 0); g_arcs.epoch++; g_arcs.sig[0] ^= 1;
    TIME("open with a pack off, now: first time", Holders h; holders(s, &h); sink += resolve_in(&h, 2) != 0); TIME("open with a pack off, now: again", Holders h; holders(s, &h); sink += resolve_in(&h, 2) != 0);
    TIME("one picture or model in a refresh, before", if (old_touched(s, 0x3FFFFFF)) sink += old_owner(s, 0) != old_owner(s, 0x1FFFFFF)); g_arcs.sig[0] ^= 1;
    TIME("one picture or model in a refresh, now: first time", void *w, *l; sink += file_moved(s, 0x3FFFFFF, 0, 0x1FFFFFF, &w, &l)); TIME("one picture or model in a refresh, now: again", void *w, *l; sink += file_moved(s, 0x3FFFFFF, 0, 0x1FFFFFF, &w, &l));
    a = WowNow(); for (int i = 0; i < 100000; i++) { EnterCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK); archives_check(); LeaveCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK); } printf("      of that: looking whether the archive list changed                %7.2f us\n", (WowNow() - a) / 100000); printf("      memory of the cache %u KB\n", (unsigned)(NAME_SETS * NAME_WAYS * sizeof(NameEntry) / 1024));
    printf("%d of %d passed\n", g_checks - g_bad, g_checks); return g_bad != 0;
}
