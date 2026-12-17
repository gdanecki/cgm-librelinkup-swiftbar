#!/bin/bash
# The HTML report and the CSV export. The report is verified against numbers recomputed independently in Python.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_report_matches_an_independent_calculation() {
  have_python || { skip "report oracle (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  plug LOG_ENABLED=1 -- --report 14 >/dev/null
  plug LOG_ENABLED=1 CGM_REPORT_NO_OPEN= -- --report 7 >/dev/null
  assert_contains "$(cat "$SB/open.log")" "open $BASE/report/report-7d.html" "the report is opened in the browser"
  assert_file "$BASE/report/report-14d.html" "the report is written"
  assert_eq "$(stat -f %Lp "$BASE/report/report-14d.html")" "600" "and it is private"
  local line
  python3 "$ROOT/tests/oracle/check_report.py" "$BASE/log" "$BASE/report/report-14d.html" 14 > "$SB/oracle.txt"; local rc=$?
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
  assert_eq "$(head -1 "$csv")" "date,time,glucose_mg_dl,trend" "header"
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
  assert_eq "$(head -1 "$csv")" "date,time,glucose_mg_dl,trend,glucose_mmol_l" "a mmol/L column when that is the unit"
  assert_match "$(sed -n 2p "$csv")" ',[0-9]+,[0-9]?,[0-9]+\.[0-9]$' "…with one decimal"
  assert_contains "$(plug LOG_ENABLED=1 -- --export abc)" "glucose-30d.csv" "text falls back to 30 days"
  assert_contains "$(plug LOG_ENABLED=0 -- --export 7 2>&1)" "Logging is off" "logging off: a clear message"
}

run_tests
finish
