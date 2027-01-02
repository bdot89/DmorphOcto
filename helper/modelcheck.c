// runs WoW.exe's own model check (0x71CDF0, and the view choice of 0x71D6C0) on model files. WoW.exe is only read.
#include <windows.h>
#include <stdio.h>
#include <stdint.h>
__attribute__((section(".wow"))) char wow[0x8c0000];
static LONG CALLBACK veh(EXCEPTION_POINTERS *e) { printf("FAULT at %p\n", e->ExceptionRecord->ExceptionAddress); fflush(stdout); ExitProcess(3); }
int main(int c, char **v) {
    AddVectoredExceptionHandler(1, veh); FILE *f = fopen(v[1], "rb"); DWORD old; VirtualProtect((void *)0x401000, 0x3ff000, PAGE_EXECUTE_READWRITE, &old);
    fseek(f, 0x1000, SEEK_SET); if (fread((void *)0x401000, 1, 0x3fe000, f) < 0x3f0000) { puts("no game code"); return 2; } fclose(f);
    if (*(uint32_t *)0x71CE29 != 0x3032444D) { puts("wrong place"); return 2; }
    char line[1024]; int n = 0, bad = 0; FILE *l = fopen(v[2], "r"); int limit = atoi(v[3]);
    while (fgets(line, sizeof line, l)) { line[strcspn(line, "\r\n")] = 0; if (!*line) continue; FILE *m = fopen(line, "rb"); if (!m) { printf("cannot open %s\n", line); continue; }
        fseek(m, 0, SEEK_END); uint32_t z = ftell(m); fseek(m, 0, SEEK_SET); uint8_t *b = VirtualAlloc(0, z + 0x1000, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE); fread(b, 1, z, m); fclose(m); n++;
        int ok = ((int (__fastcall *)(void *, uint32_t, void *))0x71CDF0)(b, z, b);
        if (!ok) { bad++; printf("REFUSED     %s\n", line); }
        else { uint32_t nv = *(uint32_t *)(b + 0x4c), *w = *(uint32_t **)(b + 0x50), best = 0; int found = 0; uint32_t least = ~0u; for (uint32_t i = 0; i < nv; i++) { uint32_t k = w[i * 11 + 10]; if (k < least) least = k; if (k <= (uint32_t)limit && k >= best) { found = 1; best = k; } } if (!found) { bad++; printf("NO USABLE VIEW (needs %u bones, limit %d)  %s\n", least, limit, line); } }
        VirtualFree(b, 0, MEM_RELEASE); }
    printf("%d models, %d the game would never load\n", n, bad); return bad != 0; }
