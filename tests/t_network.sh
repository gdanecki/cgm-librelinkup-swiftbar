#!/bin/bash
# A bad connection over several refreshes: the plugin keeps showing the last reading, never signs in again for a network problem, never prints a shell
# error, and recovers by itself. (The single failures are in t_login.sh and t_basic.sh; here it is the sequences, the odd replies and the clock.)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T0=$(( $(date +%s) - 7200 ))
# at MINUTE [VAR=VALUE...]: one refresh at that minute; the output is kept in $OUT, what the script wrote to stderr in $ERR
at() {
  local m=$1; shift
  OUT=$(plug NOW_FIX=$((T0 + 60 * m)) MINUTE=$m FK_NO_RENDER=1 "$@" 2>"$SB/stderr.txt"); ERR=$(cat "$SB/stderr.txt")
}
alerts() { local n; n=$(grep -c "$1" "$SB/alerts.log" 2>/dev/null); echo "${n:-0}"; }
logins() { local n; n=$(grep -c '/llu/auth/login' "$SB/curl.log" 2>/dev/null); echo "${n:-0}"; }

test_the_last_reading_survives_a_bad_connection() {
  at 0 FK_VAL=131
  assert_eq "$(printf '%s\n' "$OUT" | sed -n 1p | cut -d' ' -f1)" "131" "a good refresh: the value in the title"
  local m
  for m in 1 2 3; do
    at $m FK_MODE=network
    assert_contains "$(printf '%s\n' "$OUT" | sed -n 1p)" "131" "minute $m, no connection: the last value is still in the title..."
    assert_contains "$OUT" "⚠️" "...with a warning"
    assert_eq "$ERR" "" "...and nothing on stderr"
  done
  assert_eq "$(logins)" "0" "three failed refreshes: not one sign-in (the token is fine, the network is not)"
  at 4 FK_VAL=127
  assert_eq "$(printf '%s\n' "$OUT" | sed -n 1p | cut -d' ' -f1)" "127" "the connection is back: the new value at once"
  assert_not_contains "$OUT" "⚠️" "no warning any more"
  assert_no_file "$C/lasterr" "and the record of the failure is gone"
}

test_every_other_request_failing() {
  local m shown=0
  for m in $(seq 0 9); do
    at $m FK_MODE=flaky FK_VAL=140
    [ "$(printf '%s\n' "$OUT" | sed -n 1p | cut -d' ' -f1)" = 140 ] && shown=$(( shown + 1 ))
    [ -z "$ERR" ] || fail "minute $m: stderr is not empty: $ERR"
  done
  assert_eq "$shown" "9" "ten refreshes, every other request lost: the value is in the title every time but the very first (nothing to show yet)"
  assert_eq "$(logins)" "0" "and no sign-in"
}

test_a_timeout_is_explained() {
  at 0 FK_VAL=118
  at 1 FK_MODE=timeout
  assert_contains "$(printf '%s\n' "$OUT" | sed -n 1p)" "118" "a timeout: the last reading..."
  assert_contains "$OUT" "param1=--show-error" "...a clickable error line..."
  plug -- --show-error >/dev/null
  assert_contains "$(cat "$SB/errdialog.log")" "No response from the server (timed out)" "...that says it timed out"
}

test_replies_that_are_not_what_the_server_sends() {
  at 0 FK_VAL=122
  local body
  for body in '<html><body>Please log in to the hotspot</body></html>' '' '{"data":' '[]' 'null' '{"data":{"x":1}}' '"just a string"'; do
    at 1 FK_MODE=200 FK_BODY="$body"
    assert_eq "$(printf '%s\n' "$OUT" | sed -n 1p | cut -d' ' -f1)" "122" "reply '${body:0:30}': the last reading stays in the title"
    assert_eq "$ERR" "" "...nothing on stderr"
  done
  assert_eq "$(logins)" "0" "none of them is a reason to sign in"
  at 2 FK_MODE=200 FK_BODY='{"status":0,"data":[{"patientId":"p","glucoseMeasurement":{"ValueInMgPerDl":"abc","TrendArrow":3}}]}'
  assert_contains "$OUT" "$(grep '^T_BAD_READING=' "$ROOT/i18n/en.lang" | cut -d'"' -f2)" "a reading that is not a number is said to be one, not shown"
  assert_eq "$ERR" "" "...with nothing on stderr"
}

test_the_no_data_alert_after_a_long_outage_and_its_end() {
  at 0 FK_VAL=119
  local m
  for m in 5 10 15; do at $m FK_MODE=network; done
  assert_eq "$(alerts ' alert ')" "0" "15 minutes without the server: not yet an alert (20 minutes by default)"
  for m in 21 25 30; do at $m FK_MODE=network; done
  settle
  assert_eq "$(alerts 'alert No glucose data')" "1" "after 20 minutes: one no-data alert, not one for every refresh"
  at 31 FK_VAL=118
  assert_no_file "$C/alert.nodata" "the connection is back: the state of the alert is cleared, a later outage can alert again"
}

test_the_log_is_not_filled_while_offline() {
  at 0 LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_VAL=125
  local f n m; f=$(ls "$BASE"/log/*.log | head -1); n=$(grep -c ',125,' "$f")
  for m in 1 2 3; do at $m LOG_ENABLED=1 LOG_BACKFILL_MIN=0 FK_MODE=network; done
  assert_eq "$(grep -c ',125,' "$f")" "$n" "three offline refreshes: the last reading is not written to the log again"
}

run_tests
finish
