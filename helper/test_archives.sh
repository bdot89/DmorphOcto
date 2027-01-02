#!/bin/sh
# sh helper/test_archives.sh <WoW.exe>   (only read)
set -e
OUT=$(mktemp -d); HERE=$(cd "$(dirname "$0")" && pwd); ! command -v cygpath >/dev/null || HERE=$(cygpath -m "$HERE")
i686-w64-mingw32-gcc -std=gnu11 -O2 -w -static-libgcc -I"$HERE/minhook/include" -I"$HERE" -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section -Wl,--large-address-aware \
  -Wl,-T,"$HERE/hdswitch/harness_windows.ld" -o "$OUT/t.exe" "$HERE/test_archives.c" "$HERE"/minhook/src/*.c "$HERE/minhook/src/hde/hde32.c"
bad=0; for m in 0 1 2 3 4; do "$OUT/t.exe" "$1" $m || bad=1; done; for m in 0 1 2; do "$OUT/t.exe" "$1" $m 80 || bad=1; done; rm -rf "$OUT"; exit $bad
