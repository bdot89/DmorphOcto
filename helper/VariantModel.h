// One model file, several glow colours (24 Dec 2026, user: "fix the glow on all the other helmets and shoulders too").
// Retail gives each colour version of an item its own glow picture; 1.12 has room for one picture per item (the armour
// paint), so a glow was fixed in the model and every version glowed like the first. Copies of the models would be ~10 GB.
// Now ItemDisplayInfo may name a model "<file>~xy.mdx": there is no such file. "<file>" is read, under its own name in
// the game's model cache, and each picture whose name with "~xy" for its last three letters exists is taken instead.
// Pure C (checked by test_variant.c).
#pragma once
#include <string.h>
static int VariantLetter(char c) {
    return (c >= '0' && c <= '9') || ((c | 32) >= 'a' && (c | 32) <= 'z');
}
// "...\helm_a~bc_DrM.m2" -> plain = "...\helm_a_DrM.m2", mark = "bc"; 0 when the name has no mark.
static int VariantStrip(const char *name, char *plain, size_t size, char mark[2]) {
    size_t n = strlen(name), at = 0;
    if (n >= size) {
        return 0;
    }
    for (size_t i = 0; i + 2 < n; i++) {
        if (name[i] == '\\' || name[i] == '/') {
            at = 0;
        } else if (name[i] == '~' && VariantLetter(name[i + 1]) && VariantLetter(name[i + 2]) &&
                   (name[i + 3] == 0 || name[i + 3] == '.' || name[i + 3] == '_')) {
            at = i;
        }
    }
    if (at == 0) {
        return 0;
    }
    if (plain) {
        memcpy(plain, name, at);
        memcpy(plain + at, name + at + 3, n - at - 2);
    }
    mark[0] = name[at + 1];
    mark[1] = name[at + 2];
    return 1;
}
// v50 (25 Dec 2026, light rays on every version): Retail draws a model's part xx02 (group 26 shoulders, 27 helmets, 52 weapons) only on the Mythic
// and Elite versions, and part xx01 only on the others; 1.12 drew both on all. The mark says which version it is: its first character a digit =
// the plain one, a letter = the one with the effects. Without a mark every part shows, as before.
static int VariantHides(const char mark[2], unsigned part) {
    unsigned group = part / 100, n = part % 100;
    if (group != 26 && group != 27 && group != 52) {
        return 0;
    }
    return n == ((mark[0] >= '0' && mark[0] <= '9') ? 2u : 1u);
}
// Takes the hidden parts' batches (24 bytes, part index at +4) out of a view's list; subs = the view's parts (32 bytes, number at +0).
// Returns the new count. A model that would be left with nothing keeps everything.
static unsigned VariantBatches(const char mark[2], unsigned char *batches, unsigned count, const unsigned char *subs, unsigned nsubs) {
    unsigned keep = 0;
    for (int pass = 0; pass < 2; pass++) {
        unsigned to = 0;
        for (unsigned i = 0; i < count; i++) {
            unsigned short s, part = 0;
            memcpy(&s, batches + i * 24 + 4, 2);
            if (s < nsubs) {
                memcpy(&part, subs + s * 32, 2);
            }
            if (VariantHides(mark, part)) {
                continue;
            }
            if (pass == 1 && to != i) {
                memcpy(batches + to * 24, batches + i * 24, 24);
            }
            to++;
        }
        keep = to;
        if (keep == 0 || keep == count) {
            return count;
        }
    }
    return keep;
}
// "...\glow_T6888327.blp" + "bc" -> "...\glow_T6888~bc.blp"; 0 when the name has no room for it.
static int VariantPicture(const char *name, const char mark[2], char *out, size_t size) {
    size_t n = strlen(name), dot = n;
    if (n + 1 > size) {
        return 0;
    }
    while (dot > 0 && name[dot - 1] != '.' && name[dot - 1] != '\\') {
        dot--;
    }
    if (dot < 5 || name[dot - 1] != '.') {
        return 0;
    }
    for (size_t i = 2; i <= 4; i++) {
        if (name[dot - i] == '\\') {
            return 0;
        }
    }
    memcpy(out, name, n + 1);
    out[dot - 4] = '~';
    out[dot - 3] = mark[0];
    out[dot - 2] = mark[1];
    return 1;
}
