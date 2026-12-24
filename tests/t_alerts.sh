#!/bin/bash
# Alerts: low / high / no-data, hysteresis and cooldown, fallbacks, snooze, the predictive alert and parallel runs.
# shards: 2
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# at MINUTE VALUE [VAR=VALUE...]: one refresh at a simulated time (minutes after T0), with a fresh reading.
T0=$(( $(date +%s) - 7200 ))
at() { local m=$1 v=$2; shift 2; plug NOW_FIX=$((T0 + 60 * m)) MINUTE=$m FK_VAL=$v "$@" >/dev/null; }
# count alert windows (not notifications) whose title matches
# (the alert window is shown from a background job, hence the short wait)
count() { local n; settle; n=$(grep -c " alert $1" "$SB/alerts.log" 2>/dev/null || true); echo "${n:-0}"; }
total() { local n; settle; n=$(grep -c ' alert ' "$SB/alerts.log" 2>/dev/null || true); echo "${n:-0}"; }
log()   { settle; cat "$SB/alerts.log" 2>/dev/null; }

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
  plug FK_AGE_MIN=25 ALERT_NODATA_ON=0 >/dev/null
  assert_eq "$(total)" "0" "so does ALERT_NODATA_ON=0 (the switch in Tools -> Settings)"
  plug FK_AGE_MIN=25 ALERT_NODATA_ON=1 ALERT_NODATA_MIN=0 >/dev/null
  assert_eq "$(count 'No glucose data')" "1" "the switch turned on while the minutes are 0 brings back the default of 20"
}

played() { settle; grep -c "afplay /System/Library/Sounds/$1.aiff" "$SB/afplay.log" 2>/dev/null || true; }

test_alert_sounds() {
  at 0 60
  assert_eq "$(played Basso)" "1" "a low alert plays Basso by default, once"
  rm -f "$SB/afplay.log" "$C"/alert.*; at 0 60 ALERT_SOUND_LOW=Glass ALERT_SOUND_HIGH=Ping
  assert_eq "$(played Glass)" "1" "ALERT_SOUND_LOW chooses the sound of a low alert"
  rm -f "$SB/afplay.log" "$C"/alert.*; at 0 50 ALERT_SOUND_URGENT=Hero ALERT_SOUND_LOW=Glass
  assert_eq "$(played Hero)" "3" "a reading below 54 mg/dL has its own sound, played three times"
  assert_eq "$(played Glass)" "0" "instead of the low one"
  rm -f "$SB/afplay.log" "$C"/alert.*; at 0 200 ALERT_HIGH_ON=1 ALERT_SOUND_HIGH=Ping
  assert_eq "$(played Ping)" "1" "a high alert has its own sound"
  rm -f "$SB/afplay.log" "$C"/alert.*; plug FK_AGE_MIN=25 ALERT_SOUND=Tink >/dev/null
  assert_eq "$(played Tink)" "1" "and the other alerts (here: no data) theirs"
  rm -f "$SB/afplay.log" "$SB/alerts.log" "$C"/alert.*; at 0 60 ALERT_SOUND_LOW=none
  assert_eq "$(count 'Low glucose')" "1" "with none the alert still comes..."
  assert_no_file "$SB/afplay.log" "...without a sound"
  rm -f "$SB/afplay.log" "$C"/alert.*
  assert_contains "$(plug FK_VAL=60 ALERT_SOUND_LOW=../../x)" "invalid value of ALERT_SOUND_LOW" "a name that is not a sound is reported..."
  assert_eq "$(played Basso)" "1" "...and the default is played"
}

test_notification_when_the_window_cannot_be_shown() {
  at 0 60 FK_OSA=fail_alert
  assert_contains "$(log)" "FAILED-alert" "the window failed"
  assert_contains "$(log)" " notification Low glucose" "a notification is sent instead"
  assert_file "$C/alert.low" "the alert counts as delivered"
}

test_alert_state_is_dropped_when_nothing_works() {
  at 0 60 FK_OSA=fail_all
  settle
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

test_snooze_entries_live_in_their_own_alerts_menu() {
  local out ln_alerts ln_tools; out=$(plug)
  ln_alerts=$(printf '%s\n' "$out" | grep -n '^Alerts | ' | head -1 | cut -d: -f1)
  ln_tools=$(printf '%s\n' "$out" | grep -n '^Tools | ' | head -1 | cut -d: -f1)
  assert_match "$ln_alerts" '^[0-9]+$' "there is an Alerts menu"
  assert_contains "$out" "Alerts | shell=/usr/bin/true terminal=false" "its parent has a harmless action (not greyed out)"
  assert_eq "$(printf '%s\n' "$out" | sed -n "$((ln_alerts + 1)),$((ln_alerts + 3))p" | grep -c '^--Snooze alerts ')" "3" "the three snooze entries follow it"
  assert_eq "$(( ln_alerts < ln_tools ))" "1" "above Tools"
  assert_not_contains "$(printf '%s\n' "$out" | sed -n "$ln_tools,\$p")" "Snooze alerts" "and are gone from Tools"
  assert_contains "$(plug LANG_CODE=pl)" "Alarmy | shell=" "Polish"
  plug NOW_FIX=$T0 -- --snooze 30
  out=$(plug NOW_FIX=$((T0 + 60))); ln_alerts=$(printf '%s\n' "$out" | grep -n '^Alerts | ' | head -1 | cut -d: -f1)
  assert_eq "$(printf '%s\n' "$out" | sed -n "$((ln_alerts + 1))p")" "--Resume alerts | shell=$SB/plugin.sh param1=--snooze param2=off terminal=false refresh=true" "while snoozed it holds Resume"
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

# --- the sensor is about to end -------------------------------------------------------------------------
test_sensor_alert_fires_once_per_sensor() {
  local D=1440 T; T=$(date +%s)
  plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((12*D)) >/dev/null
  assert_eq "$(alerts)" "0" "two days left: nothing yet"
  plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((13*D + 60)) >/dev/null
  assert_eq "$(alerts)" "1" "less than 24 hours left: one alert"
  assert_contains "$(cat "$SB/alerts.log")" "Sensor ending | The sensor has 23 h 0 min left. Prepare a new one." "with the time that is left"
  plug NOW_FIX=$((T + 600)) FK_SENSOR_AGE_MIN=$((13*D + 70)) >/dev/null
  plug NOW_FIX=$((T + 1200)) FK_SENSOR_AGE_MIN=$((13*D + 80)) FK_MODE=network >/dev/null
  assert_eq "$(alerts)" "1" "and no repeat for the same sensor (also not while offline)"
  plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((13*D + 60)) ALERT_REPEAT_MIN=1 >/dev/null
  assert_eq "$(alerts)" "1" "ALERT_REPEAT_MIN does not repeat it either"
}

test_sensor_alert_settings_and_snooze() {
  local D=1440 T; T=$(date +%s)
  plug NOW_FIX=$T ALERT_SENSOR_HOURS=0 FK_SENSOR_AGE_MIN=$((13*D + 600)) >/dev/null
  assert_eq "$(alerts)" "0" "ALERT_SENSOR_HOURS=0 switches it off"
  plug NOW_FIX=$T SENSOR_DAYS=0 FK_SENSOR_AGE_MIN=$((13*D + 600)) >/dev/null
  assert_eq "$(alerts)" "0" "so does hiding the sensor line (SENSOR_DAYS=0)"
  plug NOW_FIX=$T ALERT_SENSOR_HOURS=48 FK_SENSOR_AGE_MIN=$((12*D + 600)) >/dev/null
  assert_eq "$(alerts)" "1" "48 hours: a sensor with 1 d 14 h left alerts"
  rm -f "$SB/alerts.log" "$C"/alert.*
  echo $((T + 3600)) > "$C/snooze"
  plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((13*D + 600)) >/dev/null
  assert_eq "$(alerts)" "0" "snoozed: no alert"
  plug NOW_FIX=$((T + 7200)) FK_SENSOR_AGE_MIN=$((13*D + 600 + 120)) >/dev/null
  assert_eq "$(alerts)" "1" "and it comes after the snooze, because it was not recorded"
}

test_sensor_alert_for_an_expired_sensor_and_a_new_sensor() {
  local D=1440 T; T=$(date +%s)
  plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((14*D + 120)) >/dev/null
  assert_contains "$(settle; cat "$SB/alerts.log")" "The sensor's wear time ended 2 h 0 min ago. Replace it." "an expired sensor"
  plug NOW_FIX=$((T + 60)) FK_SENSOR_AGE_MIN=$((13*D + 600)) >/dev/null
  assert_eq "$(alerts)" "2" "a different (newer) sensor that is ending alerts again"
}

test_sensor_alert_is_retried_when_no_window_can_be_shown() {
  local D=1440 T; T=$(date +%s)
  plug NOW_FIX=$T FK_OSA=fail_all FK_SENSOR_AGE_MIN=$((13*D + 600)) >/dev/null
  assert_eq "$(alerts)" "2" "a window and then the notification both fail"
  assert_no_file "$C/alert.sensor" "so the alert is not remembered"
}

# --- the glucose has been high for a long time ---------------------------------------------------------------------------
LONG="Glucose high for a long time"
E() { echo $(( T0 + 60 * $1 - 5 )); }          # the time of the reading of the refresh at minute $1 (the simulated reading is 5 seconds old)
test_long_high_alert_after_two_hours() {
  local m
  for m in 0 10 20 30 40 50 60 70 80 90 100 110; do at $m 200; done
  assert_eq "$(count "$LONG")" "0" "high for 110 minutes: not yet"
  at 120 200
  assert_contains "$(log)" "120 alert $LONG | 200 mg/dL →: above 180 mg/dL for 2 h 0 min" "at 120 minutes: the alert, with the value and for how long"
  assert_eq "$(cat "$C/highsince")" "$(E 0) $(E 120)" "the start and the latest reading of the streak are remembered"
  at 130 200; at 155 200; at 179 200
  assert_eq "$(count "$LONG")" "1" "no repeat before an hour has passed (the repeat is never shorter than 60 minutes)"
  at 180 200
  assert_eq "$(count "$LONG")" "2" "and then it repeats while the glucose stays high"
  assert_contains "$(log)" "180 alert $LONG | 200 mg/dL →: above 180 mg/dL for 3 h 0 min" "with the whole time"
}

test_long_high_alert_is_independent_of_the_plain_high_alert() {
  at 0 200 ALERT_HIGH_ON=0 ALERT_LOW_ON=0; at 20 200 ALERT_HIGH_ON=0 ALERT_LOW_ON=0; at 40 200 ALERT_HIGH_ON=0 ALERT_LOW_ON=0
  at 125 200 ALERT_HIGH_ON=0 ALERT_LOW_ON=0
  assert_eq "$(count "$LONG")" "0" "(a gap of 85 minutes broke the streak: it starts again at 125)"
  echo "$(E -1) $(E 120)" > "$C/highsince"
  at 125 200 ALERT_HIGH_ON=0 ALERT_LOW_ON=0
  assert_eq "$(count "$LONG")" "1" "it works with the plain high alert off (the default)"
  assert_eq "$(count 'High glucose')" "0" "which is not the one that spoke"
}

test_long_high_streak_ends_below_the_hysteresis_and_survives_inside_it() {
  echo "$(E 0) $(E 100)" > "$C/highsince"
  at 110 176
  assert_eq "$(cat "$C/highsince")" "$(E 0) $(E 110)" "176 mg/dL is below 180 but inside the 5 mg/dL band: the streak goes on..."
  assert_eq "$(count "$LONG")" "0" "...without an alert (the value is not above the limit)"
  at 125 200
  assert_eq "$(count "$LONG")" "1" "and when it is high again the 125 minutes count"
  at 130 170
  assert_no_file "$C/highsince" "170 mg/dL ends the streak"
  at 135 200 ALERT_REPEAT_MIN=1
  assert_eq "$(cat "$C/highsince")" "$(E 135) $(E 135)" "the next high reading starts a new one"
  at 136 140
  assert_no_file "$C/highsince" "in range again: nothing is kept"
}

test_long_high_streak_is_broken_by_a_gap_and_a_value_at_the_limit_does_not_start_one() {
  echo "$(E 0) $(E 40)" > "$C/highsince"
  at 100 200
  assert_eq "$(cat "$C/highsince")" "$(E 100) $(E 100)" "no reading for an hour: the unknown stretch does not count as high"
  assert_eq "$(count "$LONG")" "0" "so there is no alert for it"
  rm -f "$C/highsince"
  at 105 180; at 110 180
  assert_no_file "$C/highsince" "180 mg/dL is not above GLUCOSE_HIGH: nothing starts"
  at 115 176
  assert_no_file "$C/highsince" "and the hysteresis band cannot start a streak"
}

test_long_high_alert_settings_snooze_and_units() {
  echo "$(E 0) $(E 100)" > "$C/highsince"
  at 130 200 ALERT_HIGH_LONG_MIN=0
  assert_eq "$(count "$LONG")" "0" "ALERT_HIGH_LONG_MIN=0 switches it off"
  assert_no_file "$C/highsince" "and keeps nothing"
  echo "$(E 0) $(E 100)" > "$C/highsince"
  at 130 200 ALERT_HIGH_LONG_MIN=180
  assert_eq "$(count "$LONG")" "0" "a longer limit: 130 minutes are not enough"
  echo "$(E 0) $(E 190)" > "$C/highsince"; at 200 200 ALERT_HIGH_LONG_MIN=180
  assert_eq "$(count "$LONG")" "1" "180 minutes: it fires"
  rm -f "$SB/alerts.log" "$C"/alert.*; echo "$(E 0) $(E 200)" > "$C/highsince"
  plug NOW_FIX=$T0 -- --snooze 600; at 210 200
  assert_eq "$(count "$LONG")" "0" "snoozed: silent, and not recorded"
  rm -f "$C/snooze"; at 215 200
  assert_eq "$(count "$LONG")" "1" "after the snooze it speaks at once"
  rm -f "$SB/alerts.log" "$C"/alert.*; echo "$(E 0) $(E 120)" > "$C/highsince"
  at 130 200 GLUCOSE_UNIT=mmol
  assert_contains "$(log)" "130 alert $LONG | 11.1 mmol/L →: above 10.0 mmol/L for 2 h 10 min" "in mmol/L"
  rm -f "$SB/alerts.log" "$C"/alert.*; echo "$(E 0) $(E 120)" > "$C/highsince"
  at 130 200 LANG_CODE=pl
  assert_contains "$(log)" "Glikemia wysoka od dłuższego czasu | 200 mg/dL →: powyżej 180 mg/dL od 2 godz. 10 min" "in Polish"
}

test_night_limits_change_the_alerts_at_night() {
  local day night; day=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 14:00" +%s); night=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 02:00" +%s)
  plug NOW_FIX=$day FK_VAL=85 ALERT_LOW_NIGHT=90 >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "by day 85 is in range: the night limit does not apply"
  plug NOW_FIX=$night FK_VAL=85 ALERT_LOW_NIGHT=90 >/dev/null
  assert_eq "$(count 'Low glucose')" "1" "at night 85 is below the night limit of 90"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$night FK_VAL=85 >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "without the setting night is like day"
  plug NOW_FIX=$night FK_VAL=150 ALERT_HIGH_ON=1 ALERT_HIGH_NIGHT=140 >/dev/null
  assert_eq "$(count 'High glucose')" "1" "a lower high limit at night"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$day FK_VAL=150 ALERT_HIGH_ON=1 ALERT_HIGH_NIGHT=140 >/dev/null
  assert_eq "$(count 'High glucose')" "0" "and not by day"
  assert_contains "$(plug NOW_FIX=$night FK_VAL=85 ALERT_LOW_NIGHT=90)" "| color=red" "the value is red below the night limit"
  assert_not_contains "$(plug NOW_FIX=$day FK_VAL=85 ALERT_LOW_NIGHT=90)" "color=red" "and not by day"
  assert_contains "$(plug ALERT_LOW_NIGHT=300 FK_VAL=100)" "invalid value of ALERT_LOW_NIGHT" "a night low limit above the high limit is refused"
}

test_quiet_hours_hold_the_alerts_back() {
  local in out; in=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 23:30" +%s); out=$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 12:00" +%s)
  plug NOW_FIX=$in FK_VAL=60 QUIET_HOURS=23:00-06:30 >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "a low at 23:30 inside 23:00-06:30 (a range that spans midnight) is held back"
  plug NOW_FIX=$out FK_VAL=60 QUIET_HOURS=23:00-06:30 >/dev/null
  assert_eq "$(count 'Low glucose')" "1" "at noon the same low alerts"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$in FK_VAL=50 QUIET_HOURS=23:00-06:30 >/dev/null
  assert_eq "$(count 'Low glucose')" "1" "a reading below 54 mg/dL alerts even in the quiet hours"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$out FK_VAL=60 'QUIET_HOURS=07:00-08:00; 11:30-12:30' >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "several ranges, spaces allowed: noon is in the second"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$in FK_VAL=250 ALERT_HIGH_ON=1 QUIET_HOURS=23:00-06:30 >/dev/null
  assert_eq "$(count 'High glucose')" "0" "the high alert is held back too"
  assert_contains "$(plug NOW_FIX=$in FK_VAL=100 QUIET_HOURS=23:00-06:30)" "Quiet hours until 06:30 (below 54 mg/dL still alerts) | color=orange" "the menu says until when"
  assert_not_contains "$(plug NOW_FIX=$out FK_VAL=100 QUIET_HOURS=23:00-06:30)" "Quiet hours" "and says nothing outside them"
  assert_contains "$(plug NOW_FIX=$in FK_VAL=100 QUIET_HOURS=23:00-06:30 LANG_CODE=pl)" "Godziny ciszy do 06:30" "Polish"
  assert_contains "$(plug QUIET_HOURS=25:00-06:00 FK_VAL=100)" "invalid value of QUIET_HOURS" "a wrong range is reported"
  assert_contains "$(plug QUIET_HOURS=10:00-10:00 FK_VAL=100)" "invalid value of QUIET_HOURS" "an empty range too"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$in FK_VAL=60 QUIET_HOURS=25:00-06:00 >/dev/null
  assert_eq "$(count 'Low glucose')" "1" "and then the alerts work as usual"
}

test_quiet_hours_for_the_weekend() {
  local d sat wed
  for d in 0 1 2 3 4 5 6; do
    [ "$(date -v-${d}d +%u)" = 6 ] && sat=$(date -v-${d}d +%Y-%m-%d)
    [ "$(date -v-${d}d +%u)" = 3 ] && wed=$(date -v-${d}d +%Y-%m-%d)
  done
  local sat2 sat4 wed4
  sat2=$(date -j -f '%Y-%m-%d %H:%M' "$sat 02:00" +%s); sat4=$(date -j -f '%Y-%m-%d %H:%M' "$sat 04:00" +%s); wed4=$(date -j -f '%Y-%m-%d %H:%M' "$wed 04:00" +%s)
  plug NOW_FIX=$sat2 FK_VAL=60 QUIET_HOURS=22:00-06:00 QUIET_HOURS_WEEKEND=01:00-03:00 >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "Saturday 02:00 is inside the weekend range"
  plug NOW_FIX=$sat4 FK_VAL=60 QUIET_HOURS=22:00-06:00 QUIET_HOURS_WEEKEND=01:00-03:00 >/dev/null
  assert_eq "$(count 'Low glucose')" "1" "Saturday 04:00 is outside it, although the weekday range would cover it"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$wed4 FK_VAL=60 QUIET_HOURS=22:00-06:00 QUIET_HOURS_WEEKEND=01:00-03:00 >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "on a Wednesday the weekday range holds"
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug NOW_FIX=$sat4 FK_VAL=60 QUIET_HOURS=22:00-06:00 >/dev/null
  assert_eq "$(count 'Low glucose')" "0" "without a weekend setting the weekday one applies at the weekend too"
  assert_contains "$(plug QUIET_HOURS_WEEKEND=1-2 FK_VAL=100)" "invalid value of QUIET_HOURS_WEEKEND" "a wrong weekend range is reported"
}

test_stuck_sensor_alert() {
  local m
  for m in $(seq 0 44); do at $m 120; done
  assert_eq "$(count 'Value not changing')" "0" "45 readings in a row with the same value, but only 44 minutes: not yet"
  at 45 120
  assert_eq "$(count 'Value not changing')" "1" "45 minutes of the very same value (46 readings): the alert"
  assert_contains "$(log)" "The reading has been 120 mg/dL for 45 min without a change" "it says how long"
  for m in 46 47 50 55 60 65 70 75 80 85 90 95 100; do at $m 120; done
  assert_eq "$(count 'Value not changing')" "1" "and repeats only after an hour (the next one is due at minute 105)"
  at 105 120; at 106 120
  assert_eq "$(count 'Value not changing')" "2" "an hour later it does"
  rm -f "$SB/alerts.log" "$C"/alert.*; rm -f "$C/stuck"
  for m in $(seq 0 40); do at $m 120; done; at 41 121
  for m in $(seq 42 60); do at $m 121; done
  assert_eq "$(count 'Value not changing')" "0" "a different value starts the run afresh (20 minutes of 121 are not enough)"
  assert_eq "$(cut -d' ' -f1,4 "$C/stuck")" "121 20" "the file holds the value and the number of readings of the run"
}

test_stuck_sensor_alert_needs_consecutive_readings_and_follows_the_settings() {
  local m
  for m in 0 5 10 15 20 25 30 35 40 45 50 55 60; do at $m 120; done
  assert_eq "$(count 'Value not changing')" "0" "readings 5 minutes apart: a gap of more than a minute does not break the run, but 13 readings are too few"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/stuck"
  for m in $(seq 0 20); do at $m 120; done; at 40 120; at 41 120
  assert_eq "$(count 'Value not changing')" "0" "a gap of 19 minutes breaks the run"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/stuck"
  for m in $(seq 0 46); do at $m 120 ALERT_STUCK_ON=0; done
  assert_eq "$(count 'Value not changing')" "0" "ALERT_STUCK_ON=0 switches it off"
  assert_no_file "$C/stuck" "and keeps nothing"
  for m in $(seq 0 46); do at $m 120 ALERT_STUCK_MIN=30; done
  assert_eq "$(count 'Value not changing')" "1" "ALERT_STUCK_MIN=30: after 30 minutes"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/stuck"
  for m in $(seq 0 19); do at $m 120 ALERT_STUCK_MIN=5; done
  assert_eq "$(count 'Value not changing')" "0" "less than 20 is taken as 20: 19 minutes are not enough..."
  at 20 120 ALERT_STUCK_MIN=5
  assert_eq "$(count 'Value not changing')" "1" "...20 are"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/stuck"
  echo $(( T0 + 86400 )) > "$C/snooze"
  for m in $(seq 0 46); do at $m 120; done
  assert_eq "$(count 'Value not changing')" "0" "snoozed: no alert"
}

test_training_mode_raises_the_low_alert() {
  at 0 85
  assert_eq "$(count 'Low glucose')" "0" "85 is above the usual low limit of 70: no alert"
  echo $(( T0 + 3 * 3600 )) > "$C/training"
  at 1 85
  assert_eq "$(count 'Low glucose')" "1" "during the training mode the low alert is at 100: 85 alerts"
  assert_contains "$(plug NOW_FIX=$((T0 + 60 * 2)) FK_VAL=85)" "| color=red" "and the value is red"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/training"
  echo $(( T0 + 60 * 5 )) > "$C/training"
  at 10 85
  assert_eq "$(count 'Low glucose')" "0" "the training mode that has ended changes nothing"
  echo $(( T0 + 3 * 3600 )) > "$C/training"
  at 20 105
  assert_eq "$(count 'Low glucose')" "0" "105 is above the training limit too"
  at 21 85 TRAINING_LOW=0
  assert_eq "$(count 'Low glucose')" "0" "TRAINING_LOW=0: the mode changes nothing"
  at 22 85 TRAINING_LOW=120
  assert_eq "$(count 'Low glucose')" "1" "TRAINING_LOW=120 (own limit)"
  rm -f "$SB/alerts.log" "$C"/alert.*
  at 30 60 TRAINING_LOW=50
  assert_eq "$(count 'Low glucose')" "1" "a training limit below the usual one does not lower it: 60 is below 70 and alerts"
  rm -f "$SB/alerts.log" "$C"/alert.*
  echo $(( T0 + 60 * 90 )) > "$C/training"
  echo $(( T0 + 60 * 90 )) > "$C/snooze"
  at 51 85
  assert_eq "$(count 'Low glucose')" "0" "with the alerts snoozed there is no alert in the training mode either"
}

test_training_mode_command_and_menu() {
  plug NOW_FIX=$T0 -- --training 60; assert_eq "$?" "0" "--training 60 works"
  assert_eq "$(cat "$C/training")" "$(( T0 + 3600 ))" "it writes the end of the training mode: now + 60 minutes"
  assert_contains "$(plug NOW_FIX=$T0 FK_VAL=120)" "Training mode until $(date -r $(( T0 + 3600 )) +%H:%M): low alert below 100 mg/dL | color=orange" "the menu says until when"
  assert_contains "$(plug NOW_FIX=$T0 FK_VAL=120)" "--Training | shell=/usr/bin/true terminal=false" "the Alerts menu has a Training submenu, not greyed out..."
  assert_contains "$(plug NOW_FIX=$T0 FK_VAL=120)" "----End training mode | shell=" "...which offers to end it (four dashes)"
  assert_not_contains "$(plug NOW_FIX=$T0 FK_VAL=120)" "----60 min" "instead of the two durations"
  assert_contains "$(plug NOW_FIX=$T0 FK_VAL=120 GLUCOSE_UNIT=mmol)" "low alert below 5.6 mmol/L" "in mmol/L"
  assert_contains "$(plug NOW_FIX=$T0 FK_VAL=120 LANG_CODE=pl)" "Tryb treningu do $(date -r $(( T0 + 3600 )) +%H:%M): alarm niskiej glikemii poniżej 100 mg/dL" "in Polish"
  plug NOW_FIX=$T0 -- --training off; assert_no_file "$C/training" "--training off removes it"
  local out; out=$(plug NOW_FIX=$T0 FK_VAL=120)
  assert_contains "$out" "--Training | shell=/usr/bin/true terminal=false" "without it the Alerts menu has the Training submenu..."
  assert_contains "$out" "----60 min | shell=" "...which offers 60 minutes, one level deeper..."
  assert_contains "$out" "param1=--training param2=60 terminal=false refresh=true" "(and refreshes at once)"
  assert_contains "$out" "----2 hours | shell=" "...and 2 hours"
  assert_eq "$(printf '%s\n' "$out" | awk '/^--Training \| /{t=1; next} t&&/^----/{n++; next} t{exit} END{print n+0}')" "2" "just those two"
  assert_not_contains "$out" "Training mode until" "and says nothing in the dropdown"
  assert_contains "$(plug LANG_CODE=pl)" "--Trening | shell=/usr/bin/true" "Polish: Trening"
  assert_contains "$(plug LANG_CODE=pl)" "----2 godziny | shell=" "Polish: 2 godziny"
  assert_not_contains "$(plug TRAINING_LOW=0)" "--Training |" "TRAINING_LOW=0 hides the mode, as it would change nothing"
  assert_contains "$(plug TRAINING_LOW=200)" "invalid value of TRAINING_LOW" "a training limit above the high limit is refused"
  plug NOW_FIX=$T0 -- --training 721 2>&1 | grep -q "usage: --training MINUTES|off"; assert_eq "$?" "0" "more than 720 minutes is refused"
  assert_contains "$(plug NOW_FIX=$T0 -- --training abc 2>&1)" "usage: --training MINUTES|off" "so is a word"
  assert_contains "$(plug NOW_FIX=$T0 -- --training 0 2>&1)" "usage: --training MINUTES|off" "and 0"
  assert_no_file "$C/training" "nothing is written then"
}

test_training_mode_saves_a_note() {
  plug LOG_ENABLED=1 NOW_FIX=$T0 -- --training 60; assert_eq "$?" "0" "--training 60 with logging"
  assert_eq "$(sed -n 2p "$BASE/log/notes.csv" | cut -d, -f1,4)" "$T0,Training 60 min" "saves a note at that time, with the duration"
  assert_eq "$(wc -l < "$BASE/log/notes.csv" | tr -d ' ')" "2" "one note (the header and the note)"
  assert_contains "$(plug LOG_ENABLED=1 NOW_FIX=$T0 FK_VAL=120)" "----💪 Training 60 min | shell=" "it is an activity note: the flexed arm, and it is offered again in Recent"
  plug LOG_ENABLED=1 NOW_FIX=$T0 -- --training off
  assert_eq "$(wc -l < "$BASE/log/notes.csv" | tr -d ' ')" "2" "ending the mode saves nothing"
  plug LOG_ENABLED=1 NOW_FIX=$T0 LANG_CODE=pl -- --training 120
  assert_eq "$(sed -n 3p "$BASE/log/notes.csv" | cut -d, -f4)" "Trening 120 min" "in Polish"
  rm -rf "$BASE/log"
  plug LOG_ENABLED=0 NOW_FIX=$T0 -- --training 30; assert_eq "$?" "0" "without logging the mode still starts..."
  assert_eq "$(cat "$C/training")" "$(( T0 + 1800 ))" "...and is written"
  assert_no_file "$BASE/log/notes.csv" "but no note is made"
  plug LOG_ENABLED=1 NOW_FIX=$T0 -- --training 1000 2>/dev/null; assert_no_file "$BASE/log/notes.csv" "an invalid duration makes no note either"
}

# the "fall after a meal" tests: a note at a given time, and a log row of the given value at a given time
pm_note() { mkdir -p "$BASE/log"; [ -s "$BASE/log/notes.csv" ] || echo "epoch,date,time,note" > "$BASE/log/notes.csv"; echo "$1,$(date -r "$1" '+%Y-%m-%d,%H:%M'),$2" >> "$BASE/log/notes.csv"; }
pm_row() { local f; f="$BASE/log/$(date -r "$1" +%d-%m-%Y).log"; mkdir -p "$BASE/log"; [ -s "$f" ] || echo "date,time,value_mg_dl,trend,epoch" > "$f"; echo "$(date -r "$1" '+%Y-%m-%d,%H:%M'),$2,3,$1" >> "$f"; }
# pm_history DAYS_BACK... : an earlier meal on each of those days, followed (30 to 180 minutes after it) by a saw: STEP mg/dL less every 5 minutes for 7 readings, then up again
pm_history() {
  local step=$1 d i; shift
  for d in "$@"; do
    pm_note $(( T0 - d * 86400 - 4 * 3600 )) "lunch"
    for (( i = 0; i < 30; i++ )); do pm_row $(( T0 - d * 86400 - 4 * 3600 + 1800 + i * 300 )) $(( 250 - (i % 7) * step )); done
  done
}
pm_run() {   # a fall of 2 mg/dL per minute from 200, minutes 0 to $1
  local m; for m in $(seq 0 "$1"); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1 ALERT_POSTMEAL_ON=1 "${@:2}"; done
}

test_a_fall_after_a_meal_alerts() {
  pm_note $(( T0 - 600 )) "lunch"
  pm_run 19
  assert_eq "$(count 'Falling fast after a meal')" "0" "a fall of 38 mg/dL in 19 minutes after a meal is below the limit of 40"
  at 20 160 LOG_ENABLED=1 ALERT_POSTMEAL_ON=1
  assert_eq "$(count 'Falling fast after a meal')" "1" "40 mg/dL below the highest reading of the last 30 minutes: the alert"
  assert_contains "$(log)" "down 40 mg/dL in the last 30 minutes, after a meal at $(date -r $(( T0 - 600 )) +%H:%M) (lunch)." "with the fall and the meal"
  assert_not_contains "$(log)" "usually" "and no history to compare with: nothing about what is usual"
  at 21 158 LOG_ENABLED=1 ALERT_POSTMEAL_ON=1; at 40 120 LOG_ENABLED=1 ALERT_POSTMEAL_ON=1
  assert_eq "$(count 'Falling fast after a meal')" "1" "it repeats at most once an hour"
}

test_a_fall_after_a_meal_is_opt_in_and_needs_a_meal() {
  pm_note $(( T0 - 600 )) "lunch"
  local m; for m in $(seq 0 22); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1; done
  assert_eq "$(count 'Falling fast after a meal')" "0" "off by default"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*; rm -f "$BASE/log/notes.csv"
  pm_note $(( T0 - 600 )) "walk"
  pm_run 22
  assert_eq "$(count 'Falling fast after a meal')" "0" "a note that is not about a meal does not count"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*; rm -f "$BASE/log/notes.csv"
  pm_note $(( T0 - 4 * 3600 )) "lunch"
  pm_run 22
  assert_eq "$(count 'Falling fast after a meal')" "0" "a meal of four hours ago is too long ago"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*; rm -f "$BASE/log/notes.csv"
  pm_note $(( T0 - 600 )) "lunch"
  for m in $(seq 0 22); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1 ALERT_POSTMEAL_ON=1 ALERT_LOW_ON=0; done
  assert_eq "$(count 'Falling fast after a meal')" "1" "it does not need the low alert to be on"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*
  echo $(( T0 + 86400 )) > "$C/snooze"
  for m in $(seq 0 22); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1 ALERT_POSTMEAL_ON=1; done
  assert_eq "$(count 'Falling fast after a meal')" "0" "snoozed: nothing"
}

test_a_fall_after_a_meal_is_compared_with_the_usual_one() {
  pm_history 10 1 2 3 4                    # earlier meals: a fall of 60 mg/dL in 30 minutes is what happens after them
  pm_note $(( T0 - 600 )) "lunch"
  pm_run 24
  assert_eq "$(count 'Falling fast after a meal')" "0" "a fall of 40 is not faster than the usual 60: no alert"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*; rm -rf "$BASE/log"
  pm_history 1 1 2 3 4                     # earlier meals: only a fall of 6 mg/dL
  pm_note $(( T0 - 600 )) "lunch"
  pm_run 24
  assert_eq "$(count 'Falling fast after a meal')" "1" "much faster than the usual 6: the alert"
  assert_contains "$(log)" "After your meals the biggest fall in 30 minutes is usually 6 mg/dL." "which says what is usual"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*; rm -rf "$BASE/log"
  pm_history 1 1 2
  pm_note $(( T0 - 600 )) "lunch"
  pm_run 24
  assert_eq "$(count 'Falling fast after a meal')" "1" "with only two earlier meals there is no usual: the limit alone decides"
  assert_not_contains "$(log)" "usually" "and nothing is said about it"
}

test_a_fall_after_a_meal_settings_units_and_polish() {
  pm_note $(( T0 - 600 )) "lunch"
  local m; for m in $(seq 0 12); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1 ALERT_POSTMEAL_ON=1 ALERT_POSTMEAL_FALL=20; done
  assert_eq "$(count 'Falling fast after a meal')" "1" "ALERT_POSTMEAL_FALL=20: after a fall of 20"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*
  for m in $(seq 0 12); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1 ALERT_POSTMEAL_ON=1 ALERT_POSTMEAL_FALL=1.1 GLUCOSE_UNIT=mmol; done
  assert_eq "$(count 'Falling fast after a meal')" "1" "in mmol/L: 1.1 mmol/L is about 20 mg/dL"
  assert_contains "$(log)" "down 1.1 mmol/L" "and the fall is told in mmol/L"
  rm -f "$C/recent" "$SB/alerts.log" "$C"/alert.*
  for m in $(seq 0 22); do at $m $(( 200 - 2 * m )) LOG_ENABLED=1 ALERT_POSTMEAL_ON=1 LANG_CODE=pl; done
  assert_contains "$(log)" "Szybki spadek po posiłku" "Polish"
  assert_contains "$(log)" "spadek o 40 mg/dL w ostatnich 30 minutach, po posiłku o " "Polish text"
}

run_tests
finish
