#!/bin/bash
# The HTML report and the CSV export. The report is verified against numbers recomputed independently in Python.
# shards: 3
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_report_matches_an_independent_calculation() {
  have_python || { skip "report oracle (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local now; now=$(date +%s)
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 14 >/dev/null
  plug LOG_ENABLED=1 CGM_REPORT_NO_OPEN= -- --report 7 >/dev/null
  assert_contains "$(cat "$SB/open.log")" "open $BASE/report/report-7d.html" "the report is opened in the browser"
  assert_file "$BASE/report/report-14d.html" "the report is written"
  assert_eq "$(stat -f %Lp "$BASE/report/report-14d.html")" "600" "and it is private"
  local line
  python3 "$ROOT/tests/oracle/check_report.py" "$BASE/log" "$BASE/report/report-14d.html" 14 "$now" > "$SB/oracle.txt"; local rc=$?
  while IFS= read -r line; do
    case $line in OK*) ok "${line#OK  }" ;; BAD*) fail "${line#BAD }" ;; *) printf '         %s\n' "$line" ;; esac
  done < "$SB/oracle.txt"
  assert_eq "$rc" "0" "the oracle found no difference"
}

test_night_can_span_midnight() {
  have_python || { skip "night settings (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local now line out; now=$(date +%s)
  plug LOG_ENABLED=1 NOW_FIX=$now NIGHT_START=22 NIGHT_END=6 -- --report 14 >/dev/null
  assert_contains "$(cat "$BASE/report/report-14d.html")" "Night (22:00-06:00)" "the night starts at 22:00"
  assert_contains "$(cat "$BASE/report/report-14d.html")" "Day (06:00-22:00)" "and the day is the rest"
  python3 "$ROOT/tests/oracle/check_report.py" "$BASE/log" "$BASE/report/report-14d.html" 14 "$now" 22 6 > "$SB/oracle.txt"
  out=$(grep -E 'night|day:' "$SB/oracle.txt")
  while IFS= read -r line; do case $line in OK*) ok "${line#OK  }" ;; BAD*) fail "${line#BAD }" ;; esac; done <<<"$out"
  plug LOG_ENABLED=1 NOW_FIX=$now NIGHT_START=1 NIGHT_END=5 LANG_CODE=pl -- --report 14 >/dev/null
  assert_contains "$(cat "$BASE/report/report-14d.html")" "Noc (01:00-05:00)" "a night inside the day, Polish"
  assert_contains "$(cat "$BASE/report/report-14d.html")" "Dzień (05:00-01:00)" "its day wraps round midnight"
  out=$(plug LOG_ENABLED=1 NIGHT_START=6 NIGHT_END=6 -- 2>&1)
  assert_contains "$out" "invalid value of NIGHT_START ('6-6'), using default 0-6" "start equal to end is refused"
  out=$(plug LOG_ENABLED=1 NIGHT_END=24 -- 2>&1)
  assert_contains "$out" "invalid value of NIGHT_START ('0-24'), using default 0-6" "so is an hour above 23"
  plug LOG_ENABLED=1 NOW_FIX=$now NIGHT_START=6 NIGHT_END=6 -- --report 14 >/dev/null
  assert_contains "$(cat "$BASE/report/report-14d.html")" "Night (00:00-06:00)" "and the default night is used"
}

test_a_range_of_dates_matches_the_oracle() {
  have_python || { skip "date ranges (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local now a b line; now=$(date +%s)
  a=$(date -r $((now - 12 * 86400)) +%Y-%m-%d); b=$(date -r $((now - 5 * 86400)) +%Y-%m-%d)
  local out; out=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report "$a..$b")
  assert_eq "$out" "$BASE/report/report-${a}_${b}.html" "the file is named after the dates"
  python3 "$ROOT/tests/oracle/check_report.py" "$BASE/log" "$out" "$a..$b" "$now" > "$SB/oracle.txt"; local rc=$?
  while IFS= read -r line; do case $line in OK*) ok "${line#OK  }" ;; BAD*) fail "${line#BAD }" ;; esac; done < "$SB/oracle.txt"
  assert_eq "$rc" "0" "the oracle found no difference for the date range"
  local html; html=$(cat "$out")
  assert_contains "$html" "$a to $b" "the page names the range"
  assert_contains "$html" "Compared with the previous period" "and compares with the period before it"
  assert_contains "$html" "<th>This period ($a to $b)</th>" "with the dates in the table header"
}

test_the_report_says_why_a_part_is_missing() {
  have_python || { skip "report hints (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" now html
  now=$(ep_of '2026-12-20 19:00')
  python3 "$g" "$BASE/log" 2026-12-19 120; python3 "$g" "$BASE/log" 2026-12-20 120
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "No comparison with the previous period: the log has no readings for it." "two days of readings, none before them: the report says why there is no comparison"
  assert_not_contains "$html" "Compared with the previous period" "(and there is no table)"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Brak porównania z poprzednim okresem" "Polish"
  rm -rf "$BASE/log"; mkdir -p "$BASE/log"
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  now=$(date +%s)
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_not_contains "$html" "No comparison with the previous period" "with a previous period there is the table, not the hint"
}

test_a_calendar_month() {
  have_python || { skip "months (python3 not available)"; return; }
  mkdir -p "$BASE/log"
  python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-10-31 100; python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-11-01 150
  python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-11-30 200; python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-12-01 120
  local now html; now=$(date -j -f '%Y-%m-%d %H:%M' '2026-12-10 12:00' +%s)
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 2026-11 >/dev/null; cat "$BASE/report/report-2026-11.html")
  assert_contains "$html" "2026-11-01 to 2026-11-30" "the month runs from the 1st to the 30th"
  assert_contains "$html" "<b>576</b>" "two full days of 288 readings (the 1st and the 30th), not the days around them"
  assert_contains "$html" "<b>175 <small>mg/dL</small></b>" "their mean, (150 + 200) / 2"
  assert_contains "$html" "<th>Before (2026-10-01 to 2026-10-31)</th>" "compared with the whole month before"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report last-month >/dev/null; cat "$BASE/report/report-2026-11.html")
  assert_contains "$html" "2026-11-01 to 2026-11-30" "last-month is the same page"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report month >/dev/null
  assert_contains "$(cat "$BASE/report/report-2026-12.html")" "2026-12-01 to 2026-12-31" "month is the current one"
}

test_invalid_periods_fall_back_to_14_days() {
  mkdir -p "$BASE/log"
  local arg out
  for arg in 2026-02-31..2026-03-01 2026-12-12..2026-12-08 2026-13 nonsense 0 400; do
    out=$(plug LOG_ENABLED=1 -- --report "$arg" 2>&1)
    assert_contains "$out" "report-14d.html" "'$arg' gives the 14 day report"
  done
  assert_contains "$(plug LOG_ENABLED=1 -- --report nonsense 2>&1)" "unknown period 'nonsense'" "and says so on stderr"
}

test_a_30_day_report_matches_the_oracle_including_the_weeks() {
  have_python || { skip "30 day report (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local now line; now=$(date +%s)
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 30 >/dev/null
  python3 "$ROOT/tests/oracle/check_report.py" "$BASE/log" "$BASE/report/report-30d.html" 30 "$now" > "$SB/oracle.txt"; local rc=$?
  while IFS= read -r line; do case $line in OK*) ok "${line#OK  }" ;; BAD*) fail "${line#BAD }" ;; esac; done < "$SB/oracle.txt"
  assert_eq "$rc" "0" "the oracle found no difference for 30 days"
  assert_contains "$(grep -c 'week by week' "$SB/oracle.txt")" "1" "and it checked the weeks"
}

# --- sensor by sensor, the context of a low episode, targets, the rate of change, data quality -----------------------
ep_of() { date -j -f '%Y-%m-%d %H:%M:%S' "$1:00" +%s; }      # (BSD date takes the seconds from the clock when the format has none)

test_sensor_by_sensor_table() {
  have_python || { skip "sensors (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" html now
  python3 "$g" "$BASE/log" 2026-11-14 100; python3 "$g" "$BASE/log" 2026-11-15 200; python3 "$g" "$BASE/log" 2026-11-16 150
  { echo "epoch,date,time,event"; echo "$(ep_of '2026-11-14 00:00'),2026-11-14,00:00,sensor_start"; echo "$(ep_of '2026-11-15 00:00'),2026-11-15,00:00,sensor_start"; } > "$BASE/log/events.csv"
  now=$(ep_of '2026-11-17 00:30')
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<h2>Sensor by sensor</h2>" "two sensors with readings: a table"
  assert_contains "$html" "<tr><td>2026-11-14 00:00</td><td>288</td><td>100</td><td>0%</td><td>100%</td><td>0%</td><td>100</td></tr>" "the first sensor: one day of 100 mg/dL"
  assert_contains "$html" "<tr><td>2026-11-15 00:00</td><td>576</td><td>175</td><td>14%</td><td>50%</td><td>0%</td><td>200</td></tr>" "the second: 200 and 150, and 200 in its first 24 hours"
  { echo "epoch,date,time,event"; echo "$(ep_of '2026-11-14 00:00'),2026-11-14,00:00,sensor_start"; } > "$BASE/log/events.csv"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_not_contains "$html" "Sensor by sensor" "one sensor: no comparison"
  assert_contains "$html" "<h2>Sensors started in this period</h2>" "just the list"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Sensory założone w tym okresie" "Polish"
}

test_low_episode_context() {
  have_python || { skip "low episodes (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" html now
  python3 "$g" "$BASE/log" 2026-11-15 120 dip; python3 "$g" "$BASE/log" 2026-11-16 120 dip; python3 "$g" "$BASE/log" 2026-11-14 120
  { echo "epoch,date,time,note"; echo "$(ep_of '2026-11-15 01:00'),2026-11-15,01:00,late snack"; echo "$(ep_of '2026-11-16 02:00'),2026-11-16,02:00,exercise"; echo "$(ep_of '2026-11-16 03:10'),2026-11-16,03:10,after it"; } > "$BASE/log/notes.csv"
  now=$(ep_of '2026-11-17 00:30')
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "2 of 2 low episodes started at night (00:00-06:00) and 0 by day." "both episodes were at night"
  assert_contains "$html" "<tr><td>2026-11-15 03:00</td><td>31</td><td>55</td><td>-65</td><td style=\"text-align:left\">01:00 late snack</td></tr>" "31 minutes at 55 after 120: a fall of 65, with the note from two hours before"
  assert_contains "$html" "<td>-65</td><td style=\"text-align:left\">02:00 exercise</td></tr>" "the other one has its own note (and not the one written after it)"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now NIGHT_START=10 NIGHT_END=14 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "0 of 2 low episodes started at night (10:00-14:00) and 2 by day." "with another night"
}

test_targets_rate_and_gaps() {
  have_python || { skip "targets (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" html now
  python3 "$g" "$BASE/log" 2026-11-14 100
  sed -i '' '/,1[0-2]:[0-5][0-9],/d' "$BASE/log/14-11-2026.log"
  now=$(ep_of '2026-11-15 00:30')
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<tr><td>Time in range (70-180 mg/dL)</td><td>100.0%</td><td>&gt;= 70%</td><td style=\"color:#2e9b4a;font-weight:bold\">met</td></tr>" "a flat 100: all targets are met"
  assert_contains "$html" "<tr><td>Time below 54 mg/dL</td><td>0.0%</td><td>&lt; 1%</td>" "the very low target"
  assert_contains "$html" "<tr><td>Variability (CV)</td><td>0%</td><td>&lt;= 36%</td>" "and the CV"
  assert_contains "$html" "Steady (under 1 mg/dL per minute)" "a flat line is steady"
  assert_match "$html" "Steady \\(under 1 mg/dL per minute\\) 100.0%" "all of the time"
  assert_contains "$html" "1 gaps of more than 30 minutes in the readings, 3 h 5 min in all" "the 10:00-12:59 hole is one gap, 09:55 to 13:00"
  assert_contains "$html" "<tr><td>2026-11-14 09:55</td><td>3 h 5 min</td></tr>" "listed with its start and length"
  python3 "$g" "$BASE/log" 2026-11-14 300
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<td>0.0%</td><td>&gt;= 70%</td><td style=\"color:#c0392b;font-weight:bold\">not met</td>" "all above 250: the targets are missed"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "niespełniony" "Polish"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_UNIT=mmol -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Time in range (3.9-10.0 mmol/L)" "the limits in mmol/L"
}

test_report_arguments_and_modes() {
  have_python || { skip "report arguments (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  assert_contains "$(plug LOG_ENABLED=1 -- --report 9999)" "report-14d.html" "an absurd number of days falls back to 14"
  assert_contains "$(plug LOG_ENABLED=1 -- --report abc)" "report-14d.html" "so does text"
  plug LOG_ENABLED=1 GLUCOSE_UNIT=mmol -- --report 7 >/dev/null
  assert_contains "$(cat "$BASE/report/report-7d.html")" "mmol/L" "mmol/L in the report"
  plug LOG_ENABLED=1 LANG_CODE=pl -- --report 7 >/dev/null
  assert_contains "$(cat "$BASE/report/report-7d.html")" "Raport glikemii" "Polish"
  local out; out=$(plug LOG_ENABLED=0 -- --report 7 2>&1); local rc=$?
  assert_contains "$out" "Logging is off" "logging off: a clear message"
}

test_report_for_an_empty_period() {
  mkdir -p "$BASE/log"
  plug LOG_ENABLED=1 -- --report 7 >/dev/null
  assert_contains "$(cat "$BASE/report/report-7d.html")" "No readings in the log for the last 7 days" "an honest page, not an error"
}

test_report_escapes_texts() {
  mkdir -p "$BASE/log"
  printf 'T_REP_TITLE="<script>x</script> & co"\n' > "$BASE/i18n/pl.lang.tmp"
  cat "$ROOT/i18n/pl.lang" "$BASE/i18n/pl.lang.tmp" > "$BASE/i18n/pl.lang"
  plug LOG_ENABLED=1 LANG_CODE=pl -- --report 7 >/dev/null
  local html; html=$(cat "$BASE/report/report-7d.html")
  assert_not_contains "$html" "<script>x" "a translation cannot inject markup into the report"
  assert_contains "$html" "&lt;script&gt;x" "it is escaped instead"
}

# --- export ------------------------------------------------------------------------------------------
test_export_is_sorted_and_deduplicated() {
  have_python || { skip "export (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local raw uniq out csv
  raw=$(cat "$BASE"/log/*.log | grep -vc '^date')
  uniq=$(cat "$BASE"/log/*.log | grep -v '^date' | cut -d, -f1,2 | sort -u | wc -l | tr -d ' ')
  out=$(plug LOG_ENABLED=1 CGM_REPORT_NO_OPEN= -- --export all); csv=$out
  assert_eq "$(basename "$csv")" "glucose-all.csv" "file name"
  assert_eq "$(head -1 "$csv")" "date,time,glucose_mg_dl,trend,epoch" "header"
  assert_eq "$(( $(wc -l < "$csv") - 1 ))" "$uniq" "every distinct reading once ($raw raw rows, duplicates dropped)"
  assert_eq "$(tail -n +2 "$csv" | cut -d, -f1,2 | sort -c 2>&1; echo $?)" "0" "rows are sorted by date and time"
  assert_eq "$(stat -f %Lp "$csv")" "600" "private"
  assert_contains "$(cat "$SB/open.log")" "open -R $csv" "revealed in Finder"
}

test_export_windows_and_units() {
  have_python || { skip "export windows (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local csv; csv=$(plug LOG_ENABLED=1 -- --export 3)
  assert_eq "$(basename "$csv")" "glucose-3d.csv" "named after the window"
  local first; first=$(sed -n 2p "$csv" | cut -d, -f1,2)
  assert_eq "$(( $(date -j -f '%Y-%m-%d %H:%M' "${first/,/ }" +%s) >= $(date +%s) - 3 * 86400 - 60 ? 1 : 0 ))" "1" "nothing older than 3 days"
  csv=$(plug LOG_ENABLED=1 GLUCOSE_UNIT=mmol -- --export 1)
  assert_match "$(sed -n 2p "$csv")" ',[0-9]+,[0-9]?,[0-9]*,[0-9]+\.[0-9]$' "…with one decimal after the epoch"
  assert_eq "$(head -1 "$csv")" "date,time,glucose_mg_dl,trend,epoch,glucose_mmol_l" "epoch comes before the mmol/L column"
  assert_contains "$(plug LOG_ENABLED=1 -- --export abc)" "glucose-30d.csv" "text falls back to 30 days"
  assert_contains "$(plug LOG_ENABLED=0 -- --export 7 2>&1)" "Logging is off" "logging off: a clear message"
}

test_clocks_going_back_do_not_lose_an_hour() {
  # Europe/Warsaw, 2026-10-25: 03:00 CEST becomes 02:00 CET, so 02:30 happens twice (epochs one hour apart)
  mkdir -p "$BASE/log"
  local f="$BASE/log/25-10-2026.log"
  {
    echo "date,time,value_mg_dl,trend,epoch"
    echo "2026-10-25,02:30,110,3,1792888200"      # 02:30 CEST (00:30 UTC)
    echo "2026-10-25,02:30,120,3,1792891800"      # 02:30 CET  (01:30 UTC)
    echo "2026-10-25,02:31,121,3,1792891860"
    echo "2026-10-25,02:31,121,3,1792891860"      # a real duplicate (same epoch)
    echo "2026-10-25,02:40,99,3,"                 # a legacy row without an epoch ...
    echo "2026-10-25,02:40,99,3,"                 # ... and its duplicate, found by date and time as before
  } > "$f"
  local csv; csv=$(plug LOG_ENABLED=1 TZ=Europe/Warsaw -- --export all)
  assert_eq "$(( $(wc -l < "$csv") - 1 ))" "4" "both 02:30 readings stay (two epochs), the true duplicates go"
  assert_contains "$(cat "$csv")" "2026-10-25,02:30,110,3,1792888200" "the CEST reading"
  assert_contains "$(cat "$csv")" "2026-10-25,02:30,120,3,1792891800" "the CET reading"
  assert_eq "$(tail -n +2 "$csv" | cut -d, -f5 | tr '\n' ' ')" "1792888200 1792891800 1792891860  " "sorted by time; the legacy row has an empty epoch"
}

test_report_lists_the_sensors_started_in_the_period() {
  mkdir -p "$BASE/log"
  local now i; now=$(date +%s)
  { echo "date,time,value_mg_dl,trend,epoch"
    for i in 1 2 3 4 5; do echo "$(date -r $((now - i * 600)) '+%Y-%m-%d,%H:%M'),$((100 + i)),3,$((now - i * 600))"; done
  } > "$BASE/log/$(date +%d-%m-%Y).log"
  {
    echo "epoch,date,time,event"
    echo "$((now - 30 * 86400)),$(date -r $((now - 30 * 86400)) '+%Y-%m-%d,%H:%M'),sensor_start"
    echo "$((now - 3 * 86400)),$(date -r $((now - 3 * 86400)) '+%Y-%m-%d,%H:%M'),sensor_start"
  } > "$BASE/log/events.csv"
  plug LOG_ENABLED=1 -- --report 7 >/dev/null
  local html; html=$(cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Sensors started in this period" "a section for them"
  assert_contains "$html" "<li>$(date -r $((now - 3 * 86400)) '+%Y-%m-%d %H:%M')</li>" "the sensor of 3 days ago"
  assert_not_contains "$html" "$(date -r $((now - 30 * 86400)) '+%Y-%m-%d %H:%M')" "but not the one of 30 days ago"
  rm "$BASE/log/events.csv"; plug LOG_ENABLED=1 -- --report 7 >/dev/null
  assert_not_contains "$(cat "$BASE/report/report-7d.html")" "Sensors started" "no events, no section"
}

# --- notes ---------------------------------------------------------------------------------------------
test_note_is_saved_with_time_and_cleaned_up() {
  local f="$BASE/log/notes.csv" now=1790000000 row
  plug LOG_ENABLED=1 NOW_FIX=$now -- --note "  lunch, 60 g carbs  " ; assert_eq "$?" "0" "saved"
  assert_eq "$(head -1 "$f")" "epoch,date,time,note" "header"
  row=$(sed -n 2p "$f")
  assert_eq "$row" "$now,$(date -r $now '+%Y-%m-%d,%H:%M'),lunch; 60 g carbs" "epoch, local date and time; commas become semicolons; trimmed"
  plug LOG_ENABLED=1 NOW_FIX=$((now + 60)) -- --note "$(printf 'two\nlines\tand\001bell')" >/dev/null
  assert_match "$(sed -n 3p "$f")" ",twolinesandbell$" "control characters are dropped"
  plug LOG_ENABLED=1 NOW_FIX=$((now + 120)) -- --note "zażółć gęślą jaźń" >/dev/null
  assert_match "$(sed -n 4p "$f")" ",zażółć gęślą jaźń$" "UTF-8 text survives"
  plug LOG_ENABLED=1 NOW_FIX=$((now + 180)) -- --note "$(printf 'x%.0s' $(seq 1 500))" >/dev/null
  assert_eq "$(sed -n 5p "$f" | cut -d, -f4 | tr -d '\n' | wc -c | tr -d ' ')" "200" "long notes are cut at 200 characters"
  assert_eq "$(nlines "$f")" "5" "one line per note"
  assert_eq "$(stat -f %Lp "$f")" "600" "private file"
}

test_note_rejects_empty_text_and_logging_off() {
  local out rc
  out=$(plug LOG_ENABLED=1 -- --note "   " 2>&1); rc=$?
  assert_eq "$rc" "1" "blank text given on the command line is an error"
  assert_contains "$out" "usage: --note [--ago MINUTES] TEXT" "with a usage line"
  assert_no_file "$BASE/log/notes.csv" "and nothing is written"
  out=$(plug LOG_ENABLED=0 -- --note "x" 2>&1); rc=$?
  assert_eq "$rc" "1" "logging off: an error"
  assert_contains "$out" "Logging is off, so notes cannot be saved." "that says why"
}

test_note_dialog_asks_for_the_text() {
  plug LOG_ENABLED=1 NOW_FIX=1790000000 FK_NOTE="insulin 4 u" -- --note >/dev/null
  assert_contains "$(cat "$SB/dialog.log")" "A short note for the log" "the dialog asks in the user's language"
  assert_match "$(sed -n 2p "$BASE/log/notes.csv")" ",insulin 4 u$" "what was typed is saved"
  local before; before=$(nlines "$BASE/log/notes.csv")
  plug LOG_ENABLED=1 -- --note >/dev/null; assert_eq "$?" "0" "Cancel is not an error"
  plug LOG_ENABLED=1 FK_NOTE="" -- --note >/dev/null; assert_eq "$?" "0" "an empty answer is not an error either"
  assert_eq "$(nlines "$BASE/log/notes.csv")" "$before" "and neither saves anything"
}

test_note_menu_entry() {
  local out; out=$(plug LOG_ENABLED=1 -- 2>&1)
  assert_contains "$out" "Add a note… | shell=" "Notes -> Add a note"
  assert_contains "$out" "param1=--note terminal=false" "it starts the script with --note"
  assert_not_contains "$(plug LOG_ENABLED=0 -- 2>&1)" "Add a note" "no entry while logging is off"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl -- 2>&1)" "Dodaj notatkę…" "Polish"
}

test_note_ago_backdates_the_note() {
  local f="$BASE/log/notes.csv" now=1790000000 out rc
  plug LOG_ENABLED=1 NOW_FIX=$now -- --note --ago 30 "lunch" ; assert_eq "$?" "0" "saved"
  assert_eq "$(sed -n 2p "$f")" "$((now - 1800)),$(date -r $((now - 1800)) '+%Y-%m-%d,%H:%M'),lunch" "the time is 30 minutes earlier"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --note --ago 1440 "yesterday" >/dev/null
  assert_match "$(sed -n 3p "$f")" "^$((now - 86400))," "up to a day back"
  for bad in 0 1441 abc ""; do
    out=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --note --ago "$bad" "x" 2>&1); rc=$?
    assert_eq "$rc" "1" "--ago '$bad' is refused"
  done
  assert_eq "$(nlines "$f")" "3" "and nothing was written for them"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --note -- "--undo" >/dev/null
  assert_match "$(sed -n 4p "$f")" ",--undo$" "-- ends the options, so a note may start with dashes"
}

test_note_ago_ask_uses_a_dialog() {
  local f="$BASE/log/notes.csv" now=1790000000 out
  plug LOG_ENABLED=1 NOW_FIX=$now FK_AGO=45 FK_NOTE="snack" -- --note --ago ask >/dev/null
  assert_match "$(sed -n 2p "$f")" "^$((now - 2700)),.*,snack$" "minutes from the first dialog, text from the second"
  assert_contains "$(cat "$SB/dialog.log")" "How many minutes ago did it happen? (1-1440)" "the first dialog asks for the minutes"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now FK_AGO=abc FK_NOTE="x" -- --note --ago ask 2>&1); local rc=$?
  assert_eq "$rc" "1" "text instead of minutes is refused"
  assert_contains "$out" "not a number of minutes between 1 and 1440" "with a message"
  plug LOG_ENABLED=1 FK_NOTE="x" -- --note --ago ask >/dev/null; assert_eq "$?" "0" "Cancel is not an error"
  assert_eq "$(nlines "$f")" "2" "and nothing else was saved"
}

test_note_undo_removes_the_last_note_added() {
  local f="$BASE/log/notes.csv" now=1790000000 out rc
  out=$(plug LOG_ENABLED=1 -- --note --undo 2>&1); rc=$?
  assert_eq "$rc" "1" "nothing to undo without a file"
  assert_contains "$out" "There is no note to undo." "says so"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --note "first" >/dev/null
  plug LOG_ENABLED=1 NOW_FIX=$((now + 60)) -- --note "second" >/dev/null
  plug LOG_ENABLED=1 NOW_FIX=$((now + 120)) -- --note --ago 90 "third, written afterwards" >/dev/null
  plug LOG_ENABLED=1 -- --note --undo; assert_eq "$?" "0" "undo works"
  assert_eq "$(tail -n 1 "$f" | cut -d, -f4-)" "second" "the note added last is gone, not the one with the latest time"
  plug LOG_ENABLED=1 -- --note --undo >/dev/null; plug LOG_ENABLED=1 -- --note --undo >/dev/null
  assert_eq "$(cat "$f")" "epoch,date,time,note" "everything undone: only the header remains"
  out=$(plug LOG_ENABLED=1 -- --note --undo 2>&1); rc=$?
  assert_eq "$rc" "1" "and then there is nothing to undo again"
  assert_eq "$(find "$BASE/log" -name '*tmp*' | wc -l | tr -d ' ')" "0" "no temporary file is left behind"
}

test_notes_menu_has_earlier_note_and_undo() {
  local out; out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "--Add an earlier note… | shell=$SB/plugin.sh param1=--note param2=--ago param3=ask terminal=false" "the earlier-note entry"
  assert_not_contains "$out" "Undo last note" "no undo entry while there are no notes"
  plug LOG_ENABLED=1 -- --note "pizza, large" >/dev/null
  out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "--Undo last note: pizza; large | shell=$SB/plugin.sh param1=--note param2=--undo terminal=false" "undo shows the note"
  plug LOG_ENABLED=1 -- --note "x | shell=/bin/rm param1=-rf $(printf 'y%.0s' $(seq 1 60))" >/dev/null
  out=$(plug LOG_ENABLED=1); local line; line=$(printf '%s\n' "$out" | grep -- '--Undo last note')
  assert_eq "$(printf '%s' "$line" | grep -o ' | ' | wc -l | tr -d ' ')" "1" "a note cannot add menu parameters through the undo label"
  assert_contains "$line" "Undo last note: x   shell=/bin/rm param1=-rf …" "the label is cleaned and cut at 30 characters"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "Cofnij ostatnią notatkę: " "Polish"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "Dodaj wcześniejszą notatkę…" "Polish, earlier note"
}

test_after_meals_section() {
  have_python || { skip "after meals (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_pattern.py" "$BASE/log" flat 5      # dense, gap-free readings: every note finds the readings around it
  local now html; now=$(date +%s)
  mknotes() { { echo "epoch,date,time,note"; local i=0 t; for t in "$@"; do i=$((i + 1)); local ep=$((now - i * 86400 + 20)); echo "$ep,$(date -r $ep '+%Y-%m-%d,%H:%M'),$t"; done; } > "$BASE/log/notes.csv"; }
  mknotes "Curry" "CURRY night" "curry again" "insulin"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS="curry; pasta" -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_contains "$html" "After meals" "three notes with a meal word (any case): the section appears"
  assert_contains "$html" "(3 meals)" "counting only them"
  assert_contains "$html" "count as meals: curry; pasta" "and says which words count"
  mknotes "Curry" "curry" "insulin"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS="curry" -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_not_contains "$html" "After meals" "two meals are too few"
  assert_contains "$html" "There is no meal section and no chart of the glucose after meals: they need at least 3 notes with a meal word (curry) that have readings around them; this period has 2." "...and the report says why, with the words and the number"
  mknotes "dinner" "lunch" "snack"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_contains "$html" "(3 meals)" "the default words work"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS="" -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_not_contains "$html" "After meals" "an empty list means no meals"
  assert_contains "$html" "this period has 0." "...and the hint counts none"
  mknotes "dinner" "Obiad" "kolacja"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_contains "$html" "Po posiłkach" "Polish"
  mknotes "Curry" "insulin"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl MEAL_WORDS=curry -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")" "w tym okresie jest ich 1." "the hint in Polish"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS=curry CGM_REPORT_BRIEF=1 -- --report 14 >/dev/null; cat "$BASE/report/visit-14d.html" 2>/dev/null)
  assert_not_contains "$html" "meal section" "the one page for a visit has no hint"
}

# --- GRI, narrow range, weekdays and weekends ----------------------------------------------------------------------
# ten readings of the last hours: 1 below 54, 1 low (54-69), 3 at 120, 3 at 135, 1 high (181-250), 1 very high (>250)
tenlog() {
  local now=$1 i v; mkdir -p "$BASE/log"
  { echo "date,time,value_mg_dl,trend,epoch"
    i=0; for v in 50 60 120 120 120 135 135 135 200 300; do i=$((i + 1)); local ep=$((now - i * 600)); echo "$(date -r $ep '+%Y-%m-%d,%H:%M'),$v,3,$ep"; done
  } > "$BASE/log/$(date -r "$now" +%d-%m-%Y).log"
}

test_gri_follows_the_consensus_formula() {
  local now html; now=$(date +%s); tenlog "$now"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<b>78.0 <small>(D)</small></b>" "GRI = 3*10 + 2.4*10 + 1.6*10 + 0.8*10 = 78.0, zone D"
  assert_contains "$html" "glycemia risk index" "with its name"
  assert_contains "$html" "Zone A: below 20" "and an explanation of the zones"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_LOW=100 GLUCOSE_HIGH=150 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<b>78.0 <small>(D)</small></b>" "it uses the consensus limits, not your own range"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "wskaźnik ryzyka glikemii" "Polish"
}

test_narrow_range_is_configurable() {
  local now html; now=$(date +%s); tenlog "$now"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Time in narrow range (80-140 mg/dL)</span><b>60%</b>" "default 80-140: the six readings of 120 and 135"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now NARROW_LOW=100 NARROW_HIGH=130 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Time in narrow range (100-130 mg/dL)</span><b>30%</b>" "100-130: only the three of 120"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_UNIT=mmol NARROW_LOW=5.6 NARROW_HIGH=7.2 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Time in narrow range (5.6-7.2 mmol/L)</span><b>30%</b>" "given in mmol/L"
  local out; out=$(plug LOG_ENABLED=1 NARROW_LOW=140 NARROW_HIGH=80 -- 2>&1)
  assert_contains "$out" "invalid value of NARROW_LOW ('140-80'), using default 80-140" "a range the wrong way round is refused"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now NARROW_LOW=140 NARROW_HIGH=80 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Time in narrow range (80-140 mg/dL)" "and the default is used"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Czas w wąskim zakresie (80-140 mg/dL)" "Polish"
}

test_weekdays_and_weekends_are_split() {
  mkdir -p "$BASE/log"
  # one Saturday and one Wednesday in the past, 3 readings each, at known values (12:00 local)
  local sat wed; sat=$(date -j -f '%Y-%m-%d %H:%M' '2026-11-14 12:00' +%s); wed=$(date -j -f '%Y-%m-%d %H:%M' '2026-11-18 12:00' +%s)
  { echo "date,time,value_mg_dl,trend,epoch"
    local i; for i in 0 1 2; do echo "2026-11-14,12:0$i,200,3,$((sat + i * 60))"; echo "2026-11-18,12:0$i,100,3,$((wed + i * 60))"; done
  } > "$BASE/log/14-11-2026.log"
  local html; html=$(plug LOG_ENABLED=1 NOW_FIX=$((wed + 3600)) -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_contains "$html" "Weekdays and weekends" "the table is there"
  assert_contains "$html" "<tr><td>Weekdays (Mon-Fri)</td><td>3</td><td>100</td><td>0%</td><td>100%</td><td>0%</td><td>0%</td><td>100%</td></tr>" "Wednesday: 3 readings of 100 (CV 0, in range 100%, narrow 100%)"
  assert_contains "$html" "<tr><td>Weekends (Sat-Sun)</td><td>3</td><td>200</td><td>0%</td><td>0%</td><td>0%</td><td>100%</td><td>0%</td></tr>" "Saturday: 3 readings of 200 (above range 100%, not narrow)"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$((wed + 3600)) LANG_CODE=pl -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")" "Weekendy (sob-niedz)" "Polish"
}

# --- the analysis at the bottom of the report ----------------------------------------------------------------------
analysis() {   # analysis PATTERN [VAR=VALUE...]: the report's analysis section as plain text, for a generated pattern
  local pat=$1; shift
  rm -rf "$BASE/log"; python3 "$ROOT/tests/oracle/gen_pattern.py" "$BASE/log" "$pat"
  plug LOG_ENABLED=1 "$@" -- --report 7 >/dev/null
  sed -e 's/<[^>]*>/ /g' "$BASE/report/report-7d.html" | tr -s ' \n' ' ' | sed -e 's/.*Analysis and gentle suggestions//' -e 's/Analiza i łagodne sugestie//'
}

test_analysis_of_a_steady_curve() {
  have_python || { skip "analysis (python3 not available)"; return; }
  local a; a=$(analysis flat)
  assert_contains "$a" "Variability is low: CV 0% is within the 36% consensus target" "a flat curve: low variability"
  assert_contains "$a" "Time in range is 100%, at or above the 70% consensus target." "time in range"
  assert_not_contains "$a" "Time below range" "no complaint about lows"
  assert_not_contains "$a" "Time above range" "or about highs"
  assert_not_contains "$a" "highest around" "and no 'highest around' for a curve with no peaks"
  assert_contains "$a" "not advice" "the introduction says these are suggestions"
}

test_analysis_of_a_swinging_curve() {
  have_python || { skip "analysis (python3 not available)"; return; }
  local a; a=$(analysis noisy)
  assert_contains "$a" "Variability is on the high side: CV " "a swinging curve: high variability"
  assert_contains "$a" "good question for your care team" "with a general idea and a pointer to the care team"
  assert_contains "$a" "Time in range is 0%, below the 70% consensus target." "time in range"
  assert_contains "$a" "Lows come first: please talk to your care team" "lows come first"
  assert_contains "$a" "Time above range is 50% (consensus target: under 25%)" "highs"
  assert_not_contains "$a" "insulin" "no talk of insulin"
}

test_analysis_nights_and_low_episodes() {
  have_python || { skip "analysis (python3 not available)"; return; }
  local a; a=$(analysis nightshigh)
  assert_contains "$a" "Nights run higher than days (mean 160 against 100 mg/dL" "nights above days"
  assert_contains "$a" "The curve is highest around 00:00 (median 160 mg/dL) and lowest around 06:00 (median 100 mg/dL)" "the hours of the highest and lowest medians"
  a=$(analysis lows3)
  assert_contains "$a" "3 of 3 low episodes started around 03:00" "low episodes at the same hour"
  a=$(analysis lows3 GLUCOSE_UNIT=mmol)
  assert_contains "$a" "(median 6.7 mmol/L)" "values in the user's unit"
}

test_analysis_with_too_little_data_and_in_polish() {
  have_python || { skip "analysis (python3 not available)"; return; }
  local f now; now=$(date +%s); f="$BASE/log/$(date +%d-%m-%Y).log"; mkdir -p "$BASE/log"
  { echo "date,time,value_mg_dl,trend,epoch"; echo "$(date -r $now '+%Y-%m-%d,%H:%M'),100,3,$now"; } > "$f"
  plug LOG_ENABLED=1 -- --report 14 >/dev/null
  local html; html=$(cat "$BASE/report/report-14d.html")
  assert_contains "$html" "Too little data for an analysis: only " "one reading: no analysis, just a note"
  assert_not_contains "$html" "Variability is" "and no findings"
  local a; a=$(analysis noisy LANG_CODE=pl)
  assert_contains "$a" "Zmienność jest raczej wysoka" "Polish"
}

# --- heat maps, best and hardest day, the curves after meals ----------------------------------------------------------
test_heat_map_by_weekday_for_a_long_period() {
  have_python || { skip "heat map (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local html; html=$(plug LOG_ENABLED=1 -- --report 60 >/dev/null; cat "$BASE/report/report-60d.html")
  assert_contains "$html" "Heat map: every hour by weekday" "over 31 days the heat map is by weekday"
  assert_not_contains "$html" "Heat map: every hour of every day" "not by date"
  local d n=0; for d in Mon Tue Wed Thu Fri Sat Sun; do [[ $html == *"<title>$d 05:00: "* ]] && n=$(( n + 1 )); done
  assert_eq "$n" "7" "all seven weekdays have a cell"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")" "Mapa cieplna: każda godzina każdego dnia" "Polish, by date"
}

test_best_and_hardest_day() {
  have_python || { skip "best and hardest day (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" html now
  python3 "$g" "$BASE/log" 2026-11-14 100; python3 "$g" "$BASE/log" 2026-11-15 250; python3 "$g" "$BASE/log" 2026-11-16 120 dip
  now=$(date -j -f '%Y-%m-%d %H:%M' '2026-11-17 00:30' +%s)
  echo "$(date -j -f '%Y-%m-%d %H:%M' '2026-11-14 12:30' +%s),2026-11-14,12:30,lunch" > "$BASE/log/notes.csv"; sed -i '' '1i\
epoch,date,time,note
' "$BASE/log/notes.csv"
  echo "$(date -j -f '%Y-%m-%d %H:%M' '2026-11-16 08:00' +%s),2026-11-16,08:00,sensor_start" > "$BASE/log/events.csv"; sed -i '' '1i\
epoch,date,time,event
' "$BASE/log/events.csv"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<h3>Best day: 2026-11-14 " "the day entirely in range is the best"
  assert_contains "$html" "<h3>Hardest day: 2026-11-15 " "the day entirely above range is the hardest"
  local best hard; best=$(sed -n '/<h3>Best day/,/<\/svg>/p' <<<"$html"); hard=$(sed -n '/<h3>Hardest day/,/<\/svg>/p' <<<"$html")
  assert_eq "$(grep -c 'stroke-width="2.2"' <<<"$best")" "1" "the best day: one curve, with the colour of the glucose (a gradient)"
  assert_not_contains "$best" 'stroke-opacity="0.09"' "and no soft halo of translucent strokes around it: the line is sharp"
  assert_not_contains "$best" '<use ' "so the curve is simply drawn, not defined once and referred to"
  assert_not_contains "$best" '<filter' "and nothing is blurred"
  assert_eq "$(grep -c 'fill="url(#dcbest)" fill-opacity' <<<"$best")" "1" "and a tinted area under it"
  assert_contains "$best" 'id="dcbest" gradientUnits="userSpaceOnUse"' "the gradient is in the coordinates of the chart"
  assert_contains "$hard" 'stroke="url(#dchard)"' "the hardest day has its own gradient (the ids must differ)"
  assert_contains "$best" '<stop offset="0.1692" stop-color="#c76a00"/><stop offset="0.2154" stop-color="#f0a020"/><stop offset="0.4385" stop-color="#f0a020"/><stop offset="0.4846" stop-color="#2e9b4a"/><stop offset="0.8615" stop-color="#2e9b4a"/><stop offset="0.9077" stop-color="#e5322d"/>' "above 250 very high, 180-250 high, in range, below 70 low: the colours melt into each other around the limits"
  assert_eq "$(grep -c 'r="7"' <<<"$best")" "1" "the best day shows its note"
  assert_contains "$best" '<g class="nm" data-k="dcbest-1">' "the note number sits in a group that the page can highlight..."
  assert_contains "$html" '<span class="ni" data-k="dcbest-1">1 12:30 lunch</span>' "...together with its text under the chart (hovering over either lights up both)"
  assert_contains "$best" "12:30 lunch" "and lists it under the chart"
  assert_eq "$(grep -c 'r="7"' <<<"$hard")" "0" "the hardest day has no note"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_LOW=125 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<h3>Hardest day: 2026-11-16 " "with a higher low threshold the day of 120 mg/dL is the hardest (all below)"
  assert_contains "$(sed -n '/<h3>Hardest day/,/<\/svg>/p' <<<"$html")" '<stop offset="0.6500" stop-color="#2e9b4a"/><stop offset="0.6962" stop-color="#e5322d"/>' "and the colour of the curve turns red at the new limit"
  assert_contains "$(sed -n '/<h3>Hardest day/,/<\/svg>/p' <<<"$html")" "new sensor" "with the new sensor marked"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_UNIT=mmol -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" ">mmol/L</text>" "the charts are labelled in mmol/L"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Najtrudniejszy dzień: 2026-11-15" "Polish"
}

test_a_single_day_is_only_the_best_day() {
  have_python || { skip "best day (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-11-14 100
  local now html; now=$(date -j -f '%Y-%m-%d %H:%M' '2026-11-15 00:30' +%s)
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "<h3>Best day: 2026-11-14 " "the one day is the best"
  assert_not_contains "$html" "Hardest day" "and not also the hardest"
}

test_meal_curves() {
  have_python || { skip "meal curves (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_pattern.py" "$BASE/log" flat 5
  local now html i; now=$(date +%s)
  { echo "epoch,date,time,note"; for i in 1 2 3; do local ep=$((now - i * 86400 + 20)); echo "$ep,$(date -r $ep '+%Y-%m-%d,%H:%M'),Curry $i"; done; } > "$BASE/log/notes.csv"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS=curry -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_contains "$html" "Change after a meal (mg/dL), by minutes from the note" "three meals: the chart is there"
  assert_contains "$html" "<title>curry (3): " "a curve for the meal word"
  assert_contains "$html" "<title>All meals (3): " "and one for all meals"
  assert_contains "$html" "stroke-width=\"3\"" "the all-meals curve is the thick one"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS=curry GLUCOSE_UNIT=mmol -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_contains "$html" "Change after a meal (mmol/L), by minutes from the note" "in mmol/L the chart says so"
  { echo "epoch,date,time,note"; for i in 1 2; do local ep=$((now - i * 86400 + 20)); echo "$ep,$(date -r $ep '+%Y-%m-%d,%H:%M'),Curry $i"; done; } > "$BASE/log/notes.csv"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS=curry -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_not_contains "$html" "Change after a meal" "two meals: no chart"
  { echo "epoch,date,time,note"; for i in 1 2 3; do local ep=$((now - i * 86400 + 20)); echo "$ep,$(date -r $ep '+%Y-%m-%d,%H:%M'),Curry $i"; done; } > "$BASE/log/notes.csv"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS=curry LANG_CODE=pl -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")" "Zmiana po posiłku (mg/dL)" "Polish"
}

test_reports_menu_has_months_a_custom_range_and_the_archive() {
  mkdir -p "$BASE/log"; local out; out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "----This month | shell=$SB/plugin.sh param1=--report param2=month terminal=false" "this month"
  assert_contains "$out" "----Last month | shell=$SB/plugin.sh param1=--report param2=last-month terminal=false" "last month"
  assert_contains "$out" "----Custom range… | shell=$SB/plugin.sh param1=--report param2=ask terminal=false" "a custom range"
  assert_not_contains "$out" "Open saved reports" "no archive entry before there is an archive"
  mkdir -p "$BASE/report/archive"
  assert_contains "$(plug LOG_ENABLED=1)" "----Open saved reports | shell=/usr/bin/open param1=$BASE/report/archive terminal=false" "and one when there is"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "--Dowolny zakres dat…" "Polish"
}

test_custom_range_dialog() {
  have_python || { skip "range dialog (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-11-14 100; python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" 2026-11-15 120
  local now out; now=$(ep_of '2026-11-17 00:30')
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now FK_NOTE="2026-11-14..2026-11-15" -- --report ask)
  assert_eq "$out" "$BASE/report/report-2026-11-14_2026-11-15.html" "the dates typed in the dialog make the report"
  assert_contains "$(cat "$SB/dialog.log")" "From and to (both included)" "the dialog asks for them"
  assert_contains "$(cat "$SB/dialog.log")" "2026-11-01..2026-11-17" "and proposes this month so far"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report ask 2>&1); assert_eq "$?" "0" "Cancel is not an error"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now FK_NOTE="nonsense" -- --report ask 2>&1); local rc=$?
  assert_eq "$rc" "1" "a nonsense answer is an error"
  assert_contains "$out" "That is not a valid period" "with a message"
}

test_automatic_reports() {
  have_python || { skip "automatic reports (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" a="$BASE/report/archive" now
  python3 "$g" "$BASE/log" 2026-11-15 120; python3 "$g" "$BASE/log" 2026-12-19 120; python3 "$g" "$BASE/log" 2026-12-20 120
  now=$(ep_of '2026-12-20 19:00')
  plug LOG_ENABLED=1 NOW_FIX=$now >/dev/null; sleep 1
  assert_no_file "$a/report-2026-W51.html" "REPORT_AUTO is off by default: nothing is saved"
  plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$((now - 86400 + 3600)) >/dev/null; sleep 1
  assert_no_file "$a/report-2026-W51.html" "on a Saturday: no weekly report"
  rm -f "$C/report.check"; plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$((now - 3 * 3600)) >/dev/null; sleep 1
  assert_no_file "$a/report-2026-W51.html" "on Sunday before 18:00: not yet"
  rm -f "$C/report.check"; plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$now >/dev/null
  wait_for "$a/report-2026-W51.html" 20; assert_file "$a/report-2026-W51.html" "Sunday evening: the report of the week is saved"
  assert_contains "$(cat "$a/report-2026-W51.html")" "Last 7 days" "it is a 7 day report"
  assert_no_file "$BASE/report/report-7d.html" "and it did not touch the report the menu opens"
  sleep 1; assert_contains "$(cat "$SB/alerts.log")" "notification Glucose report | The report of week 2026-W51 is ready" "a notification says so"
  assert_not_contains "$(cat "$SB/open.log" 2>/dev/null)" "archive" "without opening anything"
  : > "$SB/alerts.log"; rm -f "$C/report.check"; plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$((now + 300)) >/dev/null; sleep 1
  assert_not_contains "$(cat "$SB/alerts.log" 2>/dev/null)" "week 2026-W51" "the same week is not reported twice"
  # the month that has just ended
  rm -f "$C/report.check"; now=$(ep_of '2026-12-02 10:00')
  plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$now >/dev/null
  wait_for "$a/report-2026-11.html" 20; assert_file "$a/report-2026-11.html" "in early December: the report of November is saved"
  assert_contains "$(cat "$a/report-2026-11.html")" "2026-11-01 to 2026-11-30" "it covers the whole month"
  rm -f "$C/report.check" "$a/report-2026-11.html"; plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$((now + 3600)) >/dev/null; sleep 1
  assert_no_file "$a/report-2026-11.html" "and only once"
  rm -f "$C/report.check" "$C/report.month"; now=$(ep_of '2027-03-02 10:00'); plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$now >/dev/null; sleep 1
  assert_no_file "$a/report-2027-02.html" "no logs of the month, no report"
}

# --- the look: light, dark, or the system's ------------------------------------------------------------------------
test_report_theme_follows_the_setting() {
  mkdir -p "$BASE/log"
  local html cfg
  html=$(plug LOG_ENABLED=1 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '<html data-theme="auto">' "by default the report follows the system"
  assert_contains "$html" '<meta name="color-scheme" content="light dark">' "and tells the browser both schemes are fine"
  assert_contains "$html" '@media (prefers-color-scheme: dark){html[data-theme=auto]{color-scheme:dark;--bg:#1e1610' "auto: the dark palette applies when the system is dark"
  for cfg in dark Dark DARK; do
    html=$(plug LOG_ENABLED=1 REPORT_THEME=$cfg -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
    assert_contains "$html" '<html data-theme="dark">' "REPORT_THEME=$cfg is dark"
  done
  assert_contains "$html" '<meta name="color-scheme" content="dark">' "and says so to the browser"
  assert_contains "$html" 'html[data-theme=dark]{color-scheme:dark;--bg:#1e1610' "with the dark palette"
  html=$(plug LOG_ENABLED=1 REPORT_THEME=light -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '<html data-theme="light">' "light stays light"
  assert_contains "$html" '<meta name="color-scheme" content="light">' "for the browser too"
  assert_contains "$html" ':root{--bg:#f7f0e6;' "the light palette is the default one"
  assert_contains "$html" '@media print{html[data-theme]{color-scheme:light;--bg:#f7f0e6;' "printing (and the PDF) is always light, even for a dark page"
  local out; out=$(plug LOG_ENABLED=1 REPORT_THEME=purple -- 2>&1)
  assert_contains "$out" "invalid value of REPORT_THEME ('purple'), using default auto" "an unknown theme is a warning"
  html=$(plug LOG_ENABLED=1 REPORT_THEME=purple -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '<html data-theme="auto">' "and the report follows the system"
}

test_every_colour_of_the_report_has_a_dark_counterpart() {
  have_python || { skip "colours (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local g="$ROOT/tests/oracle/gen_day.py" now; now=$(date +%s)
  python3 "$g" "$BASE/log" 2026-11-14 100 dip
  { echo "epoch,date,time,event"; echo "$(ep_of '2026-11-14 00:00'),2026-11-14,00:00,sensor_start"; echo "$(ep_of '2026-11-20 00:00'),2026-11-20,00:00,sensor_start"; } > "$BASE/log/events.csv"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 14 >/dev/null; plug LOG_ENABLED=1 NOW_FIX=$now -- --report 60 >/dev/null
  plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_UNIT=mmol -- --report 30 >/dev/null
  local res; res=$(python3 - "$BASE/report" <<'PY'
import sys, re, glob
bad = []
for f in sorted(glob.glob(sys.argv[1] + "/report-*.html")):
    s = open(f).read()
    css, body = s[s.index("<style>"):s.index("</style>")], s[s.index("</style>"):]
    found = set(re.findall(r'(fill|stroke|stop-color)="(#[0-9a-fA-F]{3,6})"', body)) | {("background", c) for c in re.findall(r"background:(#[0-9a-fA-F]{3,6})", body)} \
          | {("color", c) for c in re.findall(r"[^-]color:(#[0-9a-fA-F]{3,6})", body)}
    for kind, c in found:
        ok = (f'[{kind}="{c}"]' in css) if kind in ("fill", "stroke", "stop-color") else (f"{kind}:{c}" in css)
        if not ok: bad.append((f.rsplit("/", 1)[1], kind, c))
print("unmapped:", sorted(set(bad)) if bad else "none")
PY
)
  assert_eq "$res" "unmapped: none" "every fill, stroke and inline colour of the pages (14, 60 and 30 days, mg/dL and mmol/L, notes, sensors) has a rule that a theme can change"
}

test_bars_blend_their_neighbouring_colours() {
  have_python || { skip "bars (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" now html; now=$(ep_of '2026-11-16 00:30')
  python3 "$g" "$BASE/log" 2026-11-14 150; python3 "$g" "$BASE/log" 2026-11-15 200
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '<div class="bar fade" style="background:linear-gradient(to right, var(--in) 0%, var(--in) 1.50%, var(--in) 48.50%, var(--high) 51.50%, var(--high) 98.50%, var(--high) 100%)">' "half in range, half high: each colour holds, and they melt into each other over 3% of the bar around the middle"
  assert_match "$html" 'flex:50;background:#2e9b4a' "the segments (and their labels) are still there"
  assert_contains "$html" '.bar.fade div{background:transparent!important}' "and are transparent over the gradient"
  assert_contains "$html" 'print-color-adjust:exact' "the bars print in colour"
  python3 "$g" "$BASE/log" 2026-11-14 100; rm -f "$BASE/log/15-11-2026.log"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" 'style="background:linear-gradient(to right, var(--in) 0%, var(--in) 1.50%, var(--in) 98.50%, var(--in) 100%)"' "a single segment is one plain colour"
  assert_contains "$html" 'var(--rs) 0%' "a flat day is all steady in the rate-of-change bar"
  python3 "$ROOT/tests/oracle/gen_pattern.py" "$BASE/log" noisy 3; rm -f "$BASE/log/1[4-5]-11-2026.log"
  html=$(plug LOG_ENABLED=1 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  local rate; rate=$(grep -o 'class="bar fade" style="background:linear-gradient([^"]*' <<<"$html" | tail -1)
  assert_contains "$rate" 'var(--rff)' "a swinging curve falls fast..."
  assert_contains "$rate" 'var(--rrf)' "...and rises fast"
  assert_not_contains "$rate" 'var(--rs)' "and has no steady part, so the colours that meet are the fast ones"
}

test_no_theme_rule_fills_a_line() {
  mkdir -p "$BASE/log"; plug LOG_ENABLED=1 -- --report 7 >/dev/null
  local res; res=$(python3 - "$BASE/report/report-7d.html" <<'PY'
import re, sys
css = open(sys.argv[1]).read().split("<style>")[1].split("</style>")[0]
bad = [m for m in re.findall(r"([^{}]+)\{([^{}]*)\}", css) if "[stroke=" in m[0] and "fill:" in m[1]]
print("a stroke rule that sets a fill:", bad if bad else "none")
PY
)
  assert_eq "$res" "a stroke rule that sets a fill: none" "no theme rule that targets a stroke sets a fill (it would fill a line drawn with fill=none: a green area under a meal curve)"
}

test_translations_and_words_cannot_inject_markup_into_the_report() {
  have_python || { skip "markup (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local now k html page n; now=$(date +%s)
  { echo "epoch,date,time,event"; echo "$((now - 20 * 86400)),x,x,sensor_start"; echo "$((now - 6 * 86400)),x,x,sensor_start"; } > "$BASE/log/events.csv"
  # a translation file in which EVERY text is markup (a third-party language file is untrusted)
  cp "$ROOT/i18n/pl.lang" "$BASE/i18n/pl.lang"
  for k in $(sed -n 's/^\(T_[A-Z0-9_]*\)=.*/\1/p' "$ROOT/i18n/en.lang"); do printf '%s="<img src=x onerror=alert(1)>"\n' "$k" >> "$BASE/i18n/pl.lang"; done
  for page in 14 60 30; do
    plug LOG_ENABLED=1 LANG_CODE=pl NOW_FIX=$now GLUCOSE_UNIT=mmol -- --report $page >/dev/null
    n=$(grep -c '<img' "$BASE/report/report-${page}d.html")
    assert_eq "$n" "0" "the ${page} day report has no raw markup from a translation file"
  done
  # words of the user's own: a meal word and a note
  for k in 1 2 3; do python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" "$(date -r $((now - k * 86400)) +%Y-%m-%d)" 120; done   # a steady curve round the notes, so every note has its readings
  { echo "epoch,date,time,note"; for k in 1 2 3; do echo "$((now - k * 86400 + 20)),x,x,<b>x</b> soup $k <script>y</script>"; done; } > "$BASE/log/notes.csv"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS='<b>x</b>' -- --report 14 >/dev/null; cat "$BASE/report/report-14d.html")
  assert_not_contains "$html" "<b>x</b>" "a meal word with markup is escaped"
  assert_not_contains "$html" "<script>y" "and so is a note"
  assert_contains "$html" "&lt;b&gt;x&lt;/b&gt; (3)" "and shows as text in the meal chart"
}

test_time_in_ranges_by_hour_is_a_smooth_area() {
  have_python || { skip "hourly chart (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" now html chart; now=$(ep_of '2026-11-15 00:30')
  python3 "$g" "$BASE/log" 2026-11-14 100 dip
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  chart=$(sed -n '/<h2>Time in ranges by hour of the day<\/h2>/,/<\/svg>/p' <<<"$html")
  assert_contains "$html" "very low (below 54 mg/dL) at the bottom, then low (below 70), in range (70-180), high and very high (above 250) at the top." "a note under the chart explains the stacked shares and the limits"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "na dole bardzo niskie (poniżej 54 mg/dL)" "and it is translated"
  assert_not_contains "$chart" '<filter' "the boundaries between the colours are sharp: there is no blur..."
  assert_not_contains "$chart" 'clipPath' "...so nothing needs to be clipped to the plot"
  assert_eq "$(grep -c '<path d=' <<<"$chart")" "2" "one area per range that has readings (in range and low; 55 mg/dL is not very low) for the one run of hours"
  assert_contains "$chart" 'fill="#2e9b4a"/>' "the in-range area is green"
  assert_contains "$chart" 'fill="#e5322d"/>' "the low one red"
  assert_not_contains "$chart" 'fill="#f0a020"' "and there is no high area for a day with no highs"
  assert_eq "$(grep -c '<title>' <<<"$chart")" "24" "the numbers of each of the 24 hours are in tooltips"
  assert_contains "$chart" '<title>03:00: 58% below, 42% in range, 0% above (12)</title>' "03:00: 7 of 12 readings are 55 mg/dL: the shares are those of the hour, not of the curve"
}

test_heat_map_cells_are_sharp() {
  have_python || { skip "heat map (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" now html map; now=$(ep_of '2026-11-16 00:30')
  python3 "$g" "$BASE/log" 2026-11-14 100; python3 "$g" "$BASE/log" 2026-11-15 200
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  map=$(sed -n '/<h2>Heat map: every hour of every day<\/h2>/,/<\/svg>/p' <<<"$html")
  assert_not_contains "$map" '<filter' "the cells are sharp: no blur"
  assert_not_contains "$map" 'clip-path' "and nothing is clipped"
  assert_eq "$(grep -c 'fill="#8fd19e"' <<<"$map")" "25" "two days: one coloured cell per hour of the first day (mean 100 mg/dL), and the swatch of the legend..."
  assert_eq "$(grep -c 'fill="#f0a020"' <<<"$map")" "25" "...and of the second (200 mg/dL)"
  assert_eq "$(grep -c '<title>' <<<"$map")" "48" "every hour has its tooltip (two days of 24 hours)"
  assert_contains "$map" '<title>2026-11-15 13:00: 200 mg/dL, 12</title>' "with the mean and the number of readings"
  assert_contains "$map" 'x="62.0" y="16.0" width="27.1" height="14.0"' "the cells lie exactly on the grid"
}

test_the_analysis_finds_repeating_patterns() {
  have_python || { skip "patterns (python3 not available)"; return; }
  local now a; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null
  a=$(sed -e 's/<[^>]*>/ /g' "$BASE/report/report-7d.html" | tr -s ' \n' ' ' | sed -e 's/.*Analysis and gentle suggestions//')
  assert_contains "$a" "Around 16:00 the average was above the high limit on 7 of 7 days." "the hour that is high every day"
  assert_contains "$a" "Around 03:00 the average was below the low limit on 7 of 7 days." "the hour that is low every day"
  assert_contains "$a" '7 of 7 low episodes came within 3 hours after a note starting with “snack”.' "the note before the lows"
  assert_contains "$a" 'After notes starting with “pizza” (7 times) the glucose rose on average by 80 mg/dL within 3 hours.' "the note followed by a rise"
  assert_not_contains "$a" '“snack” (7 times) the glucose rose' "a note without a rise is not reported as one"
  a=$(sed -e 's/<[^>]*>/ /g' "$BASE/report/report-7d.html" | tr -s ' \n' ' ' | sed -e 's/.*Analysis and gentle suggestions//')
  plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null
  assert_contains "$(cat "$BASE/report/report-7d.html")" "Około 16:00 średnia była powyżej górnego progu w 7 z 7 dni." "Polish"
}

test_the_report_shows_your_own_goal() {
  have_python || { skip "goal (python3 not available)"; return; }
  local now html; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '<div class="goalbar"><i class="met" style="width:100%"></i></div>' "the default goal of 70% is reached by this data (the bar is full)"
  assert_contains "$html" "Your goal: 70% in range. Reached (92%)." "with the share in range"
  assert_not_contains "$html" "Your own goal for the time in range" "and no extra line in the analysis while the goal is the consensus one"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now TIR_TARGET=95 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Your goal: 95% in range. 3 points to go (92%)." "a higher goal: points to go"
  assert_contains "$html" '<i class="todo" style="width:96%">' "the bar is partly filled"
  assert_contains "$html" "Your own goal for the time in range is 95%: you are at 92%, 3 points short." "and the analysis says so"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now TIR_TARGET=0 -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_not_contains "$html" 'class="goal"' "0 switches the goal off"
}

test_save_as_pdf() {
  local now; now=$(date +%s)
  python3 "$ROOT/tests/oracle/gen_day.py" "$BASE/log" "$(date -r $((now - 86400)) +%Y-%m-%d)" 120 2>/dev/null || mkdir -p "$BASE/log"
  local out; out=$(plug LOG_ENABLED=1 NOW_FIX=$now PDF_BROWSER="$SB/bin/fakechrome" -- --pdf 7)
  assert_contains "$out" "report-7d.pdf" "the path of the PDF is printed"
  assert_file "$BASE/report/report-7d.pdf" "the PDF is written"
  assert_eq "$(stat -f %Lp "$BASE/report/report-7d.pdf")" "600" "and it is private"
  assert_contains "$(cat "$SB/chrome.log")" "--headless=new" "the browser runs without a window..."
  assert_contains "$(cat "$SB/chrome.log")" "--print-to-pdf=$BASE/report/report-7d.pdf file://$BASE/report/report-7d.html" "...and prints the report"
  assert_contains "$(cat "$SB/chrome.log")" "--user-data-dir=" "with a profile of its own, so a running browser does not take the job over"
  assert_contains "$(cat "$SB/open.log")" "open -R $BASE/report/report-7d.pdf" "the file is revealed in Finder"
  assert_not_contains "$(cat "$SB/open.log")" "report-7d.html" "the HTML report is not opened"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now PDF_BROWSER=/nonexistent/browser -- --pdf 7; echo "rc=$?")
  assert_not_contains "$(cat "$SB/chrome.log")" "nonexistent" "a browser that is not there is not run"
  assert_file "$BASE/report/report-7d.html" "without a browser the HTML report stays"
  assert_not_contains "$(plug LOG_ENABLED=0 -- --pdf 7 2>&1)" "report-7d.pdf" "no log, no PDF"
}

test_one_page_for_a_visit() {
  have_python || { skip "visit (python3 not available)"; return; }
  local now html; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  plug LOG_ENABLED=1 NOW_FIX=$now PDF_BROWSER="$SB/bin/fakechrome" -- --visit 7 >/dev/null
  html=$(cat "$BASE/report/visit-7d.html")
  assert_file "$BASE/report/visit-7d.pdf" "the PDF of the short report is written"
  assert_no_file "$BASE/report/report-7d.html" "and the full report is not touched"
  assert_contains "$html" "<h2>Summary</h2>" "the summary stays"
  assert_contains "$html" "<h2>Time in ranges</h2>" "the time in ranges stays"
  assert_contains "$html" "<h2>Against the consensus targets</h2>" "the targets stay"
  assert_contains "$html" "<h2>Daily profile</h2>" "the daily profile stays"
  assert_contains "$html" "<h2>Low episodes (below 70 mg/dL)</h2>" "the low episodes stay"
  assert_not_contains "$html" "<h2>Heat map" "the heat map goes"
  assert_not_contains "$html" "<h2>Notes</h2>" "the notes go"
  assert_not_contains "$html" "Analysis and gentle suggestions" "and so does the analysis"
  assert_contains "$html" "not a medical device or medical advice" "the disclaimer stays"
  assert_contains "$html" "@page{size:A4" "with a tight A4 print layout"
  assert_contains "$html" "</body></html>" "and the page is closed"
}

test_report_ends_with_a_footer_about_the_plugin() {
  have_python || { skip "footer (python3 not available)"; return; }
  local now html ver code; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  ver=$(sed -n 's/^# <xbar.version>v\(.*\)<\/xbar.version>/\1/p' "$PLUGIN")
  code=$(sed -n 's/^# <xbar.codename>\(.*\)<\/xbar.codename>/\1/p' "$PLUGIN")
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "Report made by Continuous Glucose Monitoring v$ver "'“'"$code"'”'", author Grzegorz Danecki" "the name, the version, the codename and the author, from the header of the script"
  assert_contains "$html" '<a href="https://github.com/gdanecki/cgm-librelinkup-swiftbar">https://github.com/gdanecki/cgm-librelinkup-swiftbar</a>' "and the link to the project"
  assert_eq "$(tail -n 2 "$BASE/report/report-7d.html" | head -n 1 | cut -c1-30)" '<p class="muted footer">Report' "the footer is the last thing on the page"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Raport wygenerowany przez Continuous Glucose Monitoring v$ver" "Polish"
  plug LOG_ENABLED=1 NOW_FIX=$now PDF_BROWSER="$SB/bin/fakechrome" -- --visit 7 >/dev/null
  assert_contains "$(cat "$BASE/report/visit-7d.html")" "Report made by Continuous Glucose Monitoring" "the one-page report has it too"
  sed -e 's/^# <xbar.codename>.*$//' -e 's/^# <xbar.abouturl>.*$//' "$SB/plugin.sh" > "$SB/plugin2.sh"; chmod +x "$SB/plugin2.sh"
  html=$(env -i HOME="$H" PATH="$SB/bin:$ORIG_PATH" SB="$SB" LLU_EMAIL=x@y.z LANG_CODE=en ACCOUNT_TARGETS=0 LOG_ENABLED=1 CGM_REPORT_NO_OPEN=1 NOW_FIX=$now LLU_CONFIG="$SB/none" /bin/bash "$SB/plugin2.sh" --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "author Grzegorz Danecki</p>" "without a codename or an address in the header the footer simply has none"
}

test_leftover_temporary_files_are_removed() {
  have_python || { skip "tmp (python3 not available)"; return; }
  local now; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  mkdir -p "$BASE/report/archive" "$BASE/export"
  : > "$BASE/report/report-7d.html.tmp.111"; : > "$BASE/report/archive/x.html.tmp.222"; : > "$BASE/export/glucose-30d.csv.tmp.333"; : > "$BASE/report/report-9d.html.tmp.444"
  touch -t 202001010000 "$BASE/report/report-7d.html.tmp.111" "$BASE/report/archive/x.html.tmp.222" "$BASE/export/glucose-30d.csv.tmp.333"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null
  assert_no_file "$BASE/report/report-7d.html.tmp.111" "an old temporary report file is removed"
  assert_no_file "$BASE/report/archive/x.html.tmp.222" "also in the archive"
  assert_no_file "$BASE/export/glucose-30d.csv.tmp.333" "and in the export folder"
  assert_file "$BASE/report/report-9d.html.tmp.444" "a recent one may belong to a report that is being made, so it stays"
  touch -t 202001010000 "$BASE/export/glucose-30d.csv.tmp.555" 2>/dev/null || : > "$BASE/export/glucose-30d.csv.tmp.555"; touch -t 202001010000 "$BASE/export/glucose-30d.csv.tmp.555"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --export 7 >/dev/null
  assert_no_file "$BASE/export/glucose-30d.csv.tmp.555" "an export cleans up as well"
}

test_pdf_without_readings_says_so() {
  local out rc
  out=$(plug LOG_ENABLED=1 PDF_BROWSER="$SB/bin/fakechrome" -- --pdf 7 2>&1); rc=$?
  assert_eq "$rc" "1" "no log folder: the command fails"
  assert_contains "$out" "the log folder does not exist" "and says why"
  mkdir -p "$BASE/log"
  out=$(plug LOG_ENABLED=1 PDF_BROWSER="$SB/bin/fakechrome" -- --visit 7 2>&1); rc=$?
  assert_eq "$rc" "1" "an empty log: the command fails"
  assert_contains "$out" "There is nothing to put in a PDF" "and says so"
  assert_no_file "$BASE/report/visit-7d.pdf" "no PDF of an empty page"
  assert_no_file "$SB/chrome.log" "the browser is not even started"
  assert_contains "$(settle; cat "$SB/alerts.log" 2>/dev/null)" "nothing to put in a PDF" "a notification tells the same, since the menu runs without a window"
}

test_the_weekly_notification_carries_the_numbers() {
  have_python || { skip "weekly summary (python3 not available)"; return; }
  local g="$ROOT/tests/oracle/gen_day.py" a="$BASE/report/archive" now d
  for d in 07 08 09 10 11 12 13; do python3 "$g" "$BASE/log" 2026-12-$d 120; done
  for d in 14 15 16 18 19 20; do python3 "$g" "$BASE/log" 2026-12-$d 120; done
  python3 "$g" "$BASE/log" 2026-12-17 250 dip
  now=$(ep_of '2026-12-20 23:30')
  plug LOG_ENABLED=1 REPORT_AUTO=1 NOW_FIX=$now >/dev/null
  wait_for "$a/report-2026-W51.html" 20; sleep 1
  assert_match "$(cat "$SB/alerts.log")" 'notification Glucose report \| Week 2026-W51: time in range [0-9]+% \(-[0-9]+ points against the week before\), 1 low episodes, mean [0-9]+ mg/dL\. The report is ready' "the notification gives the time in range, the change, the low episodes and the mean"
  assert_no_file "$C/report.summary" "the helper file is removed"
}

test_ticks_for_notes_under_the_daily_profile() {
  have_python || { skip "marks (python3 not available)"; return; }
  local now html t; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now MEAL_WORDS=zzz -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_not_contains "$html" 'stroke-opacity="0.6"><title>' "notes that are not meals or activity get no ticks"
  assert_contains "$html" '<svg viewBox="0 0 720 300"' "and the chart keeps its size"
  t=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:00" +%s)
  { echo "epoch,date,time,note"
    echo "$(( t - 86400 * 2 + 12 * 3600 + 1800 )),$(date -r $(( t - 86400 * 2 )) +%Y-%m-%d),12:30,lunch"
    echo "$(( t - 86400 * 3 + 7 * 3600 )),$(date -r $(( t - 86400 * 3 )) +%Y-%m-%d),07:00,Walk 20 min"
    echo "$(( t - 86400 * 3 + 7 * 3600 + 3600 )),$(date -r $(( t - 86400 * 3 )) +%Y-%m-%d),08:00,breakfast and insulin 4"
  } > "$BASE/log/notes.csv"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '<svg viewBox="0 0 720 336"' "the chart is taller when there are ticks"
  assert_eq "$(grep -c 'stroke="#d35400" stroke-width="3" stroke-opacity="0.6"' <<<"$html")" "2" "two meals (lunch, breakfast)"
  assert_eq "$(grep -c 'stroke="#0b6fa4" stroke-width="3" stroke-opacity="0.6"' <<<"$html")" "1" "one activity"
  assert_eq "$(grep -c 'stroke="#8e44ad" stroke-width="3" stroke-opacity="0.6"' <<<"$html")" "0" "and no row for doses"
  assert_contains "$html" 'x1="390.7" y1="298"' "lunch at 12:30 sits a little after the middle of the day"
  assert_contains "$html" '<title>'"$(date -r $(( t - 86400 * 2 )) +%Y-%m-%d)"' 12:30 lunch</title>' "with its text as a tooltip"
  assert_contains "$html" '>meals</text>' "the legend names the rows..."
  assert_contains "$html" '>activity</text>' "...that have ticks"
  assert_not_contains "$html" '>doses</text>' "nothing about doses"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" '>posiłki</text>' "Polish"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now ACTIVITY_WORDS= -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_not_contains "$html" '>activity</text>' "an empty word list switches a row off"
}

test_the_hardest_day_of_the_week() {
  have_python || { skip "weekdays (python3 not available)"; return; }
  local now a; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_weekdays.py" "$BASE/log" "$now"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 28 >/dev/null
  a=$(sed -e 's/<[^>]*>/ /g' "$BASE/report/report-28d.html" | tr -s ' \n' ' ' | sed -e 's/.*Analysis and gentle suggestions//')
  assert_contains "$a" "Sat is your hardest day of the week: time in range 0%, against 100% on Sun, the best (over at least 4 of each)." "Saturdays are the hard ones"
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$now"
  plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null
  assert_not_contains "$(sed -e 's/<[^>]*>/ /g' "$BASE/report/report-7d.html")" "is your hardest day of the week" "with less than three of each weekday no day is named..."
  assert_contains "$(sed -e 's/<[^>]*>/ /g' "$BASE/report/report-7d.html")" "The hardest day of the week appears when at least five weekdays have three days of readings each, so a period of about three weeks or more." "...and the report says why"
  assert_not_contains "$(sed -e 's/<[^>]*>/ /g' "$BASE/report/report-28d.html")" "The hardest day of the week appears when" "(the 28-day report found its day, no hint)"
}

test_the_first_24_hours_of_sensors_side_by_side() {
  have_python || { skip "sensors (python3 not available)"; return; }
  local now html; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_sensors.py" "$BASE/log" "$now"
  html=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
  assert_contains "$html" "The first 24 hours of each sensor (mg/dL)" "the chart has its heading"
  assert_eq "$(grep -c '<path d="M' <<<"$(sed -n '/The first 24 hours of each sensor/,/<\/svg>/p' <<<"$html")")" "3" "one line per sensor"
  assert_contains "$html" "<title>$(date -v-6d +%Y-%m-%d)</title>" "named by the day it was started"
  assert_contains "$html" '>0 h</text>' "with an axis in hours"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "Pierwsze 24 godziny każdego sensora" "Polish"
  rm -f "$BASE/log/events.csv"; printf 'epoch,date,time,event\n%s,%s,00:00,sensor_start\n' "$(date -j -f '%Y-%m-%d %H:%M' "$(date -v-6d +%Y-%m-%d) 00:00" +%s)" "$(date -v-6d +%Y-%m-%d)" > "$BASE/log/events.csv"
  assert_not_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")" "The first 24 hours of each sensor" "one sensor is nothing to compare"
}

test_sensor_change_report() {
  have_python || { skip "sensor change report (python3 not available)"; return; }
  local now html f out rc; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_sensors.py" "$BASE/log" "$now"
  f="$BASE/report/sensor-change-$(date -v-2d +%Y-%m-%d).html"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --sensor-report); rc=$?
  assert_eq "$rc" "0" "the report is made"
  assert_contains "$out" "$f" "and its path printed"
  html=$(cat "$f")
  assert_contains "$html" "<h1>Sensor change report</h1>" "the title"
  assert_contains "$html" "The first 48 hours of the sensor started $(date -v-2d +%Y-%m-%d) 00:00, next to the same hours of the sensor before it (started $(date -v-4d +%Y-%m-%d) 00:00)." "the two sensors and the hours compared (the current one is 2 days old)"
  assert_contains "$html" "The current sensor is not yet 3 days old, so only its first 48 hours are compared." "and that it is not the whole 3 days"
  assert_contains "$html" "<tr><td>Mean glucose (mg/dL)</td><td>200</td><td>300</td><td>+100</td></tr>" "the means of the two (200 and 300 in this log)"
  assert_contains "$html" "<tr><td>Readings</td><td>576</td><td>576</td><td>0</td></tr>" "576 readings each (every 5 minutes for 48 hours)"
  assert_contains "$html" "<tr><td>Data coverage</td><td>100%</td><td>100%</td><td>0</td></tr>" "full coverage"
  assert_contains "$html" "<tr><td>Time in range</td><td>0%</td><td>0%</td><td>0</td></tr>" "none in range"
  assert_contains "$html" "<tr><td>Time above range</td><td>100%</td><td>100%</td><td>0</td></tr>" "all above"
  assert_eq "$(grep -c 'stroke="#0b6fa4" stroke-width="2"' <<<"$html")" "2" "the previous sensor: a line and its legend"
  assert_eq "$(grep -c 'stroke="#d35400" stroke-width="2"' <<<"$html")" "2" "the current one too"
  assert_contains "$html" "$(date -v-2d +%Y-%m-%d) (now)" "the legend names the sensors by the day they were started"
  assert_contains "$html" '>24 h</text>' "with an axis in hours"
  assert_contains "$html" "Report made by Continuous Glucose Monitoring" "and the footer of the reports"
  assert_not_contains "$html" "<script" "no script"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl -- --sensor-report >/dev/null; cat "$f")" "<h1>Raport po zmianie sensora</h1>" "Polish"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now GLUCOSE_UNIT=mmol -- --sensor-report >/dev/null; cat "$f")" ">mmol/L</text>" "in mmol/L"
  rm -f "$BASE/log/events.csv"; printf 'epoch,date,time,event\n%s,x,x,sensor_start\n' "$(date -v-2d +%s)" > "$BASE/log/events.csv"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --sensor-report 2>&1); rc=$?
  assert_eq "$rc" "1" "with the start of one sensor only there is nothing to compare"
  assert_contains "$out" "needs the starts of two sensors" "and it says so"
  printf '%s,x,x,sensor_start\n' "$(date -v-4d +%s)" >> "$BASE/log/events.csv"
  printf '%s,x,x,sensor_start\n' "$(( now - 3 * 3600 ))" >> "$BASE/log/events.csv"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now -- --sensor-report 2>&1); rc=$?
  assert_eq "$rc" "1" "a sensor that is three hours old is too young"
  assert_contains "$out" "less than 6 hours old" "and it says so"
}

test_sensor_change_report_menu_and_automatic_report() {
  have_python || { skip "sensor change report menu (python3 not available)"; return; }
  local now out; now=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)
  python3 "$ROOT/tests/oracle/gen_sensors.py" "$BASE/log" "$now"
  out=$(plug LOG_ENABLED=1 NOW_FIX=$now)
  assert_contains "$out" "----Sensor change report | shell=" "Reports -> More… has the sensor change report once two sensors are known"
  assert_contains "$out" "param1=--sensor-report terminal=false" "which runs --sensor-report"
  assert_contains "$out" "--□ Report after a sensor change | shell=" "and Settings has its check box, empty while the automatic report is off (the default)"
  assert_contains "$out" "param1=--toggle param2=SENSOR_REPORT_ON terminal=false refresh=true" "a click toggles it"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now SENSOR_REPORT_ON=1)" "--■ Report after a sensor change" "filled while it is on"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now LANG_CODE=pl)" "----Raport po zmianie sensora | shell=" "Polish"
  rm -f "$BASE/log/events.csv"
  assert_not_contains "$(plug LOG_ENABLED=1 NOW_FIX=$now)" "----Sensor change report" "without two known sensors the entry is not offered"
  python3 "$ROOT/tests/oracle/gen_sensors.py" "$BASE/log" "$now"
  # the automatic report: 72 hours after the start of the newest sensor (here: 1 hour more than that)
  local cs=$(( now - 73 * 3600 )); : > "$SB/x"
  { echo "epoch,date,time,event"; echo "$(( cs - 5 * 86400 )),x,x,sensor_start"; echo "$cs,x,x,sensor_start"; } > "$BASE/log/events.csv"
  plug LOG_ENABLED=1 NOW_FIX=$now >/dev/null; sleep 1
  assert_no_file "$BASE/report/archive/sensor-$(date -r "$cs" +%Y-%m-%d).html" "off by default: nothing is made"
  rm -f "$C/sensor.check"; plug LOG_ENABLED=1 NOW_FIX=$now SENSOR_REPORT_ON=1 >/dev/null
  wait_for "$BASE/report/archive/sensor-$(date -r "$cs" +%Y-%m-%d).html" 20
  assert_file "$BASE/report/archive/sensor-$(date -r "$cs" +%Y-%m-%d).html" "72 hours after the start the report is saved in the archive"
  sleep 1; assert_contains "$(cat "$SB/alerts.log" 2>/dev/null)" "notification Glucose report | The report of the first days of the sensor started $(date -r "$cs" +%Y-%m-%d) is ready" "and a notification says so"
  assert_eq "$(cat "$C/sensor.report")" "$cs" "the sensor it was made for is remembered"
  : > "$SB/alerts.log"; rm -f "$C/sensor.check"; plug LOG_ENABLED=1 NOW_FIX=$((now + 3600)) SENSOR_REPORT_ON=1 >/dev/null; sleep 1
  assert_not_contains "$(cat "$SB/alerts.log" 2>/dev/null)" "first days of the sensor" "once per sensor"
  rm -rf "$BASE/report/archive" "$C/sensor.report" "$C/sensor.check"
  { echo "epoch,date,time,event"; echo "$(( cs - 5 * 86400 )),x,x,sensor_start"; echo "$(( now - 50 * 3600 )),x,x,sensor_start"; } > "$BASE/log/events.csv"
  plug LOG_ENABLED=1 NOW_FIX=$now SENSOR_REPORT_ON=1 >/dev/null; sleep 1
  assert_no_file "$C/sensor.report" "a sensor that is only 50 hours old has no report yet"
}

test_the_report_is_brown() {
  have_python || { skip "palette (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_habit.py" "$BASE/log" "$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 00:30" +%s)"
  plug LOG_ENABLED=1 -- --report 7 >/dev/null
  local css pal var hex r g b
  css=$(cat "$BASE/report/report-7d.html")
  for pal in ':root{' 'html\[data-theme=dark\]{color-scheme:dark;'; do
    for var in bg fg fg2 muted border rowline th cardb plot grid axis zero nodata line line2; do
      hex=$(grep -o "${pal}[^}]*" <<<"$css" | head -1 | grep -o -- "--$var:#[0-9a-f]\{6\}" | head -1 | sed 's/.*#//')
      r=$((16#${hex:0:2})); g=$((16#${hex:2:2})); b=$((16#${hex:4:2}))
      assert_eq "$(( r >= g && g >= b && r - b >= 10 ? 1 : 0 ))" "1" "--$var of the ${pal%%\{*} palette is brown (#$hex: red >= green >= blue, red clearly above blue)"
    done
  done
  assert_contains "$css" "--in:#2e9b4a" "while the colours that mean something (in range, low, high) stay green, red and amber"
  assert_contains "$css" "--low:#e5322d" "red for low"
  assert_contains "$css" "--high:#f0a020" "amber for high"
}

run_tests
finish
