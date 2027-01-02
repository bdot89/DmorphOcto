#!/bin/sh
# sh helper/test_mips.sh <WoW.exe> <folder with faulty .blp files> [<folder with good ones>]   (WoW.exe is only read)
set -e
OUT=$(mktemp -d); HERE=$(cd "$(dirname "$0")" && pwd)
i686-w64-mingw32-gcc -std=gnu11 -O1 -w -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section \
  -Wl,-T,"$HERE/hdswitch/harness_windows.ld" -o "$OUT/t.exe" "$HERE/test_mips.c"
find "$2" -iname "*.blp" | sort > "$OUT/bad"; "$OUT/t.exe" "$1" "$(cygpath -m "$OUT/bad")" bad > "$OUT/r1" & P1=$!
"$OUT/t.exe" "$1" "$(cygpath -m "$OUT/bad")" bad 16 > "$OUT/r2" & P2=$!; P3=
if [ -n "$3" ]; then find "$3" -iname "*.blp" | sort > "$OUT/good"; "$OUT/t.exe" "$1" "$(cygpath -m "$OUT/good")" good > "$OUT/r3" & P3=$!; fi
R=0; for p in $P1 $P2 $P3; do wait $p || R=1; done; cat "$OUT"/r*; exit $R
