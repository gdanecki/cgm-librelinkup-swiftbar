#!/bin/bash
# The CSV log: rows, the trend column, upgrading old files, de-duplication, gap filling from the server history.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T0=$(( $(date +%s) - 7200 ))
rows() { cat "$BASE"/log/*.log 2>/dev/null | grep -vc '^date'; }
allrows() { cat "$BASE"/log/*.log 2>/dev/null | grep -v '^date'; }
headers() { cat "$BASE"/log/*.log 2>/dev/null | grep -c '^date'; }
graph_calls() { grep -c '/graph' "$SB/curl.log" 2>/dev/null || true; }

test_a_row_is_logged_with_the_trend() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_VAL=133 FK_TREND=2 NOW_FIX=$T0 >/dev/null
  local f; f=$(ls "$BASE"/log/*.log)
  assert_match "$(basename "$f")" '^[0-9]{2}-[0-9]{2}-[0-9]{4}\.log$' "file name is dd-mm-yyyy.log"
  assert_eq "$(head -1 "$f")" "date,time,value_mg_dl,trend,epoch" "header with the trend and epoch columns"
  assert_eq "$(sed -n 2p "$f")" "$(date -r $((T0 - 5)) '+%Y-%m-%d,%H:%M'),133,2,$((T0 - 5))" "date, local time, value, trend code and UTC epoch"
  assert_eq "$(stat -f %Lp "$f")" "600" "the file is private"
  assert_eq "$(stat -f %Lp "$BASE/log")" "700" "and so is the folder"
}

test_unknown_trend_leaves_the_field_empty() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_TREND=9 NOW_FIX=$T0 >/dev/null
  assert_match "$(allrows)" ',120,,[0-9]{10}$' "trend column empty, epoch present"
}

test_the_same_reading_is_logged_once() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 >/dev/null
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 >/dev/null
  assert_eq "$(rows)" "1" "same epoch twice, one row"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$((T0 + 60)) >/dev/null
  assert_eq "$(rows)" "2" "a new reading adds a row"
  assert_eq "$(find "$C" -maxdepth 1 -name 'logged.*' | wc -l | tr -d ' ')" "1" "only the latest claim file is kept"
}

test_parallel_runs_write_one_row() {
  for _ in 1 2 3 4 5 6 7 8; do plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 >/dev/null & done
  wait
  assert_eq "$(rows)" "1" "eight simultaneous refreshes, one row"
  assert_eq "$(headers)" "1" "and one header"
}

test_old_files_are_upgraded() {
  mkdir -p "$BASE/log"
  local f d; f="$BASE/log/$(date -r $((T0 - 5)) +%d-%m-%Y).log"; d=$(date -r $((T0 - 5)) +%Y-%m-%d)
  printf 'date,time,value_mg_dl\n%s,01:00,111\n%s,01:01,112\n' "$d" "$d" > "$f"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_VAL=130 FK_TREND=2 NOW_FIX=$T0 >/dev/null
  assert_eq "$(head -1 "$f")" "date,time,value_mg_dl,trend,epoch" "a 3-column file gets the trend and epoch columns"
  assert_eq "$(sed -n 2,3p "$f" | tr '\n' ' ')" "$d,01:00,111,, $d,01:01,112,, " "old rows get empty trend and epoch"
  assert_match "$(tail -1 "$f")" ',130,2,[0-9]{10}$' "the new row has both"
  assert_eq "$(headers)" "1" "still one header"
}

test_four_column_files_are_upgraded_too() {
  mkdir -p "$BASE/log"
  local f d; f="$BASE/log/$(date -r $((T0 - 5)) +%d-%m-%Y).log"; d=$(date -r $((T0 - 5)) +%Y-%m-%d)
  printf 'date,time,value_mg_dl,trend\n%s,01:00,111,3\n' "$d" > "$f"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_VAL=130 FK_TREND=2 NOW_FIX=$T0 >/dev/null
  assert_eq "$(head -1 "$f")" "date,time,value_mg_dl,trend,epoch" "a 4-column file gets the epoch column"
  assert_eq "$(sed -n 2p "$f")" "$d,01:00,111,3," "its row gets an empty epoch"
  assert_match "$(tail -1 "$f")" ',130,2,[0-9]{10}$' "the new row has the epoch"
}

test_logging_off_creates_nothing() {
  plug LOG_ENABLED=0 >/dev/null
  assert_no_file "$BASE/log" "no log folder"
}

test_custom_log_directory() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 LOG_DIR="$SB/mylogs" NOW_FIX=$T0 >/dev/null
  assert_eq "$(ls "$SB/mylogs" | wc -l | tr -d ' ')" "1" "LOG_DIR is honoured"
  assert_no_file "$BASE/log" "and the default folder stays untouched"
}

test_gap_filling_on_the_first_run() {
  local noon; noon=$(date -j -f '%Y-%m-%d %H:%M:%S' "$(date -r $T0 +%Y-%m-%d) 12:00:00" +%s)     # at noon the 135 minutes of history stay in one day, whenever the test is run
  plug LOG_ENABLED=1 NOW_FIX=$noon >/dev/null
  assert_eq "$(rows)" "10" "nine points from the server history plus the current reading"
  assert_eq "$(graph_calls)" "1" "the history was requested once"
  assert_eq "$(headers)" "1" "one header"
  local times; times=$(allrows | cut -d, -f1,2)
  assert_eq "$times" "$(printf '%s\n' "$times" | sort)" "rows are in time order"
  assert_match "$(allrows | head -1)" ',[0-9]+,,[0-9]{10}$' "points from the history have an empty trend and an epoch"
  assert_match "$(allrows | tail -1)" ',120,3,[0-9]{10}$' "the current reading comes last, with its trend"
  assert_eq "$(allrows | head -1 | cut -d, -f1,2)" "$(date -r $((noon - 135 * 60 + 5)) '+%Y-%m-%d,%H:%M')" "the first point is 135 minutes back, in local time"
}

test_gap_filling_after_a_pause() {
  plug LOG_ENABLED=1 FK_GRAPH_MINUTES="40 25" NOW_FIX=$T0 >/dev/null
  assert_eq "$(rows)" "3" "empty log: both points and the reading"
  : > "$SB/curl.log"
  plug LOG_ENABLED=1 NOW_FIX=$((T0 + 60)) >/dev/null
  assert_eq "$(graph_calls)" "0" "one minute later: no history request"
  plug LOG_ENABLED=1 FK_GRAPH_MINUTES="45 30 15" NOW_FIX=$((T0 + 3600)) >/dev/null
  assert_eq "$(graph_calls)" "1" "an hour later (a gap): history requested"
  assert_eq "$(rows)" "8" "the three missing points and the current reading were added (4 rows before)"
}

test_no_gap_filling_when_logs_exist_without_a_marker() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 >/dev/null
  rm -f "$C/logged" "$C"/logged.*
  : > "$SB/curl.log"
  plug LOG_ENABLED=1 NOW_FIX=$((T0 + 7200)) >/dev/null
  assert_eq "$(graph_calls)" "0" "never guess: existing logs and no marker means no history"
}

test_gap_filling_can_be_switched_off() {
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 >/dev/null
  assert_eq "$(graph_calls)" "0" "LOG_BACKFILL_MIN=0"
  assert_eq "$(rows)" "1" "only the reading itself"
}

# --- sensor changes are remembered next to the logs --------------------------------------------------
test_sensor_changes_are_recorded() {
  local f="$BASE/log/events.csv"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 FK_SENSOR_AGE_MIN=100 >/dev/null
  assert_eq "$(head -1 "$f")" "epoch,date,time,event" "events.csv has a header"
  assert_eq "$(sed -n 2p "$f")" "$((T0 - 6000)),$(date -r $((T0 - 6000)) '+%Y-%m-%d,%H:%M'),sensor_start" "the first sensor, at its own activation time"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$((T0 + 60)) FK_SENSOR_AGE_MIN=101 >/dev/null
  assert_eq "$(grep -c sensor_start "$f")" "1" "the same sensor is not recorded twice"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$((T0 + 3600)) FK_SENSOR_AGE_MIN=30 >/dev/null
  assert_eq "$(grep -c sensor_start "$f")" "2" "a new sensor adds a line"
  assert_eq "$(tail -1 "$f" | cut -d, -f1)" "$((T0 + 3600 - 1800))" "…with its activation time"
  assert_not_contains "$(ls "$BASE/log")" "events.csv.tmp" "no leftovers"
  assert_eq "$(find "$BASE/log" -name '*.log' | wc -l | tr -d ' ')" "1" "the events file is not mistaken for a day log"
}

# an upgrade: cache/sensor already exists (from before events were recorded), so the active sensor has not "changed"
test_the_active_sensor_is_recorded_after_an_upgrade() {
  local f="$BASE/log/events.csv"
  echo "$((T0 - 6000)) 60" > "$C/sensor"                       # the old two-field cache file
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$T0 FK_SENSOR_AGE_MIN=100 >/dev/null
  assert_eq "$(grep -c sensor_start "$f")" "1" "the sensor that is already active is recorded"
  assert_eq "$(cat "$C/sensor")" "$((T0 - 6000)) 60 1" "and the cache remembers that it was recorded"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$((T0 + 60)) FK_SENSOR_AGE_MIN=101 >/dev/null
  assert_eq "$(grep -c sensor_start "$f")" "1" "and it is not recorded again"
}

test_a_sensor_noticed_while_logging_was_off_is_recorded_later() {
  local f="$BASE/log/events.csv"
  plug LOG_ENABLED=0 NOW_FIX=$T0 FK_SENSOR_AGE_MIN=100 >/dev/null
  assert_eq "$(cat "$C/sensor")" "$((T0 - 6000)) 60 0" "logging off: remembered as not recorded"
  assert_no_file "$f" "nothing written"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$((T0 + 60)) FK_SENSOR_AGE_MIN=101 >/dev/null
  assert_eq "$(grep -c sensor_start "$f")" "1" "logging switched on: the sensor is recorded at once"
  assert_eq "$(cat "$C/sensor")" "$((T0 - 6000)) 60 1" "and marked as recorded"
}

test_no_sensor_events_when_logging_is_off() {
  plug LOG_ENABLED=0 NOW_FIX=$T0 FK_SENSOR_AGE_MIN=100 >/dev/null
  assert_no_file "$BASE/log" "nothing is written"
}

run_tests
finish
