#!/bin/bash
# Builds the plugin, cgm-librelinkup-swiftbar.1m.sh, from the pieces in src/ and the English texts in i18n/en.lang.
#
# SwiftBar and xbar want ONE script file, so that is what users get; the source is cut into src/NNN-name.sh pieces (joined in the order of
# their names, nothing is added or changed) to keep every file a size that can be read. The English texts are also built into the script
# (the plugin must work when its i18n/ folder cannot be found), between the "BEGIN/END EMBEDDED en.lang" markers of
# src/025-texts-english.sh: i18n/en.lang stays the one place to edit them.
#
#   tools/build.sh           rewrite cgm-librelinkup-swiftbar.1m.sh
#   tools/build.sh --check   exit 1 when it is not what the sources give (for CI / pre-commit)
#
# Edit src/ and i18n/en.lang, never the built script, and commit the built script together with them.

set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/cgm-librelinkup-swiftbar.1m.sh"
SRC="$ROOT/i18n/en.lang"
DELIM="__EN_LANG__"

[ -f "$SRC" ] || { echo "error: i18n/en.lang not found" >&2; exit 2; }
parts=("$ROOT"/src/[0-9][0-9][0-9]-*.sh)
[ -f "${parts[0]}" ] || { echo "error: no pieces in src/" >&2; exit 2; }
grep -q "^$DELIM\$" "$SRC" && { echo "error: en.lang contains the delimiter line $DELIM" >&2; exit 2; }
[ "$(cat "${parts[@]}" | grep -c '^# BEGIN EMBEDDED en.lang')" = 1 ] && [ "$(cat "${parts[@]}" | grep -c '^# END EMBEDDED en.lang')" = 1 ] ||
  { echo "error: the BEGIN/END EMBEDDED en.lang markers must appear exactly once in src/" >&2; exit 2; }

tmp=$(mktemp) || exit 2
trap 'rm -f "$tmp"' EXIT
LC_ALL=C cat "${parts[@]}" | awk -v src="$SRC" -v delim="$DELIM" '
  /^# BEGIN EMBEDDED en.lang/ {
    print
    print "read -r -d \x27\x27 EN_LANG <<\x27" delim "\x27"
    while ((getline line < src) > 0) print line
    print delim
    skip = 1; next }
  /^# END EMBEDDED en.lang/ { skip = 0 }
  !skip { print }' > "$tmp" || exit 2
bash -n "$tmp" || { echo "error: the built script has a syntax error" >&2; exit 2; }

if [ "${1:-}" = --check ]; then
  if cmp -s "$tmp" "$OUT"; then echo "the plugin script is up to date with src/ and i18n/en.lang"; exit 0; fi
  echo "the plugin script is OUT OF DATE: run tools/build.sh" >&2; exit 1
fi
if cmp -s "$tmp" "$OUT"; then echo "the plugin script is already up to date"; exit 0; fi
cat "$tmp" > "$OUT" && chmod +x "$OUT" && echo "built $(basename "$OUT") from ${#parts[@]} pieces ($(grep -c '^T_' "$SRC") English texts)"
