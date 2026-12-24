#!/bin/bash
# The predictive alerts: "Glucose falling" before the low threshold and "Glucose rising" before the high one, checked
# with simulated readings (the clock is moved minute by minute with NOW_FIX).
# shards: 3
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T0=$(( $(date +%s) - 7200 ))
# (the alert window is shown from a background job, hence the short wait)
count() { local n; settle; n=$(grep -c " alert $1" "$SB/alerts.log" 2>/dev/null || true); echo "${n:-0}"; }
total() { local n; settle; n=$(grep -c ' alert ' "$SB/alerts.log" 2>/dev/null || true); echo "${n:-0}"; }
log()   { settle; cat "$SB/alerts.log" 2>/dev/null; }
reset() { rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"; }

# sim N 'bash arithmetic of i' TREND [VAR=VALUE...]: one reading per minute for N minutes.
sim() {
  local n=$1 expr=$2 trend=$3 i v; shift 3
  for (( i = 0; i < n; i++ )); do
    eval "v=\$(( $expr ))"
    plug NOW_FIX=$((T0 + 60 * i)) MINUTE=$i FK_VAL=$v FK_TREND=$trend "$@" >/dev/null
  done
}

test_predictive_alert_on_a_steady_fall() {
  sim 34 '130 - 2*i' 1
  local log; log=$(log)
  assert_contains "$log" "11 alert Glucose falling | 108 mg/dL ↓: below 70 mg/dL in about 19 min" "first warning at 108 mg/dL"
  assert_contains "$log" "26 alert Glucose falling | 78 mg/dL ↓: below 70 mg/dL in about 4 min" "repeats after the cooldown"
  assert_contains "$log" "31 alert Low glucose | 68 mg/dL" "then the plain low alert"
  assert_eq "$(count 'Glucose falling')" "2" "exactly two predictive alerts"
}

test_predictive_alert_switch() {
  sim 14 '130 - 2*i' 1 ALERT_PREDICT_ON=0
  assert_eq "$(count 'Glucose falling')" "0" "ALERT_PREDICT_ON=0 (the switch in Tools -> Settings): no warning"
  reset
  sim 14 '130 - 2*i' 1 ALERT_PREDICT_MIN=0
  assert_eq "$(count 'Glucose falling')" "0" "ALERT_PREDICT_MIN=0 still means off"
  reset
  sim 14 '130 - 2*i' 1 ALERT_PREDICT_MIN=0 ALERT_PREDICT_ON=1
  assert_eq "$(count 'Glucose falling')" "1" "the switch turned on while the minutes are 0 brings back the default of 20"
}

test_predictive_alert_needs_a_real_fall() {
  sim 12 '78 - i/2' 2
  assert_eq "$(count 'Glucose falling')" "0" "a slow fall (0.5 mg/dL/min) close to the threshold is ignored"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 20 '130 - 2*i' 3
  assert_eq "$(count 'Glucose falling')" "0" "a fall the sensor calls steady is ignored"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 20 '90 + 2*i' 5
  assert_eq "$(count 'Glucose falling')" "0" "a rise is ignored"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 25 '85 + (i*37 % 7) - 3' 2
  assert_eq "$(count 'Glucose falling')" "0" "noise around a flat level is ignored"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 3 '100 - 3*i' 1
  assert_eq "$(count 'Glucose falling')" "0" "three readings are not enough"
}

test_predictive_alert_edge_cases() {
  sim 14 '65' 1
  assert_eq "$(count 'Glucose falling')" "0" "no prediction when the value is already below the threshold"
  assert_eq "$(count 'Low glucose')" "1" "the plain low alert handles it"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 34 '130 - 2*i' 1 ALERT_PREDICT_MIN=0
  assert_eq "$(count 'Glucose falling')" "0" "ALERT_PREDICT_MIN=0 switches it off"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 34 '130 - 2*i' 1 ALERT_LOW_ON=0
  assert_eq "$(total)" "0" "no low alerts of any kind when ALERT_LOW_ON=0"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  plug NOW_FIX=$T0 -- --snooze 120
  sim 20 '130 - 2*i' 1
  assert_eq "$(count 'Glucose falling')" "0" "the snooze silences it"
}

test_predictive_alert_with_noise_and_mmol() {
  sim 30 '130 - 2*i + (i*37 % 7) - 3' 1
  assert_match "$(count 'Glucose falling')" '^[12]$' "a noisy steady fall still warns"
  rm -f "$SB/alerts.log" "$C"/alert.* "$C/recent"
  sim 14 '130 - 2*i' 1 GLUCOSE_UNIT=mmol
  assert_contains "$(log)" "6.0 mmol/L ↓: below 3.9 mmol/L in about 19 min" "mmol/L text"
}


# --- the mirror image: rising towards the high threshold ------------------------------------------
test_predictive_high_alert_on_a_steady_rise() {
  sim 24 '120 + 2*i' 5 ALERT_HIGH_ON=1
  local out; out=$(log)
  assert_contains "$out" "11 alert Glucose rising | 142 mg/dL ↑: above 180 mg/dL in about 19 min" "warns at 142 mg/dL"
  assert_eq "$(count 'Glucose rising')" "1" "once within the 24 minutes simulated (cooldown 15 min)"
}

test_predictive_high_alert_is_opt_in_and_careful() {
  sim 24 '120 + 2*i' 5
  assert_eq "$(count 'Glucose rising')" "0" "off while the high alert is off (ALERT_HIGH_ON=0 is the default)"
  reset
  sim 24 '120 + 2*i' 3 ALERT_HIGH_ON=1
  assert_eq "$(count 'Glucose rising')" "0" "a rise the sensor calls steady is ignored"
  reset
  sim 12 '172 + i/2' 4 ALERT_HIGH_ON=1
  assert_eq "$(count 'Glucose rising')" "0" "a slow rise (0.5 mg/dL/min) close to the threshold is ignored"
  reset
  sim 14 '190' 5 ALERT_HIGH_ON=1
  assert_eq "$(count 'Glucose rising')" "0" "no prediction when the value is already above the threshold"
  assert_eq "$(count 'High glucose')" "1" "the plain high alert handles it"
  reset
  sim 24 '120 + 2*i' 5 ALERT_HIGH_ON=1 ALERT_PREDICT_MIN=0
  assert_eq "$(count 'Glucose rising')" "0" "ALERT_PREDICT_MIN=0 switches both predictive alerts off"
}

test_predictive_high_alert_follows_the_snooze_and_the_unit() {
  plug NOW_FIX=$T0 -- --snooze 120
  sim 24 '120 + 2*i' 5 ALERT_HIGH_ON=1
  assert_eq "$(count 'Glucose rising')" "0" "the snooze silences it"
  reset; rm -f "$C/snooze"
  sim 14 '120 + 2*i' 5 ALERT_HIGH_ON=1 GLUCOSE_UNIT=mmol
  assert_contains "$(log)" "7.9 mmol/L ↑: above 10.0 mmol/L in about 19 min" "mmol/L text"
}

test_the_two_directions_do_not_mix() {
  sim 34 '130 - 2*i' 1 ALERT_HIGH_ON=1
  assert_eq "$(count 'Glucose rising')" "0" "a fall never raises the 'rising' warning"
  assert_eq "$(count 'Glucose falling')" "2" "…and still raises the falling one"
}

# --- rapid change ---------------------------------------------------------------------------------------------
test_rapid_fall_alert() {
  sim 22 '150 - 4*i' 1
  local log; log=$(log)
  assert_contains "$log" "4 alert Glucose falling fast | 134 mg/dL ↓: dropping about 4.0 mg/dL per minute" "first alert as soon as the line is reliable"
  assert_contains "$log" "19 alert Glucose falling fast | 74 mg/dL ↓: dropping about 4.0 mg/dL per minute" "repeats after the cooldown"
  assert_eq "$(count 'Glucose falling fast')" "2" "no more than that"
  reset; sim 20 '150 - 2*i' 1
  assert_eq "$(count 'Glucose falling fast')" "0" "2 mg/dL per minute is below the default of 3"
  reset; sim 12 '150 - 4*i' 3
  assert_eq "$(total)" "0" "the sensor calls it steady: ignored"
  reset; sim 12 '150 - 4*i' 1 ALERT_RATE=5
  assert_eq "$(count 'Glucose falling fast')" "0" "ALERT_RATE=5: 4 per minute is not enough"
  reset; sim 12 '150 - 4*i' 1 ALERT_RATE=4
  assert_eq "$(count 'Glucose falling fast')" "1" "ALERT_RATE=4: exactly 4 per minute is"
  reset; sim 12 '150 - 4*i' 1 ALERT_RATE_ON=0
  assert_eq "$(count 'Glucose falling fast')" "0" "ALERT_RATE_ON=0 switches it off"
  reset; sim 12 '150 - 4*i' 1 ALERT_LOW_ON=0
  assert_eq "$(total)" "0" "no fall alerts with ALERT_LOW_ON=0"
  reset; sim 3 '150 - 8*i' 1
  assert_eq "$(total)" "0" "three readings are not enough"
  reset; sim 12 '70 - 4*i/2' 1
  assert_eq "$(count 'Glucose falling fast')" "0" "below the low threshold the low alert handles it, not this one"
}

test_rapid_fall_alert_follows_the_snooze_and_the_unit() {
  plug NOW_FIX=$T0 -- --snooze 120
  sim 12 '150 - 4*i' 1
  assert_eq "$(count 'Glucose falling fast')" "0" "snoozed: silent"
  reset; rm -f "$C/snooze"
  sim 12 '150 - 4*i' 1 GLUCOSE_UNIT=mmol
  assert_contains "$(log)" "dropping about 0.22 mmol/L per minute" "the rate in mmol/L"
}

test_rapid_rise_alert_needs_the_high_alert() {
  sim 12 '100 + 4*i' 5
  assert_eq "$(total)" "0" "off while ALERT_HIGH_ON is off"
  reset; sim 12 '100 + 4*i' 5 ALERT_HIGH_ON=1
  assert_contains "$(log)" "4 alert Glucose rising fast | 116 mg/dL ↑: rising about 4.0 mg/dL per minute" "on with the high alert"
  reset; sim 12 '100 + 4*i' 4 ALERT_HIGH_ON=1 ALERT_RATE_ON=0
  assert_eq "$(count 'Glucose rising fast')" "0" "and ALERT_RATE_ON=0 switches it off (the predictive alert still speaks)"
  reset; sim 12 '178 + 4*i' 5 ALERT_HIGH_ON=1
  assert_eq "$(count 'Glucose rising fast')" "0" "above the high threshold the high alert handles it"
}

run_tests
finish
