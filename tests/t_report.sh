#!/bin/bash
# The HTML report and the CSV export. The report is verified against numbers recomputed independently in Python.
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

run_tests
finish
