#!/bin/sh
# sh helper/test_hdharness.sh : HD Switch's own test program (hdswitch/harness.c, 285 checks) against our HdSwitch.c.
# The program is theirs and stays as it is; our refresh works in another order, so a copy is changed here first:
# a creature pack rebuilds the characters but no longer reloads a world in which nothing of it stands; when the world is
# reloaded (here: a changed building) it is emptied BEFORE the characters are rebuilt; two more game functions are called.
# Game tables: a kept version gives its number list back, and the table the game started with is no longer read a second
# time; the checks that start with another table than the packs say are left out here (test_hdtables.c does it with real ones).
set -e
cd "$(dirname "$0")"
OUT=$(cygpath -m "$(mktemp -d)"); CC=i686-w64-mingw32-gcc # a name gcc understands inside the file too
cat > "$OUT/more.h" <<'X'
static int g_poolEmptied, g_moFreed;
static void texpool_empty(void) { g_poolEmptied++; }
static void __fastcall mapobj_destroy(void *o) { (void)o; g_moFreed++; }
X
sed -e "s|^static int g_unloadAll, g_unloadStep;|#include \"$OUT/more.h\"\n&|" \
  -e 's|^.put_jmp(0x006A6710, (void .)map_unload_all);|&\n\tcommit_at(0x00449010, 0x10); put_jmp(0x00449010, (void *)texpool_empty);\n\tcommit_at(0x006A0330, 0x10); put_jmp(0x006A0330, (void *)mapobj_destroy);|' \
  -e 's|g_unloadAll == 1 && g_lastRebuildStep < g_unloadStep|g_unloadAll == 0|' \
  -e 's|^.g_unloadAll = 0; g_doodadCreated = 0;|\tbuild_objects(); *(uint8_t **)0x00C7B298 = g_scene; g_step = g_unloadStep = g_lastRebuildStep = 0;\n&|' \
  -e 's|^.CHECK(g_doodadCreated == 0, |\tCHECK(g_moFreed == 1 \&\& g_poolEmptied > 0, "the unused changed building and the waiting textures went at once");\n\tCHECK(g_unloadStep > 0 \&\& g_lastRebuildStep > g_unloadStep, "the world was emptied first, then the characters were rebuilt");\n\t*(uint8_t **)0x00B41414 = NULL; *(uint8_t **)0x00C7B298 = NULL;\n&|' \
  -e 's|g_nreg == 14|g_nreg == 20|' -e 's|CHECK(g_dbFreed == 0, |CHECK(g_dbFreed == 3, |' -e '/g_cdiRecs = 7; g_dbAllocs = 0;/,/g_dbAllocs == 0, "art arda/d' \
  hdswitch/harness.c > "$OUT/harness.c"
$CC -std=c11 -O1 -w -s -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section \
  -Wl,-T,hdswitch/harness_windows.ld -o "$OUT/harness.exe" "$OUT/harness.c" &
$CC -std=c11 -O2 -s -w -shared -o "$OUT/HDToggle.dll" hdswitch/HdSwitch.c -lwininet -static-libgcc &
wait
cd "$OUT"; ./harness.exe HDToggle.dll
