#!/bin/bash
# "Last 24 h" statistics and the GMI submenu, checked against numbers computed independently from the same data.
# shards: 2
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

NOW0=$(date +%s)
# put_row EPOCH VALUE: appends a log row (with the epoch column) to the daily file of that epoch's local date
put_row() {
  local f; f="$BASE/log/$(date -r "$1" +%d-%m-%Y).log"
  mkdir -p "$BASE/log"
  [ -s "$f" ] || echo "date,time,value_mg_dl,trend,epoch" > "$f"
  echo "$(date -r "$1" '+%Y-%m-%d,%H:%M'),$2,3,$1" >> "$f"
}
# put_legacy EPOCH VALUE: the same row in the old format, without the epoch (files written before version 1.6)
put_legacy() {
  local f; f="$BASE/log/$(date -r "$1" +%d-%m-%Y).log"
  mkdir -p "$BASE/log"
  [ -s "$f" ] || echo "date,time,value_mg_dl,trend,epoch" > "$f"
  echo "$(date -r "$1" '+%Y-%m-%d,%H:%M'),$2,3," >> "$f"
}

test_today_since_midnight() {
  local now i blk out
  now=$(date -j -f '%Y-%m-%d %H:%M:%S' "2026-12-20 15:00:00" +%s)
  for (( i = 0; i < 6; i++ )); do put_row "$(date -j -f '%Y-%m-%d %H:%M:%S' "2026-12-19 $((17 + i)):00:00" +%s)" 300; done      # yesterday: not in Today
  for (( i = 0; i < 10; i++ )); do put_row $(( now - 7200 + i * 600 )) 100; done
  for (( i = 0; i < 5; i++ )); do put_row $(( now - 3600 + i * 60 )) 60; done
  out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=140 NOW_FIX=$now)
  blk=$(printf '%s\n' "$out" | awk '/^----Today /{t=1; next} t&&/^------/{print; next} t{exit}')
  assert_contains "$out" "----Today " "Today is a submenu of Info..."
  assert_eq "$(printf '%s\n' "$out" | grep -n '^----Today ' | cut -d: -f1)" "$(( $(printf '%s\n' "$out" | grep -n '^----Last 24 h' | cut -d: -f1) - $(printf '%s\n' "$blk" | grep -c .) - 1 ))" "...right before Last 24 h"
  assert_contains "$blk" "Readings: 16" "only today's readings (15 and the current one) are counted, not yesterday's"
  assert_contains "$blk" "Min / max: 60 / 140 mg/dL" "their extremes"
  assert_contains "$blk" "Below: 31%   Above: 0%" "and the share below the range (5 of 16)"
  assert_contains "$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 NOW_FIX=$now LANG_CODE=pl)" "----Dziś " "in Polish"
  assert_not_contains "$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=0 NOW_FIX=$now)" "Today " "STATS_ENABLED=0 hides it with the rest"
}

test_last_24h_numbers() {
  # 17 readings, 10 minutes apart, ending 10 minutes ago; three of them (a 21 minute run) are lows; the plugin adds
  # the 18th (the current reading, value 140).
  local i v vals=()
  for (( i = 0; i < 17; i++ )); do
    v=$(( 100 + (i * 13) % 90 )); (( i >= 5 && i <= 7 )) && v=60
    vals+=("$v"); if (( i % 2 )); then put_row $(( NOW0 - (17 - i) * 600 )) "$v"; else put_legacy $(( NOW0 - (17 - i) * 600 )) "$v"; fi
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
  assert_contains "$out" "--Below 70: 1x, 21 min, lowest 60 mg/dL" "the 21 minute low episode"
  assert_match "$out" 'Last 24 h \([0-9]+ h of data\)  ' "the header says how much data there is"
  assert_match "$out" '(^|'$'\n'')----Last 24 h' "Last 24 h is a submenu of Info, in Tools (four dashes), not a menu of its own"
  assert_match "$out" '(^|'$'\n'')------Readings: ' "its lines are one level deeper (six dashes)"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^Last 24 h')" "0" "nothing of it is left in the main part of the menu"
  assert_eq "$(printf '%s\n' "$out" | grep -n -- '^--Info' | head -1 | cut -d: -f1 | awk '{ print ($1 > 0) }')" "1" "Info is there"
  assert_eq "$(printf '%s\n' "$out" | awk '/^Tools \| /{t=1} t&&/^--Info/{i=NR} t&&/^----Last 24 h/{l=NR} t&&/^--Open log folder|^--Diagnostics/{o=NR} END{print (i>0 && l>i && (o==0 || l<o))}')" "1" "inside Info, before the rest of Tools"
  local spark; spark=$(printf '%s\n' "$out" | grep '^----Last 24 h' | head -1 | sed -e 's/ | shell=.*//' -e 's/^.*  //')
  assert_eq "$(( $(printf '%s' "$spark" | wc -m) <= 13 ? 1 : 0 ))" "1" "the chart in the header has one character per two hours, at most 13 (it was 25 once, which made the menu wide)"
  assert_match "$spark" '^[▁▂▃▄▅▆▇█·]+$' "and only chart characters"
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
# gmi_show: the first run starts the background computation; wait for it, then show the result
gmi_show() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0 >/dev/null
  wait_for "$C/gmi" || return 1
  sleep 0.2
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0
}

test_gmi_with_enough_data() {
  fill_days 15 150
  local out; out=$(gmi_show)
  # 3.31 + 0.02392 * 150 = 6.898
  assert_contains "$out" "A1C: 6.9% (14 d)" "header shows the first reliable window"
  assert_match "$out" '--14 days: 6\.9% \(mean 150 mg/dL, data (9[0-9]|100)%\)' "14 day row with the mean and coverage"
  assert_contains "$out" "--30 days: not enough data (" "30 days: only half the window has data"
  assert_contains "$out" "href=https://diabetes.org/about-diabetes/a1c" "the note opens the ADA page"
}

test_gmi_is_computed_in_the_background() {
  fill_days 15 150
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0)
  assert_contains "$out" "A1C: calculating…" "the first refresh does not wait for the result"
  wait_for "$C/gmi"; sleep 0.3
  assert_file "$C/gmi" "…it starts a job, which writes the result (the lock that marks a running job may be gone by now on a fast machine, so it is not looked at)"
  assert_no_file "$C/gmi.lock" "the lock is released when the job is done"
}

test_gmi_lock_prevents_a_second_job_and_stale_locks_expire() {
  fill_days 15 150
  : > "$C/gmi.lock"
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0)
  sleep 1.5
  assert_no_file "$C/gmi" "with a fresh lock no second job is started"
  assert_contains "$out" "calculating" "…and the menu says it is calculating"
  touch -t 202001010000 "$C/gmi.lock"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0 >/dev/null
  assert_no_file "$C/gmi.lock" "a lock older than 5 minutes (a dead job) is removed"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$NOW0 >/dev/null
  wait_for "$C/gmi" || true
  assert_file "$C/gmi" "and the next refresh starts the job again"
}

test_gmi_needs_70_percent_coverage() {
  fill_days 7 150
  local out; out=$(gmi_show)
  assert_contains "$out" "A1C: not enough data" "a week is not enough"
  assert_match "$out" '--14 days: not enough data \(5[0-9]% coverage\)' "coverage is reported"
}

test_gmi_is_cached_for_an_hour_and_refreshed_in_the_background() {
  fill_days 15 150
  gmi_show >/dev/null
  local m1; m1=$(stat -f %m "$C/gmi")
  sleep 1
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$((NOW0 + 600)) >/dev/null
  sleep 0.5
  assert_eq "$(stat -f %m "$C/gmi")" "$m1" "not recomputed after 10 minutes"
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 GMI_ENABLED=1 NOW_FIX=$((NOW0 + 3700)))
  assert_contains "$out" "A1C: 6.9% (14 d)" "after an hour the old result is still shown while the new one is computed"
  sleep 2
  assert_eq "$(head -1 "$C/gmi")" "$((NOW0 + 3700))" "…and the cache is refreshed by the background job"
  assert_not_contains "$(plug LOG_ENABLED=1 GMI_ENABLED=0 NOW_FIX=$NOW0)" "A1C:" "GMI_ENABLED=0"
}

test_gmi_uses_the_epoch_and_legacy_rows_together() {
  local h
  for (( h = 1; h <= 15 * 24; h++ )); do
    if (( h % 2 )); then put_row $(( NOW0 - h * 3600 )) 150; else put_legacy $(( NOW0 - h * 3600 )) 150; fi
  done
  assert_contains "$(gmi_show)" "A1C: 6.9% (14 d)" "a log with old and new rows mixed gives the same answer"
}

# The epoch of a row beats its local date and time (they can be ambiguous when the clocks go back).
test_epoch_beats_local_time_in_the_window() {
  put_row $(( NOW0 - 600 )) 100
  # local text says "just now", but the epoch says 30 hours ago: outside the 24 h window
  echo "$(date -r $((NOW0 - 60)) '+%Y-%m-%d,%H:%M'),300,3,$((NOW0 - 30 * 3600))" >> "$BASE/log/$(date -r $((NOW0 - 600)) +%d-%m-%Y).log"
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 NOW_FIX=$NOW0)
  assert_contains "$out" "--Readings: 2" "the row whose epoch is 30 hours old is not counted"
  assert_contains "$out" "--Min / max: 100 / 120" "so its 300 is not in the maximum"
}

test_last_24h_goal_line() {
  local i
  for (( i = 0; i < 9; i++ )); do put_row $(( NOW0 - (10 - i) * 600 )) $(( i == 0 ? 250 : 120 )); done   # 1 high, 8 in range, plus the current 140: 9 of 10 in range
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=140 NOW_FIX=$NOW0)
  assert_contains "$out" "--Goal 70%: ▰▰▰▰▰▰▰▰▰▰ reached" "the default goal of 70% is reached, the bar is full"
  out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=140 NOW_FIX=$NOW0 TIR_TARGET=95)
  assert_contains "$out" "--Goal 95%: ▰▰▰▰▰▰▰▰▰▱ 5 points to go" "a higher goal: the bar is partly filled and the missing points are shown"
  assert_not_contains "$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=140 NOW_FIX=$NOW0 TIR_TARGET=0)" "▰" "0 hides the goal (its bar is not drawn)"
  assert_contains "$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=140 NOW_FIX=$NOW0 LANG_CODE=pl)" "--Cel 70%:" "Polish"
}

test_sensor_line_has_the_numbers_of_the_sensor() {
  local i
  for (( i = 0; i < 40; i++ )); do put_row $(( NOW0 - 30 * 60 - i * 300 )) $(( i % 4 == 0 ? 250 : 120 )); done        # 40 readings; one in four is high
  local out; out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=120 FK_SENSOR_AGE_MIN=300 FK_SENSOR_W=60 NOW_FIX=$NOW0)
  assert_match "$out" 'Sensor: day 1 of 14, .* \| shell=/usr/bin/true' "the line is the parent of a submenu"
  assert_match "$out" '--Since it started \(.*\): 41 readings' "readings since the activation (the current one included)"
  assert_match "$out" '(^|'$'\n'')------Since it started' "the numbers of the sensor are one level deeper than the sensor line, which is in Info, in Tools (six dashes)"
  assert_not_contains "$(printf '%s\n' "$out" | grep '^--[A-Z]' | grep -v 'Open\|Forget\|Export\|Diag\|Setup\|Info\|About\|Add\|More\|Recent\|Last\|Snooze\|Resume\|🍎\|💉\|💪')" "Since it started" "none of them is a stray entry of Tools"
  assert_contains "$out" "--Average: 152 mg/dL, variability CV " "the average and the CV"
  assert_contains "$out" "--In range (70–180 mg/dL): 76%   Below: 0%   Above: 24%" "the shares"
  out=$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=120 FK_SENSOR_AGE_MIN=300 FK_SENSOR_W=60 NOW_FIX=$NOW0 STATS_ENABLED=0)
  assert_not_contains "$out" "Since it started" "no statistics, no submenu"
  rm -rf "$BASE/log"; put_row $(( NOW0 - 600 )) 100
  assert_not_contains "$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 STATS_ENABLED=1 FK_VAL=120 FK_SENSOR_AGE_MIN=300 FK_SENSOR_W=60 NOW_FIX=$NOW0)" "Since it started" "with fewer than 30 readings there is nothing to show"
}

run_tests
finish
