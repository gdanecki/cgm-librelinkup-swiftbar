#!/bin/bash
# What the menu shows besides the reading: the sensor line, the menu bar as an image, the safety of menu actions.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T=$(date +%s)
D=1440
sensor_line() { printf '%s\n' "$1" | grep '^Sensor' || true; }

test_sensor_line() {
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=120)")" "Sensor: day 1 of 14, 13 d 22 h left" "a new sensor"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((10*D + 20*60)))")" "Sensor: day 11 of 14, 3 d 4 h left" "day 11"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((13*D + 10*60)))")" "Sensor: day 14 of 14, 14 h 0 min left | color=orange" "orange in the last day"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((14*D + 5*60)))")" "Sensor: past its wear time by 5 h 0 min | color=red" "red once it is over"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=20)")" "Sensor: warming up, 40 min left" "warm-up"
}

test_sensor_settings() {
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T SENSOR_DAYS=15 FK_SENSOR_AGE_MIN=$((10*D)))")" "Sensor: day 11 of 15, 5 d 0 h left" "SENSOR_DAYS=15"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T SENSOR_DAYS=0 FK_SENSOR_AGE_MIN=$((10*D)))")" "" "SENSOR_DAYS=0 hides the line"
  assert_contains "$(sensor_line "$(plug NOW_FIX=$T LANG_CODE=pl FK_SENSOR_AGE_MIN=$((10*D + 20*60)))")" "Sensor: dzień 11 z 14, zostało 3 d 4 godz." "Polish"
}

test_sensor_line_survives_offline() {
  plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((5*D)) >/dev/null
  assert_file "$C/sensor" "the activation time is cached"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$((T + 3600)) FK_MODE=network)")" "Sensor: day 6 of 14, 8 d 23 h left" "offline: from the cache, an hour later"
}

test_sensor_nonsense_is_ignored() {
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=-100)")" "" "an activation time in the future"
}

# --- menu bar as an image --------------------------------------------------------------------------
can_render() { /usr/bin/osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSString.stringWithString("x").sizeWithAttributes($())' >/dev/null 2>&1; }

test_image_mode() {
  can_render || { skip "image mode (this machine cannot draw with AppKit)"; return; }
  local out; out=$(plug MENUBAR_STYLE=image)
  assert_match "$(first_line "$out")" '^\| templateImage=[A-Za-z0-9+/=]{100,}$' "normal state is a template image"
  assert_eq "$(printf '%s\n' "$out" | sed -n 3p)" "120 mg/dL →" "the value is also in the dropdown as text"
  local png; png=$(first_line "$out" | sed 's/^| templateImage=//' | base64 -D 2>/dev/null | head -c 8 | od -An -tx1 | tr -d ' \n')
  assert_eq "$png" "89504e470d0a1a0a" "it is a PNG"
  assert_match "$(first_line "$(plug MENUBAR_STYLE=image FK_VAL=55)")" '^\| image=' "low is a coloured image"
  assert_match "$(first_line "$(plug MENUBAR_STYLE=image FK_VAL=250)")" '^\| image=' "high too"
  assert_match "$(first_line "$(plug MENUBAR_STYLE=image FK_AGE_MIN=15)")" '^\| templateImage=' "stale is a (lighter) template image"
}

test_image_cache_and_fallback() {
  can_render || { skip "image cache (this machine cannot draw with AppKit)"; return; }
  plug MENUBAR_STYLE=image >/dev/null; plug MENUBAR_STYLE=image >/dev/null
  assert_eq "$(grep -c render "$SB/render.log")" "1" "the second run reuses the cached picture"
  assert_eq "$(ls "$C/img")" "n_3_120_.b64" "cache key = state, trend, value"
  assert_eq "$(find "$C/img" -type f | sed 's#.*/##' | grep -c '[^A-Za-z0-9_.]' || true)" "0" "file names contain only safe characters"
  rm -rf "$C/img"
  assert_eq "$(first_line "$(plug MENUBAR_STYLE=image FK_NO_RENDER=1)")" "120 →" "if drawing fails the plugin shows plain text"
  assert_eq "$(first_line "$(plug)")" "120 →" "text is the default"
}

# --- menu actions ----------------------------------------------------------------------------------
test_unsafe_paths_hide_file_actions() {
  mkdir -p "$SB/odd dir"
  local out; out=$(plug CGM_HOME="$SB/odd dir/base")
  assert_not_contains "$out" "Open configuration" "a working directory with a space: no 'open configuration'"
  assert_not_contains "$out" "Forget session" "…and no 'forget session'"
  assert_contains "$out" "Refresh now" "harmless entries stay"
  cp "$SB/plugin.sh" "$SB/odd dir/plugin.sh"
  out=$(env -i HOME="$H" PATH="$SB/bin:$ORIG_PATH" SB="$SB" LLU_EMAIL=x@y.z LANG_CODE=en /bin/bash "$SB/odd dir/plugin.sh")
  assert_not_contains "$out" "Snooze alerts" "a script path with a space: no snooze entries"
  assert_not_contains "$out" "Report: last" "…and no report entries"
}

test_menu_actions_cannot_be_injected_through_paths() {
  local out; out=$(plug CGM_HOME='/tmp/x"; touch /tmp/cgm-pwn5; "')
  assert_no_file /tmp/cgm-pwn5 "a hostile CGM_HOME runs nothing"
  assert_not_contains "$out" "param2=\"if [ ! -e" "…and produces no shell action"
}

test_every_menu_line_has_at_most_one_separator() {
  mkdir -p "$BASE/log"
  local out bad; out=$(plug LOG_ENABLED=1 STATS_ENABLED=1 GMI_ENABLED=1 GLUCOSE_LOW=abc 'FK_TS_RAW=a | b | c')
  bad=$(printf '%s\n' "$out" | awk -F' [|] ' 'NF > 2' | head -3)
  assert_eq "$bad" "" "no line has two ' | ' parameter separators"
}

run_tests
finish
