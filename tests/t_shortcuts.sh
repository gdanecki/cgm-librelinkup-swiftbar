#!/bin/bash
# Send readings to Shortcuts: latest.json for every fresh reading and the Shortcut run with it (a fake `shortcuts` records the call).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T0=$(( $(date +%s) - 7200 ))
runs() { settle; grep -c '^shortcuts ' "$SB/shortcuts.log" 2>/dev/null || true; }

test_off_by_default() {
  plug FK_VAL=118 SHORTCUT_NAME=Glucose >/dev/null; settle
  assert_no_file "$BASE/latest.json" "nothing is written while the setting is off"
  assert_no_file "$SB/shortcuts.log" "and no Shortcut runs"
}

test_the_file_and_the_shortcut() {
  plug SHORTCUT_ON=1 SHORTCUT_NAME="My glucose" FK_VAL=118 FK_TREND=4 NOW_FIX=$T0 MINUTE=0 >/dev/null; settle
  assert_file "$BASE/latest.json" "latest.json is written"
  local j; j=$(cat "$BASE/latest.json")
  assert_contains "$j" '"mg_dl":118,"value":"118","unit":"mg/dL","trend":"rising","arrow":"↗"' "the value, the unit, the trend and the arrow"
  assert_match "$j" '"time":"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9]{4}","epoch":[0-9]+}$' "the time, local with the offset, and the epoch"
  assert_eq "$(runs)" "1" "the Shortcut ran once"
  assert_contains "$(cat "$SB/shortcuts.log")" "shortcuts run My glucose --input-path $BASE/latest.json" "by its name, with the file as the input"
  plug SHORTCUT_ON=1 SHORTCUT_NAME="My glucose" FK_VAL=118 FK_TREND=4 NOW_FIX=$T0 MINUTE=0 >/dev/null
  assert_eq "$(runs)" "1" "the same reading again does not run it again"
  plug SHORTCUT_ON=1 SHORTCUT_NAME="My glucose" FK_VAL=121 FK_TREND=3 NOW_FIX=$((T0 + 60)) MINUTE=1 >/dev/null
  assert_eq "$(runs)" "2" "a newer reading does"
  assert_contains "$(cat "$BASE/latest.json")" '"mg_dl":121,"value":"121","unit":"mg/dL","trend":"stable"' "and the file holds it"
}

test_unit_and_no_name() {
  plug SHORTCUT_ON=1 GLUCOSE_UNIT=mmol FK_VAL=126 FK_TREND=1 >/dev/null; settle
  assert_contains "$(cat "$BASE/latest.json")" '"mg_dl":126,"value":"7.0","unit":"mmol/L","trend":"falling_fast"' "mg/dL always, the value in the chosen unit"
  assert_no_file "$SB/shortcuts.log" "without a name only the file is written"
}

test_a_bad_name_is_refused() {
  local out
  out=$(plug SHORTCUT_ON=1 SHORTCUT_NAME="--help" FK_VAL=118); settle
  assert_contains "$out" "invalid value of SHORTCUT_NAME" "a name that looks like an option is reported"
  assert_no_file "$SB/shortcuts.log" "and nothing runs"
  assert_file "$BASE/latest.json" "the file is still written"
}

test_not_for_an_old_reading() {
  plug SHORTCUT_ON=1 SHORTCUT_NAME=Glucose FK_VAL=118 FK_AGE_MIN=25 >/dev/null; settle
  assert_eq "$(runs)" "1" "a reading is handed over once, when it is fetched"
}

test_the_switch_in_the_menu() {
  local out
  out=$(plug FK_NO_RENDER=1 LLU_CONFIG="$SB/conf")
  assert_contains "$out" "----□ Send readings to Shortcuts | shell=$SB/plugin.sh param1=--toggle param2=SHORTCUT_ON terminal=false refresh=true" "an unchecked entry in Tools -> Settings"
  out=$(plug SHORTCUT_ON=1)
  assert_contains "$out" "----■ Send readings to Shortcuts" "checked when on"
  plug LLU_CONFIG="$SB/conf" -- --toggle SHORTCUT_ON; assert_contains "$(cat "$SB/conf")" "SHORTCUT_ON=1" "the toggle switches it on"
  plug LLU_CONFIG="$SB/conf" -- --toggle SHORTCUT_ON; assert_contains "$(cat "$SB/conf")" "SHORTCUT_ON=0" "and off"
  out=$(plug LANG_CODE=pl)
  assert_contains "$out" "Wysyłaj odczyty do Skrótów" "in Polish"
}

run_tests
finish
