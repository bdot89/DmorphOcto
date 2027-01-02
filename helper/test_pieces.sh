#!/bin/sh
# sh helper/test_pieces.sh <WoW.exe> <body.m2> <piece.m2> ...   (WoW.exe is only read)
set -e
OUT=$(mktemp -d); HERE=$(cd "$(dirname "$0")" && pwd)
i686-w64-mingw32-gcc -std=gnu11 -O2 -w -static-libgcc -I"$HERE/minhook/include" -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section -Wl,--large-address-aware \
  -Wl,-T,"$HERE/hdswitch/harness_windows.ld" -o "$OUT/t.exe" "$HERE/test_pieces.c" "$HERE"/minhook/src/*.c "$HERE/minhook/src/hde/hde32.c"
if [ -n "$BUILD_ONLY" ]; then cp "$OUT/t.exe" "$BUILD_ONLY"; else "$OUT/t.exe" "$@"; fi
