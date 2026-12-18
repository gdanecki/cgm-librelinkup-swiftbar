#!/bin/bash
# Keeps the English texts embedded in the plugin script in sync with i18n/en.lang.
#
# The plugin must work when its i18n/ folder cannot be found (a copied script, a broken install), so the English
# texts are also built into the script, between the "BEGIN/END EMBEDDED en.lang" markers. i18n/en.lang stays the
# one place to edit; run this script after changing it:
#
#   tools/sync-en-lang.sh           rewrite the embedded block
#   tools/sync-en-lang.sh --check   exit 1 when the embedded block is out of date (for CI / pre-commit)

set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/cgm-librelinkup-swiftbar.1m.sh"
SRC="$ROOT/i18n/en.lang"
DELIM="__EN_LANG__"

[ -f "$SCRIPT" ] && [ -f "$SRC" ] || { echo "error: plugin script or i18n/en.lang not found" >&2; exit 2; }
if ! grep -q "^# BEGIN EMBEDDED en.lang" "$SCRIPT" || ! grep -q "^# END EMBEDDED en.lang" "$SCRIPT"; then
  echo "error: markers not found in the plugin script" >&2; exit 2
fi
grep -q "^$DELIM\$" "$SRC" && { echo "error: en.lang contains the delimiter line $DELIM" >&2; exit 2; }

tmp=$(mktemp) || exit 2
trap 'rm -f "$tmp"' EXIT
awk -v src="$SRC" -v delim="$DELIM" '
  /^# BEGIN EMBEDDED en.lang/ {
    print
    print "read -r -d \x27\x27 EN_LANG <<\x27" delim "\x27"
    while ((getline line < src) > 0) print line
    print delim
    skip = 1; next }
  /^# END EMBEDDED en.lang/ { skip = 0 }
  !skip { print }' "$SCRIPT" > "$tmp" || exit 2

if [ "${1:-}" = --check ]; then
  if cmp -s "$tmp" "$SCRIPT"; then echo "embedded English texts are up to date"; exit 0; fi
  echo "embedded English texts are OUT OF DATE: run tools/sync-en-lang.sh" >&2; exit 1
fi
cat "$tmp" > "$SCRIPT" && echo "embedded $(grep -c '^T_' "$SRC") English texts into the plugin script"
