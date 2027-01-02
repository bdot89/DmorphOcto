#!/bin/bash
# bash tools/hdstage.sh [<game's DmorphOcto folder> [<staging folder>]]
# Puts the addon files this branch changed next to Install-HdTest.ps1 (folder "addon" + files.txt), merged with whatever
# has changed in the game's copy since the common commit, so nobody's work there is lost. Nothing in the game is changed.
set -e
cd "$(dirname "$0")/.."
GAME=${1:-C:/Games/OctoWoW/Interface/AddOns/DmorphOcto}; OUT=${2:-C:/Games/OctoWoW/_Packs/hdswitch/addon}; T=$(mktemp -d)
BASE=$(git merge-base HEAD "$(git -C "$GAME" rev-parse HEAD)")
mkdir -p "$T/new"; : > "$T/files.txt"
{ git diff --name-only "$BASE"; git ls-files --others --exclude-standard; } 2>/dev/null | sort -u |
  grep -Ev '^(helper|tests|tools|docs|hdswitch-addon|dist|\.)|^(CLAUDE|README|CHANGELOG)' > "$T/list"
while read -r f; do
  [ -f "$f" ] || { echo "deleted here, left alone: $f"; continue; }
  mkdir -p "$T/new/$(dirname "$f")"; n="$T/new/$f"; crlf=
  if [ -f "$GAME/$f" ] && git cat-file -e "$BASE:$f" 2>/dev/null && file "$f" | grep -q text; then
    grep -q $'\r' "$GAME/$f" && crlf=1
    tr -d '\r' < "$f" > "$T/w"; tr -d '\r' < "$GAME/$f" > "$T/g"; git show "$BASE:$f" | tr -d '\r' > "$T/b"
    if cmp -s "$T/g" "$T/b"; then cp "$T/w" "$n"; else
      git merge-file -p "$T/w" "$T/b" "$T/g" > "$n" || { echo "CONFLICT in $f"; exit 1; }
      echo "merged with the game's own changes: $f"
    fi
    [ -n "$crlf" ] && sed -i 's/$/\r/' "$n"
  else cp "$f" "$n"; fi
  after=$(sha256sum "$n" | cut -c1-64 | tr a-f A-F); before=new
  [ -f "$GAME/$f" ] && before=$(sha256sum "$GAME/$f" | cut -c1-64 | tr a-f A-F)
  [ "$before" = "$after" ] || echo "$before $after ${f//\//\\}" >> "$T/files.txt"
done < "$T/list"
rm -rf "${OUT:?}.old"; [ -d "$OUT" ] && mv "$OUT" "$OUT.old"
mkdir -p "$OUT"; cp -r "$T/new/." "$OUT/"; sed 's/$/\r/' "$T/files.txt" > "$OUT/files.txt"; rm -rf "$T" "${OUT:?}.old"
cut -d' ' -f3 "$OUT/files.txt"
