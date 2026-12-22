// v48 (22 Dec 2026): whether VanillaHelpers is loaded, or will be. The HD skin needs its paint check (a clothing
// picture smaller than the doubled skin crashed the game at 0x00477FE8 without it), and the skin size must be chosen
// before the game starts, when VanillaHelpers may still be further down the list. OctoLauncher takes VanillaHelpers
// out of dlls.txt whenever its own vanillaHelpers mod is off, so a missing line is common.
#ifndef VHCOMING_H
#define VHCOMING_H
#include <windows.h>
#include <stdio.h>
#include <string.h>
// dir: the game folder with its closing backslash. TRUE: dlls.txt there names VanillaHelpers.dll and that file exists.
static BOOL VanillaHelpersListed(const char *dir) {
    char path[MAX_PATH * 2], line[MAX_PATH];
    if (strlen(dir) + 9 > sizeof path) {
        return FALSE;
    }
    strcpy(path, dir);
    strcat(path, "dlls.txt");
    FILE *f = fopen(path, "rb");
    if (!f) {
        return FALSE;
    }
    BOOL found = FALSE;
    while (!found && fgets(line, sizeof line, f)) {
        char *s = line;
        if (memcmp(s, "\xEF\xBB\xBF", 3) == 0) {
            s += 3;
        }
        s += strspn(s, " \t");
        size_t n = strlen(s);
        while (n && strchr(" \t\r\n", s[n - 1])) {
            s[--n] = 0;
        }
        if (!n || *s == '#') {
            continue;
        }
        const char *a = strrchr(s, '\\'), *b = strrchr(s, '/');
        const char *leaf = a > b ? a + 1 : b ? b + 1 : s;
        if (lstrcmpiA(leaf, "VanillaHelpers.dll") != 0) {
            continue;
        }
        BOOL full = s[0] == '\\' || s[0] == '/' || s[1] == ':';
        if ((full ? 0 : strlen(dir)) + n >= sizeof path) {
            continue;
        }
        strcpy(path, full ? "" : dir);
        strcat(path, s);
        found = GetFileAttributesA(path) != INVALID_FILE_ATTRIBUTES;
    }
    fclose(f);
    return found;
}
static BOOL VanillaHelpersComing(void) {
    if (GetModuleHandleA("VanillaHelpers.dll")) {
        return TRUE;
    }
    char dir[MAX_PATH];
    DWORD n = GetModuleFileNameA(NULL, dir, MAX_PATH);
    char *slash = n && n < MAX_PATH ? strrchr(dir, '\\') : NULL;
    if (!slash) {
        return FALSE;
    }
    slash[1] = 0;
    return VanillaHelpersListed(dir);
}
#endif
