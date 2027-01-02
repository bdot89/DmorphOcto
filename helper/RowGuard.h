// Empty character rows (1 Jan 2027). The skin painter looks up a CharSections row by number at four places and uses it
// without checking that it is there: no row = ERROR #132 at 0x004781B1 (MarcoH, 16 Dec 2026, HD packs next to ours).
// With the guard it gets an empty row (no pictures) instead, so that piece isn't painted, and the first ones are noted.
#ifndef ROWGUARD_H
#define ROWGUARD_H
#include <windows.h>
#include <stdint.h>
#include <string.h>
static const char g_rowEmpty[4] = "";
// CharSections: ID, race, sex, section, variation, colour, three pictures, flags
const void *g_rowNone[16] __asm__("_g_rowNone") = { 0, 0, 0, 0, 0, 0, g_rowEmpty, g_rowEmpty, g_rowEmpty };
volatile LONG g_rowMissing __asm__("_g_rowMissing") = 0;
uint32_t g_rowWho[8][4];    // site, race, sex, colour of the first eight (only site 1 knows who)
static void __cdecl __attribute__((used)) RowNote(uint32_t site, const uint32_t *comp) __asm__("_RowNote");
static void __cdecl RowNote(uint32_t site, const uint32_t *comp) {
    LONG i = InterlockedIncrement(&g_rowMissing) - 1;
    if (i >= 8) {
        return;
    }
    g_rowWho[i][0] = site;
    if (site == 1 && comp) {
        g_rowWho[i][1] = comp[6];
        g_rowWho[i][2] = comp[7];
        g_rowWho[i][3] = comp[9];
    }
}
extern void RowStub1(void) __asm__("_RowStub1");
extern void RowStub2(void) __asm__("_RowStub2");
extern void RowStub3(void) __asm__("_RowStub3");
extern void RowStub4(void) __asm__("_RowStub4");
extern uint32_t g_rowBack[4] __asm__("_g_rowBack");
uint32_t g_rowBack[4];
#define ROW_NOTE(site) "pushal\n pushl %edi\n pushl $" site "\n call _RowNote\n addl $8,%esp\n popal\n"
__asm__(".text\n"
    "_RowStub1:\n testl %eax,%eax\n jnz 1f\n" ROW_NOTE("1") " movl $_g_rowNone,%eax\n"
    "1: movl 0x1c(%eax),%ecx\n cmpb $0,(%ecx)\n jmp *_g_rowBack\n"
    "_RowStub2:\n testl %eax,%eax\n jnz 1f\n" ROW_NOTE("2") " movl $_g_rowNone,%eax\n"
    "1: movl 0x18(%eax),%ecx\n cmpb $0,(%ecx)\n jmp *_g_rowBack+4\n"
    "_RowStub3:\n testl %eax,%eax\n jnz 1f\n" ROW_NOTE("3") " movl $_g_rowNone,%eax\n"
    "1: movl 0xc(%ebp),%edi\n movl 0x18(%eax,%edi,4),%ecx\n jmp *_g_rowBack+8\n"
    "_RowStub4:\n testl %edi,%edi\n jnz 1f\n" ROW_NOTE("4") " movl $_g_rowNone,%edi\n"
    "1: movl 0x208(%esi),%ecx\n jmp *_g_rowBack+12\n");
// Returns how many of the four places were guarded (a place another DLL changed is left alone).
static int RowGuardStart(void) {
    static const struct { uintptr_t at; uint8_t len, bytes[7]; } site[4] = {
        { 0x4781B1, 6, { 0x8B, 0x48, 0x1C, 0x80, 0x39, 0x00 } },
        { 0x47827A, 6, { 0x8B, 0x48, 0x18, 0x80, 0x39, 0x00 } },
        { 0x478366, 7, { 0x8B, 0x7D, 0x0C, 0x8B, 0x4C, 0xB8, 0x18 } },
        { 0x4787FD, 6, { 0x8B, 0x8E, 0x08, 0x02, 0x00, 0x00 } },
    };
    void (*const stub[4])(void) = { RowStub1, RowStub2, RowStub3, RowStub4 };
    int done = 0;
    for (int i = 0; i < 4; i++) {
        uint8_t code[7];
        DWORD old;
        if (memcmp((const void *)site[i].at, site[i].bytes, site[i].len) != 0
            || !VirtualProtect((LPVOID)site[i].at, site[i].len, PAGE_EXECUTE_READWRITE, &old)) {
            continue;
        }
        g_rowBack[i] = site[i].at + site[i].len;
        int32_t rel = (int32_t)((uintptr_t)stub[i] - (site[i].at + 5));
        memset(code, 0x90, sizeof code);
        code[0] = 0xE9;
        memcpy(code + 1, &rel, 4);
        memcpy((void *)site[i].at, code, site[i].len);
        VirtualProtect((LPVOID)site[i].at, site[i].len, old, &old);
        FlushInstructionCache(GetCurrentProcess(), (LPCVOID)site[i].at, site[i].len);
        done++;
    }
    return done;
}
#endif
