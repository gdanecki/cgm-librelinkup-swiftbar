#!/bin/bash
# "Last 24 h" statistics and the GMI submenu, checked against numbers computed independently from the same data.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

NOW0=$(date +%s)
# put_row EPOCH VALUE: appends a log row to the daily file of that epoch's local date
put_row() {
  local f; f="$BASE/log/$(date -r "$1" +%d-%m-%Y).log"
  mkdir -p "$BASE/log"
  [ -s "$f" ] || echo "date,time,value_mg_dl,trend" > "$f"
  echo "$(date -r "$1" '+%Y-%m-%d,%H:%M'),$2,3" >> "$f"
}

test_last_24h_numbers() {
  # 17 readings, 10 minutes apart, ending 10 minutes ago; three of them (a 21 minute run) are lows; the plugin adds
  # the 18th (the current reading, value 140).
  local i v vals=()
  for (( i = 0; i < 17; i++ )); do
    v=$(( 100 + (i * 13) % 90 )); (( i >= 5 && i <= 7 )) && v=60
    vals+=("$v"); put_row $(( NOW0 - (17 - i) * 600 )) "$v"
  done
  vals+=(140)
  local exp; exp=$(printf '%s\n' "${vals[@]}" | awk '{ n++; s += $1; q += $1 * $1; if (min == "" || $1 < min) min = $1; if ($1 > max) max = $1
      if ($1 < 70) b++; else if ($1 > 180) a++ }
    END { m = s / n; sd = sqrt(q / n - m * m)
      printf "%d|%d|%d|%d|%d|%d|%d|%d", n, min, max, m + 0.5, int(b * 100 / n + 0.5), int(a * 100 / n + 0.5), sd + 0.5, 100 * sd / m + 0.5 }')
  local n min max mean pb pa sd cv; IFS='|' read -r n min max mean pb pa sd cv <<<"$exp"
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=140 NOW_FIX=$NOW0)
  assert_contains "$out" "--Readings: $n" "count"
  assert_contains "$out" "--Min / max: $min / $max mg/dL" "min and max"
  assert_contains "$out" "--Average: $mean mg/dL" "average"
  assert_contains "$out" "--Below: ${pb}%   Above: ${pa}%" "share below and above the range"
  assert_contains "$out" "--In range (70–180 mg/dL): $(( 100 - pb - pa ))%" "time in range"
  assert_contains "$out" "--Variability: SD $sd mg/dL, CV ${cv}%" "standard deviation and CV"
  assert_contains "$out" "--Below 70: 1x, 21 min in total, lowest 60 mg/dL" "the 21 minute low episode"
  assert_match "$out" 'Last 24 h \([0-9]+ h of data\)  ' "the header says how much data there is"
}

test_last_24h_in_mmol() {
  local i
  for (( i = 0; i < 6; i++ )); do put_row $(( NOW0 - (6 - i) * 600 )) $(( 90 + i * 10 )); done
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 GLUCOSE_UNIT=mmol NOW_FIX=$NOW0)
  assert_contains "$out" "--Min / max: 5.0 / 7.8 mmol/L" "min and max in mmol/L (90..140 and the current 120)"
  assert_contains "$out" "In range (3.9–10.0 mmol/L)" "thresholds in mmol/L"
}

test_last_24h_ignores_old_rows_and_duplicates() {
  put_row $(( NOW0 - 30 * 3600 )) 300
  put_row $(( NOW0 - 600 )) 100; put_row $(( NOW0 - 600 )) 100; put_row $(( NOW0 - 1200 )) 110
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 NOW_FIX=$NOW0)
  assert_contains "$out" "--Readings: 3" "a 30 hour old row is outside the window and a duplicate row counts once"
  assert_contains "$out" "--Min / max: 100 / 120" "…so the old 300 is not in the maximum"
}

test_last_24h_needs_two_readings_and_can_be_switched_off() {
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 NOW_FIX=$NOW0)
  assert_not_contains "$out" "Last 24 h" "one reading is not a statistic"
  put_row $(( NOW0 - 600 )) 100
  out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=0 NOW_FIX=$((NOW0 + 60)))
  assert_not_contains "$out" "Last 24 h" "STATS_ENABLED=0"
}

# GMI ---------------------------------------------------------------------------------------------------
fill_days() {   # fill_days DAYS VALUE: one reading per hour for the last DAYS days
  local h
  for (( h = 1; h <= $1 * 24; h++ )); do put_row $(( NOW0 - h * 3600 )) "$2"; done
}

test_gmi_with_enough_data() {
  fill_days 15 150
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0)
  # 3.31 + 0.02392 * 150 = 6.898
  assert_contains "$out" "GMI (est. A1C): 6.9% (14 d)" "header shows the first reliable window"
  assert_match "$out" '--14 days: 6\.9% \(mean 150 mg/dL, data 9[0-9]%|100%\)' "14 day row with the mean and coverage"
  assert_contains "$out" "--30 days: not enough data (" "30 days: only half the window has data"
  assert_contains "$out" "href=https://diabetes.org/about-diabetes/a1c" "the note opens the ADA page"
  assert_file "$C/gmi" "cached"
}

test_gmi_needs_70_percent_coverage() {
  fill_days 7 150
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0)
  assert_contains "$out" "GMI (est. A1C): not enough data" "a week is not enough"
  assert_match "$out" '--14 days: not enough data \(5[0-9]% coverage\)' "coverage is reported"
}

test_gmi_is_cached_for_an_hour() {
  fill_days 15 150
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0 >/dev/null
  local m1; m1=$(stat -f %m "$C/gmi")
  sleep 1
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$((NOW0 + 600)) >/dev/null
  assert_eq "$(stat -f %m "$C/gmi")" "$m1" "not recomputed after 10 minutes"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$((NOW0 + 3700)) >/dev/null
  assert_match "$(cat "$C/gmi" | head -1)" "^$((NOW0 + 3700))$" "recomputed after an hour"
  assert_not_contains "$(plug LOG_ENABLED=1 GMI_ENABLED=0 NOW_FIX=$NOW0)" "GMI (est" "GMI_ENABLED=0"
}

run_tests
finish
