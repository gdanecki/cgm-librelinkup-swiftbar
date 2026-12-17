#!/bin/bash
# Alerts: low / high / no-data, hysteresis and cooldown, fallbacks, snooze, the predictive alert and parallel runs.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# at MINUTE VALUE [VAR=VALUE...]: one refresh at a simulated time (minutes after T0), with a fresh reading.
T0=$(( $(date +%s) - 7200 ))
at() { local m=$1 v=$2; shift 2; plug NOW_FIX=$((T0 + 60 * m)) MINUTE=$m FK_VAL=$v "$@" >/dev/null; }
# count alert windows (not notifications) whose title matches
# (the alert window is shown from a background job, hence the short wait)
count() { local n; sleep 0.4; n=$(grep -c " alert $1" "$SB/alerts.log" 2>/dev/null || true); echo "${n:-0}"; }
total() { local n; sleep 0.4; n=$(grep -c ' alert ' "$SB/alerts.log" 2>/dev/null || true); echo "${n:-0}"; }
log()   { sleep 0.4; cat "$SB/alerts.log" 2>/dev/null; }

test_low_alert_once_then_cooldown() {
  at 0 60; at 1 60; at 5 60
  assert_eq "$(count 'Low glucose')" "1" "one alert, the next minutes are inside the 15 min cooldown"
  at 16 60
  assert_eq "$(count 'Low glucose')" "2" "it repeats after the cooldown while the glucose stays low"
  assert_contains "$(log)" "60 mg/dL →" "the message has the value and the arrow"
}

test_hysteresis_rearms_the_alert() {
  at 0 60; at 1 72; at 2 60
  assert_eq "$(count 'Low glucose')" "1" "72 is above the threshold but inside the hysteresis band: no re-arm"
  at 3 80; at 4 60
  assert_eq "$(count 'Low glucose')" "2" "80 re-arms it, so the next drop alerts at once"
}

test_high_alert_is_opt_in() {
  at 0 250
  assert_eq "$(total)" "0" "no high alert by default"
  rm -f "$SB/alerts.log" "$C"/alert.*
  at 20 250 ALERT_HIGH_ON=1
  assert_eq "$(count 'High glucose')" "1" "with ALERT_HIGH_ON=1"
}

test_alerts_can_be_switched_off() {
  at 0 50 ALERT_LOW_ON=0
  assert_eq "$(total)" "0" "ALERT_LOW_ON=0"
}

test_alerts_use_the_unit() {
  at 0 62 GLUCOSE_UNIT=mmol
  assert_contains "$(log)" "3.4 mmol/L" "mmol/L in the alert text"
}

test_no_data_alert() {
  plug FK_AGE_MIN=25 MINUTE=0 >/dev/null
  assert_eq "$(count 'No glucose data')" "1" "a 25 minute old reading raises the no-data alert"
  assert_contains "$(log)" "No fresh reading for 25 min" "with the age"
  plug FK_AGE_MIN=0 MINUTE=1 >/dev/null
  assert_no_file "$C/alert.nodata" "a fresh reading clears its state"
  rm -f "$SB/alerts.log"; plug FK_AGE_MIN=15 >/dev/null
  assert_eq "$(total)" "0" "15 minutes is stale but below ALERT_NODATA_MIN (20)"
  plug FK_AGE_MIN=25 ALERT_NODATA_MIN=0 >/dev/null
  assert_eq "$(total)" "0" "ALERT_NODATA_MIN=0 switches it off"
}

test_notification_when_the_window_cannot_be_shown() {
  at 0 60 FK_OSA=fail_alert
  assert_contains "$(log)" "FAILED-alert" "the window failed"
  assert_contains "$(log)" " notification Low glucose" "a notification is sent instead"
  assert_file "$C/alert.low" "the alert counts as delivered"
}

test_alert_state_is_dropped_when_nothing_works() {
  at 0 60 FK_OSA=fail_all
  sleep 0.4
  assert_no_file "$C/alert.low" "no delivery at all: the cooldown is not started"
  rm -f "$SB/alerts.log"; at 1 60
  assert_eq "$(count 'Low glucose')" "1" "so the next refresh tries again"
}

test_snooze_menu_and_state() {
  local out; out=$(plug)
  assert_contains "$out" "--Snooze alerts for 30 min | shell=$SB/plugin.sh param1=--snooze param2=30" "snooze entry"
  plug NOW_FIX=$T0 -- --snooze 30
  assert_eq "$(cat "$C/snooze")" "$((T0 + 1800))" "30 minutes from now"
  out=$(plug NOW_FIX=$((T0 + 60)))
  assert_contains "$out" "Alerts snoozed until " "the menu says it is snoozed"
  assert_contains "$out" "(below 54 mg/dL still alerts)" "and that an urgent low still alerts"
  assert_contains "$out" "--Resume alerts | shell=$SB/plugin.sh param1=--snooze param2=off" "resume entry"
  assert_not_contains "$out" "Snooze alerts for" "snooze entries are replaced by resume"
}

test_snooze_suppresses_alerts_except_urgent_low() {
  plug NOW_FIX=$T0 -- --snooze 30
  at 1 65; at 2 250 ALERT_HIGH_ON=1
  assert_eq "$(total)" "0" "low (65) and high are silent while snoozed"
  at 3 50
  assert_eq "$(count 'Low glucose')" "1" "a reading below 54 mg/dL still alerts"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$((T0 + 600)) MINUTE=10 FK_AGE_MIN=30 >/dev/null
  assert_eq "$(total)" "0" "the no-data alert is snoozed too"
}

test_snooze_ends_and_can_be_cancelled() {
  plug NOW_FIX=$T0 -- --snooze 5
  at 6 65
  assert_eq "$(count 'Low glucose')" "1" "an expired snooze is ignored"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$T0 -- --snooze 60
  plug -- --snooze off
  assert_no_file "$C/snooze" "resume removes it"
  at 1 65
  assert_eq "$(count 'Low glucose')" "1" "alerts work again"
}

test_snooze_command_arguments() {
  plug NOW_FIX=$T0 -- --snooze morning
  assert_match "$(cat "$C/snooze")" '^[0-9]{10}$' "morning sets an epoch"
  local until; until=$(cat "$C/snooze")
  assert_eq "$(date -r "$until" +%H:%M)" "07:00" "…at 07:00 local time"
  assert_eq "$(( until > T0 && until <= T0 + 86400 + 3600 ? 1 : 0 ))" "1" "…within the next day"
  assert_contains "$(plug -- --snooze 0 2>&1)" "usage" "0 minutes is refused"
  assert_contains "$(plug -- --snooze abc 2>&1)" "usage" "text is refused"
  assert_contains "$(plug -- --snooze 99999 2>&1)" "usage" "more than a day is refused"
}

test_parallel_runs_alert_once() {
  for _ in 1 2 3 4 5 6 7 8; do plug NOW_FIX=$T0 MINUTE=0 FK_VAL=50 >/dev/null & done
  wait
  assert_eq "$(total)" "1" "eight simultaneous refreshes show one alert"
  assert_eq "$(find "$C" -maxdepth 1 -name '*lock*' | wc -l | tr -d ' ')" "0" "and leave no lock behind"
}

run_tests
finish
