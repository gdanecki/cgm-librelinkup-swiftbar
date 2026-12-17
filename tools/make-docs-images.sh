#!/bin/bash
# Regenerates docs/images/*.png from SYNTHETIC data (nothing personal): a simulated LibreLinkUp API and generated logs,
# the same sandbox the tests use. Needs Google Chrome (headless screenshots) and python3.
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

# --- the dropdown: two readings a minute apart (for the "Change" line), a sensor on day 11, logging, statistics, GMI
T=$(date +%s)
plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_VAL=108 FK_TREND=4 NOW_FIX=$((T - 60)) FK_SENSOR_AGE_MIN=15660 >/dev/null
# GMI is computed by a background job (the first run shows "calculating..."), so run once, wait for it, and take the real run.
plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 GMI_ENABLED=1 FK_VAL=112 FK_TREND=4 NOW_FIX=$T FK_SENSOR_AGE_MIN=15660 >/dev/null
wait_for "$C/gmi" 30 || echo "warning: GMI was not computed in time" >&2
plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 GMI_ENABLED=1 FK_VAL=112 FK_TREND=4 NOW_FIX=$T FK_SENSOR_AGE_MIN=15660 > "$SB/menu.txt"
python3 "$ROOT/tools/render_menu.py" "$SB/menu.html" "Last 24 h" < "$SB/menu.txt"
shot "$SB/menu.html" "$OUT/menu.png" 900 320

# --- the 14 day report (the top of the page: summary, ranges, comparison, daily profile)
plug LOG_ENABLED=1 -- --report 14 >/dev/null
cp "$BASE/report/report-14d.html" "$SB/report.html"
shot "$SB/report.html" "$OUT/report.png" 900 1100
ls -l "$OUT" | awk 'NR>1{print $5, $NF}'
