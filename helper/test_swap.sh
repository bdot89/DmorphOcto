#!/bin/sh
# sh helper/test_swap.sh <WoW.exe> <folder with .blp files> [<another one>]   (all only read)
set -e
OUT=$(mktemp -d); HERE=$(cd "$(dirname "$0")" && pwd); find "$@" -iname "*.blp" | sort > "$OUT/list"; cd "$HERE"
i686-w64-mingw32-gcc -std=gnu11 -O2 -w -DHDS_IN_HELPER -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section \
  -Wl,-T,hdswitch/harness_windows.ld -o "$OUT/t.exe" test_swap.c
"$OUT/t.exe" "$1" "$(cygpath -m "$OUT/list")"
