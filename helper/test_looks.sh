#!/bin/sh
# sh helper/test_looks.sh <WoW.exe> <folder with the four full tables in DBFilesClient> <folder from tools/looks/slimlooks.js>   (WoW.exe is only read)
set -e
OUT=$(mktemp -d); HERE=$(cd "$(dirname "$0")" && pwd)
i686-w64-mingw32-gcc -std=gnu11 -O2 -w -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section -Wl,--large-address-aware \
  -Wl,-T,"$HERE/hdswitch/harness_windows.ld" -o "$OUT/t.exe" "$HERE/test_looks.c"
"$OUT/t.exe" "$1" "$2" "$3"
