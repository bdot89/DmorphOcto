// The game tables of the HD switch, with WoW.exe's own table loaders and the real .dbc files of the packs: whatever is
// switched in whatever order, the game must see exactly what it saw when every version was kept whole (until 2 Jan 2027).
//   test_hdtables.exe <WoW.exe> <folder>     folder: what OctoBG\tools\MpqRead.ps1 -OutDir writes, <pack>\DBFilesClient_X.dbc
#include "test_wowexe.h"
#include "hdswitch/HdSwitch.c"
// --- the game's files and memory ---
typedef struct { uint8_t *b; uint32_t n, at; } Mem; static char g_dir[MAX_PATH], g_pack[64]; static uint8_t g_raw[4096]; static Mem g_rawFile = { g_raw, 4096, 0 };
static int __stdcall f_open(const char *name, void **h) { char p[MAX_PATH]; snprintf(p, sizeof p, "%s\\%s\\DBFilesClient_%s", g_dir, g_pack, strrchr(name, '\\') + 1); FILE *f = fopen(p, "rb"); if (!f) { printf("FAIL  no %s\n", p); ExitProcess(4); }
    Mem *m = calloc(1, sizeof *m); fseek(f, 0, SEEK_END); m->n = ftell(f); rewind(f); m->b = malloc(m->n + 1); fread(m->b, 1, m->n, f); fclose(f); *h = m; return 1; }
static int __stdcall f_read(void *h, void *buf, uint32_t n, uint32_t *got, void *o, int fl) { Mem *m = h; uint32_t k = m->at + n > m->n ? m->n - m->at : n; memcpy(buf, m->b + m->at, k); m->at += k; if (got) *got = k; return k == n; }
static int __stdcall f_close(void *h) { Mem *m = h; free(m->b); free(m); return 1; }
static long long g_mem, g_peak; static int g_blocks;
static void *__stdcall s_alloc(uint32_t n, const char *f, int l, int fl) { uint32_t *p = malloc(n + 16); p[0] = n; g_mem += n; g_blocks++; if (g_mem > g_peak) g_peak = g_mem; memset(p + 4, 0xCD, n); return p + 4; }
static void __stdcall s_free(void *v, const char *f, int l, int fl) { uint32_t *p = (uint32_t *)v - 4; g_mem -= p[0]; g_blocks--; memset(p + 4, 0xDD, p[0]); free(p); } // 0xDD: whoever still reads it is found out
// --- as it was: every version whole, all rows copied ---
typedef struct { const DbInfo *db; int pack; uint8_t tab[0x20]; } OldV; static OldV g_old[200]; static int g_nold; static uint8_t g_oldLive[NDBS][0x20]; static long long g_oldMem;
static void old_reload(int k, int pack, uint32_t ls) {
    const DbInfo *db = &DBS[k]; OldV *v = NULL; for (int i = 0; i < g_nold; i++) if (g_old[i].db == db && g_old[i].pack == pack) v = &g_old[i];
    if (!v) { v = &g_old[g_nold++]; v->db = db; v->pack = pack; memset(v->tab, 0, sizeof v->tab); ((DbLoad_t)db->load)(v->tab); }
    uint8_t *live = g_oldLive[k], **lidx = *(uint8_t ***)(live + 8), **tidx = *(uint8_t ***)(v->tab + 8); uint32_t lmax = *(uint32_t *)(live + 12), tmax = *(uint32_t *)(v->tab + 12), nmax = tmax > lmax ? tmax : lmax; int grow = tmax > lmax;
    for (uint32_t id = 0; !grow && id <= tmax; id++) grow = tidx[id] && !lidx[id];
    uint8_t **nidx = lidx; if (grow) { nidx = s_alloc((nmax + 1) * 4, "", 0, 0); memset(nidx, 0, (nmax + 1) * 4); memcpy(nidx, lidx, (lmax + 1) * 4); }
    for (uint32_t id = 0; id <= tmax; id++) { if (!tidx[id]) continue; if (!nidx[id]) { nidx[id] = s_alloc(ls, "", 0, 0); } memcpy(nidx[id], tidx[id], ls); }
    if (nidx != lidx) { *(uint8_t ***)(live + 8) = nidx; *(uint32_t *)(live + 12) = nmax; } }
static int is_text(const DbInfo *db, uint32_t c) { for (const uint8_t *t = db->text; *t; t++) if (*t == c) return 1; return 0; }
static int same_tables(int k, uint32_t size, const uint8_t *a, const uint8_t *b) { // what the game sees in both
    uint8_t **x = *(uint8_t ***)(a + 8), **y = *(uint8_t ***)(b + 8); uint32_t ma = *(uint32_t *)(a + 12), mb = *(uint32_t *)(b + 12), bad = 0; if (ma != mb) return 0;
    for (uint32_t id = 0; id <= ma && !bad; id++) { if (!x[id] != !y[id]) { bad = 1; printf("      %u only in %s\n", id, x[id] ? "the new one" : "the old one"); } if (!x[id] || !y[id]) continue; uint32_t *p = (uint32_t *)x[id], *q = (uint32_t *)y[id];
        for (uint32_t c = 0; c < size / 4; c++) if (is_text(&DBS[k], c) ? strcmp((char *)p[c], (char *)q[c]) != 0 : p[c] != q[c]) { bad = 1; printf("      row %u column %u: %s / %s\n", id, c, is_text(&DBS[k], c) ? (char *)p[c] : "number", is_text(&DBS[k], c) ? (char *)q[c] : "number"); break; } }
    return !bad; }
static int is_hd(const char *p) { char n[80]; snprintf(n, sizeof n, "%s.mpq", p); return PackBit(n, NULL) >= 0 && strlen(p) > 7; }
typedef char (__fastcall *Row_t)(void *rec, void *edx, void *file, const char *texts);
int main(int c, char **v) {
    setvbuf(stdout, NULL, _IONBF, 0); if (c < 3 || !WowMap(v[1])) return 2; strcpy(g_dir, v[2]); InitializeCriticalSection(&g_logLock);
    WowHook(0x6477A0, f_open); WowHook(0x648460, f_read); WowHook(0x648730, f_close); WowHook(0x6462E0, s_alloc); WowHook(0x646430, s_free);
    // 1. the text columns: the game's row reader, once with texts at one place and once at another
    int cols = 0, wrong = 0; for (size_t k = 0; k < NDBS; k++) { static uint32_t a[400], b[400]; memset(a, 0, sizeof a); memset(b, 0, sizeof b); for (int i = 0; i < 1024; i++) ((uint32_t *)g_raw)[i] = 1000 + i; g_rawFile.at = 0; ((Row_t)DBS[k].row)(a, 0, &g_rawFile, (char *)0x10000000); g_rawFile.at = 0; ((Row_t)DBS[k].row)(b, 0, &g_rawFile, (char *)0x20000000);
        for (uint32_t i = 0; i < 400; i++) { int moved = a[i] != b[i]; cols += moved; if (moved != is_text(&DBS[k], i)) { wrong++; printf("FAIL  %s column %u\n", DBS[k].file, i); } } }
    printf("      %d text columns in %u tables\n", cols, (unsigned)NDBS); SAY(cols == 68 && !wrong, "the text columns are those the game's own row readers make");
    // 2. real files, every version, random order
    srand(7); long long newMem = 0, oldMem = 0, worst = 0; double tn = 0, to = 0; int steps = 0, grown = 0; long long rn = 0, ro = 0; double tread = 0, tread2 = 0, tcopy = 0;
    for (size_t k = 0; k < NDBS; k++) {
        char pat[MAX_PATH], packs[20][64]; int np = 0; const char *file = strrchr(DBS[k].file, '\\') + 1; WIN32_FIND_DATAA fd; snprintf(pat, sizeof pat, "%s\\*", g_dir); HANDLE fh = FindFirstFileA(pat, &fd);
        do { char p[MAX_PATH]; snprintf(p, sizeof p, "%s\\%s\\DBFilesClient_%s", g_dir, fd.cFileName, file); FILE *f; if (fd.cFileName[0] != '.' && np < 20 && (f = fopen(p, "rb"))) { fclose(f); if (strcmp(fd.cFileName, "dbc") && strcmp(fd.cFileName, "patch")) strcpy(packs[np++], fd.cFileName); } /* dbc.MPQ, patch.MPQ: older row layouts */ } while (FindNextFileA(fh, &fd)); FindClose(fh);
        if (strstr(file, "SpellVisual") || !strcmp(file, "Spell.dbc")) { int m = 0; for (int i = 0; i < np; i++) if (strcmp(packs[i], "patch-Z-octo-core")) { if (m != i) strcpy(packs[m], packs[i]); m++; } np = m; } // 350,000 rows of the old core pack: not a switched table
        // what really happens to a player: all HD packs on, all off, on again
        { int on = -1, off = -1; for (int i = 0; i < np; i++) { if (on < 0 || _stricmp(packs[i], packs[on]) > 0) on = i; if (!is_hd(packs[i]) && (off < 0 || _stricmp(packs[i], packs[off]) > 0)) off = i; }
          if (on >= 0 && off >= 0 && is_hd(packs[on])) { uint8_t *live = (uint8_t *)DBS[k].table; static uint8_t t[0x20], t2[0x20]; uint32_t added; g_dbVersionCount = 0; memset(g_dbVersions, 0, sizeof g_dbVersions); memset(g_dbCurrent, 0, sizeof g_dbCurrent); g_dbKept = 0; memset(live, 0, 0x20); memset(t, 0, 0x20); memset(t2, 0, 0x20);
            strcpy(g_pack, packs[on]); ((DbLoad_t)DBS[k].load)(live); long long m0 = g_mem; double t0 = WowNow(); ((DbLoad_t)DBS[k].load)(t); double t1 = WowNow(); strcpy(g_pack, packs[off]); ((DbLoad_t)DBS[k].load)(t2); double t2_ = WowNow(); long long was = g_mem - m0; uint32_t size = db_stride(live); m0 = g_mem;
            DbVersion *d = db_version(&DBS[k], (void *)1, size); db_apply(k, d, size, &added); double t3 = WowNow(); db_apply(k, NULL, size, &added); double t4 = WowNow(); rn += g_dbKept; ro += was; tcopy += t4 - t3; tread += t3 - t2_; tread2 += t2_ - t0;
            printf("      %-30s all on %-15s all off %-18s %6u rows, highest number %8u, %6u differ: kept %5u KB, before %6lld KB\n", file, packs[on], packs[off], *(uint32_t *)(live + 4), *(uint32_t *)(live + 12), d ? d->n + d->nnew + d->ngone : 0, g_dbKept >> 10, was >> 10); } }
        // the version with the most rows is the one of the running game (all packs on), then a second time the one with the fewest
        for (int start = 0; start < 2 && np > 1; start++) {
            int first = 0; uint32_t most = 0; for (int i = 0; i < np; i++) { char p[MAX_PATH]; snprintf(p, sizeof p, "%s\\%s\\DBFilesClient_%s", g_dir, packs[i], file); FILE *f = fopen(p, "rb"); uint32_t h[5]; fread(h, 4, 5, f); fclose(f); if (!i || (start ? h[1] < most : h[1] >= most)) most = h[1], first = i; }
            g_nold = 0; g_dbVersionCount = 0; memset(g_dbVersions, 0, sizeof g_dbVersions); memset(g_dbCurrent, 0, sizeof g_dbCurrent); g_dbKept = 0; uint8_t *live = (uint8_t *)DBS[k].table; memset(live, 0, 0x20); memset(g_oldLive[k], 0, 0x20);
            strcpy(g_pack, packs[first]); long long m0 = g_mem; ((DbLoad_t)DBS[k].load)(live); long long whole = g_mem - m0; ((DbLoad_t)DBS[k].load)(g_oldLive[k]);
            uint32_t max = *(uint32_t *)(live + 12), ids[3] = {0}, size; uint8_t **idx = *(uint8_t ***)(live + 8), *foreign[3], copy[3][1024]; int nf = 0;
            size = db_stride(live); OK(size && size == db_stride(g_oldLive[k]), "%s: row size", file);
            // rows of somebody else, hung in before the first switch like DMorph's looks
            for (uint32_t id = max; id > 1 && nf < 3; id--) if (!idx[id]) { int used = 0; foreign[nf] = malloc(1024); memset(foreign[nf], 0x41 + nf, 1024); memcpy(copy[nf], foreign[nf], 1024); ids[nf++] = id; id -= id > 50 ? 7 : 0; }
            uint8_t **keepRows = malloc((max + 1) * 4); for (int i = 0; i < nf; i++) idx[ids[i]] = foreign[i]; OK(db_stride(live) == size, "%s: row size with looks in it", file); memcpy(keepRows, idx, (max + 1) * 4);
            long long a0 = g_mem, kn = 0, ko = 0; int cur = first;
            for (int s = 0; s < 14; s++) { int to1 = s == 1 ? first : rand() % np; if (s == 0) to1 = first ? 0 : np - 1; if (to1 == cur) continue; cur = to1; steps++; strcpy(g_pack, packs[cur]); uint32_t added; double t0 = WowNow(); long long m1 = g_mem; g_peak = g_mem;
                DbVersion *d = cur == first ? NULL : db_version(&DBS[k], (void *)(uintptr_t)(cur + 1), size); OK(d || cur == first, "%s %s: read", file, packs[cur]); db_apply(k, d, size, &added); double t1 = WowNow(); kn += g_mem - m1; if (g_peak - m1 > worst) worst = g_peak - m1; m1 = g_mem; old_reload(k, cur, size); ko += g_mem - m1; to += WowNow() - t1; tn += t1 - t0;
                // compare: looks aside
                uint8_t **li = *(uint8_t ***)(live + 8); uint8_t *mine[3]; for (int i = 0; i < nf; i++) { OK(li[ids[i]] == foreign[i] && !memcmp(foreign[i], copy[i], 1024), "%s: a look's row lost or written over (%u)", file, ids[i]); mine[i] = li[ids[i]]; uint8_t **oi = *(uint8_t ***)(g_oldLive[k] + 8); li[ids[i]] = oi[ids[i]]; }
                OK(same_tables(k, size, live, g_oldLive[k]), "%s step %d: %s differs from before", file, s, packs[cur]); for (int i = 0; i < nf; i++) li[ids[i]] = mine[i];
                int moved = 0; for (uint32_t id = 0; id <= max; id++) moved += keepRows[id] && li[id] != keepRows[id]; OK(!moved, "%s: %d rows at another address", file, moved); }
            grown += *(uint8_t ***)(live + 8) != idx; if (!start) { newMem += g_dbKept; oldMem += ko; } } }
    { // the safety net: a text column missing in the list -> the whole file stays, nothing points to thrown away memory
      DbInfo *lie = (DbInfo *)&DBS[0]; uint8_t keepCols[34]; DWORD old; VirtualProtect(lie, sizeof *lie, PAGE_READWRITE, &old); memcpy(keepCols, lie->text, 34); lie->text[1] = 0; uint8_t *live = (uint8_t *)lie->table; static uint8_t t2[0x20]; uint32_t added; memset(live, 0, 0x20); memset(t2, 0, 0x20); g_dbVersionCount = 0; memset(g_dbVersions, 0, sizeof g_dbVersions); memset(g_dbCurrent, 0, sizeof g_dbCurrent);
      strcpy(g_pack, "patch-Z-zhd-A2"); ((DbLoad_t)lie->load)(live); strcpy(g_pack, "patch-Z-octo-core"); ((DbLoad_t)lie->load)(t2); DbVersion *d = db_version(lie, (void *)1, 40); db_apply(0, d, 40, &added); memcpy(lie->text, keepCols, 34); SAY(same_tables(0, 40, live, t2), "a text column missing in the list: still right, only more memory"); }
    printf("      all HD packs off and on again: kept %lld KB, before %lld KB; first time off %.0f ms, on again %.1f ms (before: reading alone %.0f ms for both)\n", rn >> 10, ro >> 10, tread / 1000, tcopy / 1000, tread2 / 1000);
    printf("      %d switches; kept in all %lld KB, before %lld KB; most room needed for a moment %lld KB; %d number lists grew; %.1f ms per switch, before %.1f ms\n", steps, newMem >> 10, oldMem >> 10, worst >> 10, grown, tn / steps / 1000, to / steps / 1000);
    SAY(!g_bad, "the game sees the same tables as before, rows stay where they are, looks survive"); printf("%d of %d passed\n", g_checks - g_bad, g_checks); return g_bad != 0; }
