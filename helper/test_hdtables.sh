#!/bin/sh
# sh helper/test_hdtables.sh <WoW.exe> <folder>   folder: <pack>/DBFilesClient_X.dbc, as OctoBG/tools/MpqRead.ps1 writes them
set -e
OUT=$(mktemp -d); cd "$(dirname "$0")"
i686-w64-mingw32-gcc -std=gnu11 -O2 -w -DHDS_IN_HELPER -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section \
  -Wl,-T,hdswitch/harness_windows.ld -o "$OUT/t.exe" test_hdtables.c
"$OUT/t.exe" "$1" "$2"
