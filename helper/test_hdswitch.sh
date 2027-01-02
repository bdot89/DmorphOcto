#!/bin/sh
# sh helper/test_hdswitch.sh <WoW.exe> [folder with HD Switch 1.2.7's own HDToggle.dll]   (WoW.exe is only read)
set -e
cd "$(dirname "$0")"
OUT=$(mktemp -d); EXE=$1; CC=i686-w64-mingw32-gcc
$CC -std=c11 -O1 -w -s -static-libgcc -Wl,--image-base,0x400000 -Wl,--disable-dynamicbase -Wl,--disable-reloc-section \
  -Wl,-T,hdswitch/harness_windows.ld -o "$OUT/test.exe" test_hdswitch.c &
mkdir -p "$OUT/a" "$OUT/b" "$OUT/1" "$OUT/0" "$OUT/1o" "$OUT/0o"
$CC -std=c11 -O2 -s -shared -DHDS_IN_HELPER -Wl,--export-all-symbols -o "$OUT/a/hds.dll" hdswitch/HdSwitch.c -static-libgcc &
wait
"$OUT/test.exe" names > "$OUT/r1" 2>&1 & "$OUT/test.exe" switch "$OUT/a/hds.dll" > "$OUT/r2" 2>&1 & "$OUT/test.exe" guard "$EXE" > "$OUT/r3" 2>&1 &
# a file-lookup cache like ducielperf's: loaded after (1) or before (0) the helper, game started with a pack off (o)
for o in 1 0 1o 0o; do cp "$OUT/a/hds.dll" "$OUT/$o/"; "$OUT/test.exe" cache "$OUT/$o/hds.dll" $o > "$OUT/r4$o" 2>&1 & done
wait
cat "$OUT"/r*
set +e; "$OUT/test.exe" noguard "$EXE"; echo "without the guard it ended with code $? (not 0 or 1 = crashed, as expected)"
if [ -n "$2" ]; then cp "$2/HDToggle.dll" "$OUT/b/"; "$OUT/test.exe" original "$OUT/b/HDToggle.dll"; fi
