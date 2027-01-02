// Which HD pack an archive is (HD switch, 1 Jan 2027). HD Switch itself only knew patch-<letter>.mpq; those letters are
// also used by others (Patch-c and patch-l = login screens, patch-W = lava), so next to DMorph an HD pack has its own name:
//   patch-hd-<X>.mpq     loads before the DMorph packs: world, creatures, sounds, maps
//   patch-Z-zhd-<X>.mpq  loads after them: HD characters and gear win over ours
//   patch-hd-<X>2.mpq, patch-Z-zhd-<X>2.mpq   our repairs and the merged game tables of pack X: switched on and off with it
//   patch-hd-zz.mpq, patch-Z-zzhd.mpq         the merged tables of the first test builds (count as Z: never switched by hand,
//                        skipped when a pack they merge is off)
// A plain patch-<letter>.mpq only counts when plainOk says so. Returns 0..25 or -1.
#ifndef PACKNAMES_H
#define PACKNAMES_H
#include <string.h>
static int PackLetter(char c) {
    if (c >= 'a' && c <= 'z') {
        c -= 32;
    }
    return c >= 'A' && c <= 'Z' ? c - 'A' : -1;
}
static int PackBit(const char *path, int (*plainOk)(const char *path, int bit)) {
    const char *base = path;
    for (const char *p = path; *p; p++) {
        if (*p == '\\' || *p == '/') {
            base = p + 1;
        }
    }
    size_t n = strlen(base);
    if (n < 11 || _strnicmp(base, "patch-", 6) != 0 || _stricmp(base + n - 4, ".mpq") != 0) {
        return -1;
    }
    if (n == 14 && _strnicmp(base, "patch-hd-", 9) == 0) {
        return PackLetter(base[9]);
    }
    if (n == 15 && _strnicmp(base, "patch-hd-zz", 11) == 0) {
        return 'Z' - 'A';
    }
    if (n == 15 && _strnicmp(base, "patch-hd-", 9) == 0 && base[10] == '2') {
        return PackLetter(base[9]);
    }
    if ((n == 17 || (n == 18 && base[13] == '2')) && _strnicmp(base, "patch-Z-zhd-", 12) == 0) {
        return PackLetter(base[12]);
    }
    if (n == 16 && _strnicmp(base, "patch-Z-zzhd", 12) == 0) {
        return 'Z' - 'A';
    }
    if (n == 11) {
        int bit = PackLetter(base[6]);
        return bit >= 0 && (!plainOk || plainOk(path, bit)) ? bit : -1;
    }
    return -1;
}
#endif
