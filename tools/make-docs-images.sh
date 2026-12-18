#!/bin/bash
# Regenerates docs/images/*.png from SYNTHETIC data (nothing personal): a simulated LibreLinkUp API and generated logs,
# the same sandbox the tests use. Also writes the sample report to docs/examples. Needs Google Chrome (headless screenshots) and python3.
#   tools/make-docs-images.sh
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
[ -x "$CHROME" ] || { echo "Google Chrome not found (set CHROME=/path/to/chrome)" >&2; exit 2; }
command -v python3 >/dev/null || { echo "python3 not found" >&2; exit 2; }
. "$ROOT/tests/lib.sh"
OUT="$ROOT/docs/images"; mkdir -p "$OUT"
sb_new
trap 'sb_end' EXIT

python3 "$ROOT/tools/demo_logs.py" "$BASE/log"

shot() {   # shot HTML PNG WIDTH HEIGHT
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --window-size="$3,$4" --screenshot="$2" "file://$1" >/dev/null 2>&1
}

# shot_full HTML PNG WIDTH SCALE: a picture of the whole page. The height is read from the page itself (a copy with a small script that writes its
# scrollHeight into the document, dumped by Chrome), because a screenshot needs a window as tall as the page.
shot_full() {
  local h
  sed 's#</body>#<script>document.body.setAttribute("data-h", document.documentElement.scrollHeight)</script></body>#' "$1" > "$SB/measure.html"
  h=$("$CHROME" --headless=new --disable-gpu --window-size="$3,800" --dump-dom "file://$SB/measure.html" 2>/dev/null | grep -o 'data-h="[0-9]*"' | head -1 | tr -dc '0-9')
  [ -n "$h" ] || { echo "could not measure the page height" >&2; return 1; }
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor="$4" --window-size="$3,$(( h + 24 ))" --screenshot="$2" "file://$1" >/dev/null 2>&1
}

# --- the dropdown: two readings a minute apart (for the "Change" line), a sensor on day 11, logging, statistics, GMI
T=$(date +%s)
# the sensor that is on now started 15660 minutes ago; the one before it two weeks earlier (the report compares them)
mkdir -p "$BASE/log"; printf 'epoch,date,time,event\n%s,%s,sensor_start\n' "$(( T - 15660 * 60 - 14 * 86400 ))" "$(date -r $(( T - 15660 * 60 - 14 * 86400 )) '+%Y-%m-%d,%H:%M')" > "$BASE/log/events.csv"
plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_VAL=108 FK_TREND=4 NOW_FIX=$((T - 60)) FK_SENSOR_AGE_MIN=15659 >/dev/null
# GMI is computed by a background job (the first run shows "calculating..."), so run once, wait for it, and take the real run.
plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 GMI_ENABLED=1 FK_VAL=112 FK_TREND=4 NOW_FIX="$T" FK_SENSOR_AGE_MIN=15660 >/dev/null
wait_for "$C/gmi" 30 || echo "warning: GMI was not computed in time" >&2
plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 GMI_ENABLED=1 FK_VAL=112 FK_TREND=4 NOW_FIX="$T" FK_SENSOR_AGE_MIN=15660 > "$SB/menu.txt"
python3 "$ROOT/tools/render_menu.py" "$SB/menu.html" "Last 24 h" < "$SB/menu.txt"
shot "$SB/menu.html" "$OUT/menu.png" 900 320

# --- the 7 day report, the WHOLE page as one picture. The pictures are made with the light theme on purpose: the default theme follows the
# system, and a headless Chrome on a Mac in Dark Mode would draw the dark page.
plug LOG_ENABLED=1 REPORT_THEME=light -- --report 7 >/dev/null
cp "$BASE/report/report-7d.html" "$SB/report.html"
shot_full "$SB/report.html" "$OUT/report.png" 900 1.25
# --- the sample report itself (docs/examples): the page as the plugin wrote it, and a PDF of it that GitHub can show
EX="$ROOT/docs/examples"; mkdir -p "$EX"; rm -f "$EX"/report-14d*
plug LOG_ENABLED=1 -- --report 7 >/dev/null                       # the default theme (auto): follows the reader's system
cp "$BASE/report/report-7d.html" "$EX/report-7d.html"
"$CHROME" --headless=new --disable-gpu --no-pdf-header-footer --print-to-pdf="$EX/report-7d.pdf" "file://$EX/report-7d.html" >/dev/null 2>&1
# the same report in dark mode: a sample page and a picture of its top
plug LOG_ENABLED=1 REPORT_THEME=dark -- --report 7 >/dev/null
cp "$BASE/report/report-7d.html" "$EX/report-7d-dark.html"; chmod 644 "$EX/report-7d-dark.html" "$EX/report-7d.html"
shot "$EX/report-7d-dark.html" "$OUT/report-dark.png" 900 1100
wc -c "$EX"/* "$OUT"/*.png | sed '$d' | awk '{ n = split($2, p, "/"); print $1, p[n] }'
