// For tests: WoW.exe's own code and data at its own addresses inside the test program (linked with
// hdswitch/harness_windows.ld at 0x400000), with its imports filled in. The file is only read, nothing of it is started.
#ifndef TEST_WOWEXE_H
#define TEST_WOWEXE_H
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
__attribute__((section(".wow"), aligned(4096))) uint8_t g_wowArea[0x00900000] = { 1 };
static int g_checks, g_bad;
#define OK(c, ...) do { g_checks++; if (!(c)) { if (g_bad++ < 30) { printf("FAIL  " __VA_ARGS__); puts(""); } } } while (0)
#define SAY(c, name) do { g_checks++; if (c) printf("ok    %s\n", name); else { g_bad++; printf("FAIL  %s\n", name); } } while (0)
static LONG CALLBACK WowFault(EXCEPTION_POINTERS *e) {
    if (e->ExceptionRecord->ExceptionCode != EXCEPTION_ACCESS_VIOLATION && e->ExceptionRecord->ExceptionCode != EXCEPTION_ILLEGAL_INSTRUCTION) return EXCEPTION_CONTINUE_SEARCH;
    printf("FAULT at %p touching %p (ecx %08lx esp[0] %08lx)\n", e->ExceptionRecord->ExceptionAddress, (void *)e->ExceptionRecord->ExceptionInformation[1], e->ContextRecord->Ecx, *(DWORD *)(uintptr_t)e->ContextRecord->Esp);
    fflush(stdout); ExitProcess(3);
}
static int WowMap(const char *exe) { // 1: mapped
    DWORD old; FILE *f = fopen(exe, "rb"); static uint8_t head[0x1000];
    if (!f || fread(head, 1, sizeof head, f) != sizeof head) { printf("FAIL  no %s\n", exe); return 0; }
    AddVectoredExceptionHandler(1, WowFault);
    VirtualProtect(g_wowArea, sizeof g_wowArea, PAGE_EXECUTE_READWRITE, &old); memset(g_wowArea, 0, sizeof g_wowArea);
    IMAGE_NT_HEADERS32 *nt = (void *)(head + *(uint32_t *)(head + 0x3C)); IMAGE_SECTION_HEADER *s = IMAGE_FIRST_SECTION(nt);
    for (int i = 0; i < nt->FileHeader.NumberOfSections; i++) {
        uint32_t va = 0x400000 + s[i].VirtualAddress, n = s[i].SizeOfRawData;
        if (va + n > (uint32_t)(uintptr_t)g_wowArea + sizeof g_wowArea) continue;
        fseek(f, s[i].PointerToRawData, SEEK_SET); if (fread((void *)(uintptr_t)va, 1, n, f) < n - 0xFFF) return 0;
    }
    fclose(f);
    const IMAGE_IMPORT_DESCRIPTOR *d = (void *)(uintptr_t)(0x400000 + nt->OptionalHeader.DataDirectory[1].VirtualAddress);
    for (; d->Name; d++) {
        HMODULE h = LoadLibraryA((const char *)(uintptr_t)(0x400000 + d->Name));
        uint32_t *t = (void *)(uintptr_t)(0x400000 + d->FirstThunk), *o = d->OriginalFirstThunk ? (void *)(uintptr_t)(0x400000 + d->OriginalFirstThunk) : t;
        for (; *o; o++, t++) *t = h ? (uint32_t)(uintptr_t)GetProcAddress(h, *o & 0x80000000u ? (char *)(uintptr_t)(*o & 0xFFFF) : (char *)(uintptr_t)(0x400002 + *o)) : 0;
    }
    return 1;
}
static void WowHook(uint32_t at, void *to) { *(uint8_t *)(uintptr_t)at = 0xE9; *(int32_t *)(uintptr_t)(at + 1) = (int32_t)((uintptr_t)to - (at + 5)); }
static double WowNow(void) { LARGE_INTEGER f, n; QueryPerformanceFrequency(&f); QueryPerformanceCounter(&n); return (double)n.QuadPart * 1e6 / f.QuadPart; } // microseconds
#endif
