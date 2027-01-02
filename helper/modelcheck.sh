#!/bin/sh
# sh helper/modelcheck.sh <WoW.exe> <folder with unpacked .m2 files>   (WoW.exe is only read)
# Runs the game's own model check on every model. A model it refuses never counts as loaded, and a player standing in the
# same part of the map or building can't take a step, for good (2 Jan 2027: a bird in Orgrimmar that asked for 256 bones).
set -e
OUT=$(mktemp -d); find "$2" -iname "*.m2" > "$OUT/list"; cd "$(dirname "$0")"
i686-w64-mingw32-gcc -O1 -w -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section \
  -Wl,-T,hdswitch/harness_windows.ld -o "$OUT/check.exe" modelcheck.c
cd "$OLDPWD"; "$OUT/check.exe" "$1" "$(cygpath -m "$OUT/list")" 75
