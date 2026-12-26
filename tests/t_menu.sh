#!/bin/bash
# What the menu shows besides the reading: the sensor line, the menu bar as an image, the safety of menu actions.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T=$(date +%s)
D=1440
# The sensor row of the Info submenu, without the submenu prefix and the do-nothing action every informational row carries.
sensor_line() { printf '%s\n' "$1" | grep '^----Sensor' | sed -e 's/^----//' -e 's/ shell=\/usr\/bin\/true terminal=false$//' -e 's/ |$//' || true; }

test_sensor_line() {
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=120)")" "Sensor: day 1 of 14, 13 d 22 h left" "a new sensor"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((10*D + 20*60)))")" "Sensor: day 11 of 14, 3 d 4 h left" "day 11"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((13*D + 10*60)))")" "Sensor: day 14 of 14, 14 h 0 min left | color=orange" "orange in the last day"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((14*D + 5*60)))")" "Sensor: past its wear time by 5 h 0 min | color=red" "red once it is over"
  assert_eq "$(sensor_line "$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=20)")" "Sensor: warming up, 40 min left" "warm-up"
}

test_info_menu_is_the_first_submenu_of_tools() {
  local out ln_info ln_alerts ln_tools; plug NOW_FIX=$((T - 60)) FK_VAL=116 >/dev/null
  out=$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((3*D)))
  ln_info=$(printf '%s\n' "$out" | grep -n '^--Info | ' | head -1 | cut -d: -f1)
  ln_alerts=$(printf '%s\n' "$out" | grep -n '^Alerts | ' | head -1 | cut -d: -f1)
  ln_tools=$(printf '%s\n' "$out" | grep -n '^Tools | ' | head -1 | cut -d: -f1)
  assert_eq "$(( ln_alerts < ln_tools && ln_info == ln_tools + 1 ))" "1" "Info is the first entry of Tools, which comes after Alerts"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^Info | ')" "0" "and it is no longer a menu of its own"
  assert_contains "$out" "--Info | shell=/usr/bin/true terminal=false" "its parent has a harmless action (not greyed out)"
  assert_match "$(printf '%s\n' "$out" | sed -n "$((ln_info + 1))p")" '^----Measured: ' "first the time of the measurement, one level deeper (four dashes)"
  assert_match "$(printf '%s\n' "$out" | sed -n "$((ln_info + 2))p")" '^----Change: ' "then the change"
  assert_match "$(printf '%s\n' "$out" | sed -n "$((ln_info + 3))p")" '^----Sensor: ' "then the sensor"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^\(Measured\|Change\|Sensor\)')" "0" "none of them is left in the main part of the menu"
  assert_contains "$(plug LANG_CODE=pl)" "--Informacje | shell=" "Polish"
  rm -f "$C/last"; assert_not_contains "$(plug FK_MODE=noconn)" "--Info |" "error screens have no reading, so no Info menu"
  out=$(plug NOW_FIX=$T FK_SENSOR_AGE_MIN=$((13*D + 10*60)))
  assert_contains "$out" "----Sensor: day 14 of 14, 14 h 0 min left | color=orange shell=/usr/bin/true terminal=false" "the colour of the sensor row is kept"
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

# --- several people on one account -------------------------------------------------------------------------
test_patients_default_to_the_first_and_say_so() {
  local out; out=$(plug FK_PATIENTS="Anna Kowalska,Jan Nowak")
  assert_eq "$(first_line "$out")" "120 →" "the first person's reading"
  assert_contains "$out" "Patient: Anna Kowalska (1 of 2); set LLU_PATIENT to choose | color=orange" "the menu says whose it is and how to choose"
  assert_contains "$out" "--1 Anna Kowalska; 2 Jan Nowak" "and lists the people"
  assert_not_contains "$(plug)" "Patient:" "one person: no extra line"
}

test_patient_can_be_chosen_by_number_or_by_name() {
  local out
  out=$(plug LLU_PATIENT=2 FK_PATIENTS="Anna Kowalska,Jan Nowak")
  assert_eq "$(first_line "$out")" "170 →" "by number"
  assert_contains "$out" "Patient: Jan Nowak (2 of 2)" "and the menu says who it is"
  assert_not_contains "$out" "set LLU_PATIENT" "no hint once chosen"
  assert_eq "$(first_line "$(plug LLU_PATIENT=nowak FK_PATIENTS="Anna Kowalska,Jan Nowak")")" "170 →" "by part of the name, ignoring case"
  assert_eq "$(first_line "$(plug LLU_PATIENT="anna k" FK_PATIENTS="Anna Kowalska,Jan Nowak")")" "120 →" "first and last name together"
  assert_eq "$(first_line "$(plug LLU_PATIENT=1)")" "120 →" "a single person selected by 1 works"
  assert_not_contains "$(plug LLU_PATIENT=1)" "Patient:" "and needs no extra line"
}

test_a_wrong_patient_selection_never_shows_someone_else() {
  local out
  for sel in 3 0 nobody a; do
    out=$(plug LLU_PATIENT=$sel FK_PATIENTS="Anna Kowalska,Jan Nowak")
    assert_eq "$(first_line "$out")" "🩸 ?" "LLU_PATIENT=$sel: no reading at all"
    assert_contains "$out" "does not name exactly one of the 2 people" "it says why"
  done
  assert_contains "$out" "1 Anna Kowalska; 2 Jan Nowak" "and lists the choices"
  out=$(plug LLU_PATIENT=Kowalski); assert_eq "$(first_line "$out")" "🩸 ?" "a name that matches nobody on a one-person account"
  out=$(plug LLU_PATIENT=2);        assert_eq "$(first_line "$out")" "🩸 ?" "so does a number that is too big"
  out=$(plug LLU_PATIENT=3 FK_PATIENTS="Anna Kowalska,Jan Nowak" LANG_CODE=pl)
  assert_contains "$out" "nie wskazuje dokładnie jednej z 2 osób" "Polish"
}

test_patient_names_cannot_inject_menu_parameters() {
  local out; out=$(plug FK_PATIENTS="Ev|il shell=/bin/rm,Jan Nowak")
  assert_not_contains "$out" "Ev|il" "a pipe in a name is removed"
  assert_contains "$out" "Patient: Ev il shell=/bin/rm (1 of 2)" "and it is shown as plain text"
}

test_changing_the_patient_drops_the_other_persons_caches() {
  plug LLU_PATIENT=2 FK_PATIENTS="Anna Kowalska,Jan Nowak" >/dev/null
  assert_contains "$(cat "$C/last")" "170" "the last reading is Jan's"
  local out; out=$(plug LLU_PATIENT=1 FK_PATIENTS="Anna Kowalska,Jan Nowak" FK_MODE=network)
  assert_not_contains "$out" "170" "offline after choosing Anna: Jan's reading is not shown as hers"
  assert_eq "$(first_line "$out")" "🩸 ?" "there is simply nothing to show"
  plug LLU_PATIENT=1 FK_PATIENTS="Anna Kowalska,Jan Nowak" >/dev/null
  assert_contains "$(cat "$C/last")" "120" "online again: Anna's reading"
  out=$(plug LLU_PATIENT=1 FK_PATIENTS="Anna Kowalska,Jan Nowak" FK_MODE=network)
  assert_contains "$out" "120 → ⚠️offline" "and the cache of the same person still serves the offline view"
  local old=$(( $(date +%s) - 3600 )); echo "$old 99" > "$C/delta"; plug LLU_PATIENT=2 FK_PATIENTS="Anna Kowalska,Jan Nowak" >/dev/null
  assert_not_contains "$(cat "$C/delta")" "$old" "online with another person: the change line starts afresh"
}

test_reports_menu_holds_the_two_reports() {
  local out ln i; mkdir -p "$BASE/log"; out=$(plug LOG_ENABLED=1)
  ln=$(printf '%s\n' "$out" | grep -n '^Reports | ' | head -1 | cut -d: -f1)
  assert_match "$ln" '^[0-9]+$' "there is a Reports menu"
  assert_contains "$out" "Reports | shell=/usr/bin/true terminal=false" "its parent has a harmless action (not greyed out)"
  i=0; for d in 7 14; do i=$((i + 1))
    assert_match "$(printf '%s\n' "$out" | sed -n "$((ln + i))p")" "^--Last $d days \| shell=$SB/plugin.sh param1=--report param2=$d terminal=false\$" "report of $d days is entry $i"
  done
  assert_eq "$(printf '%s\n' "$out" | sed -n "$(printf '%s\n' "$out" | grep -n '^Tools | ' | cut -d: -f1),\$p" | grep -c 'param1=--report')" "0" "none is left in Tools"
  assert_contains "$out" "--Export CSV: last 30 days | shell=$SB/plugin.sh param1=--export param2=30 terminal=false" "the export is in Reports (the entries after More…)"
  assert_contains "$out" "--Export CSV: all data | shell=$SB/plugin.sh param1=--export param2=all terminal=false" "both of them"
  assert_eq "$(printf '%s\n' "$out" | sed -n "$(printf '%s\n' "$out" | grep -n '^Tools | ' | cut -d: -f1),\$p" | grep -c 'param1=--export')" "0" "none is left in Tools"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "--Eksport CSV: wszystkie dane |" "Polish"
  assert_eq "$(( $(printf '%s\n' "$out" | grep -n '^Alerts | ' | cut -d: -f1) < ln && ln < $(printf '%s\n' "$out" | grep -n '^Tools | ' | cut -d: -f1) ))" "1" "between Alerts and Tools"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "Raporty | shell=" "Polish"
}

# --- the Notes menu ---------------------------------------------------------------------------------------------
test_notes_menu_holds_the_dialog_entry_and_the_presets() {
  local out ln_notes ln_add ln_meal ln_tools; out=$(plug LOG_ENABLED=1)
  ln_notes=$(printf '%s\n' "$out" | grep -n '^Notes | ' | head -1 | cut -d: -f1)
  ln_add=$(printf '%s\n' "$out" | grep -n '^--Add a note… | ' | head -1 | cut -d: -f1)
  ln_meal=$(printf '%s\n' "$out" | grep -n '^--🍎 Meal | ' | head -1 | cut -d: -f1)
  ln_tools=$(printf '%s\n' "$out" | grep -n '^Tools | ' | head -1 | cut -d: -f1)
  assert_match "$ln_notes" '^[0-9]+$' "there is a Notes menu"
  assert_eq "$(( ln_add == ln_notes + 1 && ln_meal == ln_notes + 2 && ln_notes < ln_tools ))" "1" "Add a note and the presets follow it, before Tools"
  assert_contains "$out" "Notes | shell=/usr/bin/true terminal=false" "the parent has a harmless action, so SwiftBar does not grey it out"
  assert_not_contains "$(printf '%s\n' "$out" | sed -n "$ln_tools,\$p")" "Add a note" "and nothing about notes is left in Tools"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "Notatki | shell=" "Polish"
  assert_not_contains "$(plug LOG_ENABLED=0)" "Notes |" "no logging, no Notes menu"
}

test_notes_menu_nests_the_rarer_entries_in_more() {
  local out ln; mkdir -p "$BASE/log"
  out=$(plug LOG_ENABLED=1)
  ln=$(printf '%s\n' "$out" | grep -n '^Notes | ' | head -1 | cut -d: -f1)
  assert_contains "$out" "--More… | shell=/usr/bin/true terminal=false" "Notes has a More… submenu, not greyed out"
  assert_contains "$out" "----Add an earlier note… | shell=" "the earlier note is in it (four dashes)"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^--Add an earlier note')" "0" "and not one level up"
  assert_not_contains "$out" "Undo last note" "no note, no Undo"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Tea\n' > "$BASE/log/notes.csv"
  out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "----Undo last note: Tea | shell=" "with a note, Undo is in More… too"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^--Undo last note')" "0" "not in the main part of Notes"
  assert_eq "$(printf '%s\n' "$out" | awk '/^Notes \| /{n=1} n&&/^--More… /{m=1; next} m&&/^----/{c++; next} m{exit} END{print c+0}')" "5" "More… holds those two and the list of words to count as meals (its header, its one word and Clear list)"
  assert_eq "$(printf '%s\n' "$out" | grep -n -- '^--More… ' | head -1 | cut -d: -f1)" "$(printf '%s\n' "$out" | grep -n -- '^----Add an earlier note' | head -1 | cut -d: -f1 | awk '{ print $1 - 1 }')" "the earlier note comes right after More…"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "----Dodaj wcześniejszą notatkę…" "Polish"
}

test_note_presets() {
  local out; out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "--🍎 Meal | shell=" "default presets (an apple on a meal)"
  assert_contains "$out" "--💉 Insulin | shell=$SB/plugin.sh param1=--note param2=\"Insulin\" terminal=false" "each starts --note with its text only (a syringe on insulin, not in the saved text)"
  assert_contains "$out" "--💪 Exercise | shell=" "three of them (a flexed arm on activity)"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "--🍎 Posiłek | shell=" "Polish defaults"
  out=$(plug LOG_ENABLED=1 "NOTE_PRESETS=Coffee; Sport 30 ;bad\"quote;x|y;a=b;back\\slash;$(printf 'L%.0s' $(seq 1 31));Tea")
  assert_contains "$out" "--Coffee | shell=" "own presets replace the default"
  assert_contains "$out" "--💪 Sport 30 | shell=" "spaces around an entry are trimmed"
  assert_contains "$out" "--Tea | shell=" "the last one"
  assert_not_contains "$out" "Meal" "the defaults are gone"
  assert_eq "$(printf '%s\n' "$out" | grep -c 'param1=--note param2="')" "3" "and the unsafe or too long entries are left out"
  assert_eq "$(printf '%s\n' "$(plug LOG_ENABLED=1 NOTE_PRESETS=a\;b\;c\;d\;e\;f\;g\;h)" | grep -c 'param1=--note param2="')" "6" "at most six"
  assert_eq "$(printf '%s\n' "$(plug LOG_ENABLED=1 NOTE_PRESETS=)" | grep -c 'param1=--note param2="')" "0" "an empty setting switches them off"
  assert_contains "$(plug LOG_ENABLED=1 NOTE_PRESETS=)" "--Add a note…" "the dialog entry stays"
}

# --- menu bar as an image --------------------------------------------------------------------------
can_render() { /usr/bin/osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSString.stringWithString("x").sizeWithAttributes($())' >/dev/null 2>&1; }

test_image_mode() {
  can_render || { skip "image mode (this machine cannot draw with AppKit)"; return; }
  local out; out=$(plug MENUBAR_STYLE=image)
  assert_match "$(first_line "$out")" '^\| templateImage=[A-Za-z0-9+/=]{100,}$' "normal state is a template image"
  assert_eq "$(printf '%s\n' "$out" | sed -n 2p)" "---" "the dropdown starts right after the picture"
  assert_not_contains "$(printf '%s\n' "$out" | sed -n 3p)" "120" "without the value repeated as text"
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
  assert_eq "$(sed -n 1p "$C/menubar.b64")" "n_3_120_" "the file holds the key (state, trend, value) on its first line"
  assert_match "$(sed -n 2p "$C/menubar.b64")" '^[A-Za-z0-9+/=]{100,}$' "and the picture on the second"
  plug MENUBAR_STYLE=image FK_VAL=140 >/dev/null; plug MENUBAR_STYLE=image FK_VAL=250 >/dev/null; plug MENUBAR_STYLE=image FK_VAL=250 >/dev/null
  assert_eq "$(grep -c render "$SB/render.log")" "3" "a new value is drawn once, the same one again is not"
  assert_eq "$(ls -d "$C"/menubar* | wc -l | tr -d ' ')" "1" "the picture is always the same one file (menubar.b64): no file per value"
  assert_eq "$(sed -n 1p "$C/menubar.b64")" "o_3_250_" "which now holds the latest picture"
  assert_eq "$(ls "$C"/menubar* | wc -l | tr -d ' ')" "1" "and leaves no temporary file"
  mkdir -p "$C/img"; echo old > "$C/img/n_3_100_.b64"; plug MENUBAR_STYLE=image >/dev/null
  assert_no_file "$C/img/n_3_100_.b64" "the per-value cache folder of the older versions is removed"
  rm -f "$C/menubar.b64"
  assert_eq "$(first_line "$(plug MENUBAR_STYLE=image FK_NO_RENDER=1)")" "120 →" "if drawing fails the plugin shows plain text"
  assert_eq "$(first_line "$(plug)")" "120 →" "text is the default"
}

# a log of the last 24 hours for the chart: one reading every 10 minutes, rising from 100 by 1 mg/dL each; the file of yesterday too if the 24 hours reach it
chart_log() {
  local now=$1 i t f
  mkdir -p "$BASE/log"
  for (( i = 144; i >= 1; i-- )); do
    t=$(( now - i * 600 )); f="$BASE/log/$(date -r $t +%d-%m-%Y).log"
    [ -s "$f" ] || echo "date,time,value_mg_dl,trend,epoch" > "$f"
    echo "$(date -r $t '+%Y-%m-%d,%H:%M'),$(( 100 + 144 - i )),3,$t" >> "$f"
  done
}

test_image_mode_with_a_chart_of_the_last_12_hours() {
  can_render || { skip "chart (this machine cannot draw with AppKit)"; return; }
  local now out; now=$(date +%s)
  chart_log "$now"
  out=$(plug LOG_ENABLED=1 MENUBAR_STYLE=image NOW_FIX=$now)
  assert_match "$(first_line "$out")" '^\| image=[A-Za-z0-9+/=]{100,}$' "with a log the picture is a coloured image (a template has one colour), not a template"
  assert_match "$(sed -n 1p "$C/menubar.b64")" '^cn_3_120_\|[0-9,]+\|70\|180$' "its key holds the series of the last 24 hours and the limits"
  assert_eq "$(sed -n 1p "$C/menubar.b64" | cut -d'|' -f2 | tr ',' '\n' | wc -l | tr -d ' ')" "24" "24 hours"
  local w; w=$(first_line "$out" | sed 's/^| image=//' | base64 -D 2>/dev/null | od -An -tu1 -j19 -N1 | tr -d ' ')
  local plain; plain=$(plug LOG_ENABLED=0 MENUBAR_STYLE=image | head -1 | sed 's/^| [a-zA-Z]*=//' | base64 -D 2>/dev/null | od -An -tu1 -j19 -N1 | tr -d ' ')
  assert_eq "$(( w > plain ? 1 : 0 ))" "1" "the picture with the chart is wider than the one with the value only ($w against $plain px, low byte of the width)"
  assert_match "$(first_line "$(plug LOG_ENABLED=1 MENUBAR_STYLE=image MENUBAR_CHART=0 NOW_FIX=$now)")" '^\| templateImage=' "MENUBAR_CHART=0: the old template image"
  assert_match "$(first_line "$(plug LOG_ENABLED=0 MENUBAR_STYLE=image)")" '^\| templateImage=' "without logging there is no chart either"
  assert_match "$(first_line "$(plug LOG_ENABLED=1 MENUBAR_STYLE=image FK_VAL=55 NOW_FIX=$now)")" '^\| image=' "a low value: coloured, as before"
  assert_match "$(first_line "$(plug LOG_ENABLED=1 MENUBAR_STYLE=image FK_AGE_MIN=15 NOW_FIX=$now)")" '^\| image=' "stale: coloured too (gray text)"
  assert_eq "$(ls -d "$C"/menubar* | wc -l | tr -d ' ')" "1" "still one file for the picture"
  assert_eq "$(first_line "$(plug LOG_ENABLED=1 MENUBAR_STYLE=text NOW_FIX=$now)")" "120 →" "the text style has no chart"
  rm -rf "$BASE/log"; mkdir -p "$BASE/log"; echo "date,time,value_mg_dl,trend,epoch" > "$BASE/log/$(date +%d-%m-%Y).log"
  assert_match "$(first_line "$(plug LOG_ENABLED=1 MENUBAR_STYLE=image NOW_FIX=$now)")" '^\| templateImage=' "with fewer than 6 hours of readings there is no chart"
}

test_settings_menu_with_a_check_box_for_the_chart() {
  local out ln_tools ln_set
  out=$(plug MENUBAR_STYLE=image FK_NO_RENDER=1)
  ln_tools=$(printf '%s\n' "$out" | grep -n '^Tools | ' | head -1 | cut -d: -f1)
  ln_set=$(printf '%s\n' "$out" | grep -n '^Settings | ' | head -1 | cut -d: -f1)
  assert_match "$ln_set" '^[0-9]+$' "Settings is a menu of its own in the main menu, in the image style..."
  assert_eq "$(( ln_set < ln_tools ))" "1" "...before Tools"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^--Settings | ')" "0" "and not a submenu of Tools any more"
  assert_contains "$out" "Settings | shell=/usr/bin/true terminal=false" "its parent is not greyed out"
  assert_contains "$(printf '%s\n' "$out" | sed -n "$((ln_set + 1))p")" "--■ Chart in the menu bar | shell=" "the first entry is the chart, with a filled square (U+25A0) while it is on, two dashes"
  assert_contains "$out" "param1=--toggle param2=MENUBAR_CHART terminal=false refresh=true" "a click toggles it and refreshes at once"
  assert_contains "$(plug MENUBAR_STYLE=image MENUBAR_CHART=0 FK_NO_RENDER=1)" "--□ Chart in the menu bar | shell=" "an empty square (U+25A1) while it is off"
  assert_contains "$(plug MENUBAR_STYLE=text)" "Settings | shell=" "the text style has the Settings menu too..."
  assert_not_contains "$(plug MENUBAR_STYLE=text)" "Chart in the menu bar" "...but no chart to switch"
  assert_contains "$out" "--■ Value not changing | shell=" "Alerts has the stuck sensor alert, ticked while it is on"
  assert_contains "$out" "param1=--toggle param2=ALERT_STUCK_ON terminal=false refresh=true" "a click toggles it"
  assert_contains "$out" "--□ Fall after a meal | shell=" "...and the alert about a fall after a meal, an empty square while it is off (the default)"
  assert_contains "$out" "param1=--toggle param2=ALERT_POSTMEAL_ON terminal=false refresh=true" "a click toggles it"
  assert_contains "$(plug ALERT_POSTMEAL_ON=1)" "--■ Fall after a meal" "a filled square while it is on"
  assert_contains "$(plug LANG_CODE=pl)" "--□ Spadek po posiłku" "Polish"
  assert_contains "$(plug ALERT_STUCK_ON=0)" "--□ Value not changing" "an empty square while it is off"
  assert_contains "$(plug LANG_CODE=pl)" "--■ Wartość się nie zmienia | shell=" "Polish"
  assert_contains "$(plug MENUBAR_STYLE=image FK_NO_RENDER=1 LANG_CODE=pl)" "Ustawienia | shell=" "Polish"
  assert_contains "$(plug MENUBAR_STYLE=image FK_NO_RENDER=1 LANG_CODE=pl)" "--■ Wykres na pasku menu | shell=" "Polish"
  local kids='/^Settings \| /{s=1; next} s&&/^[^-]/{exit} s&&/^--[^-]/{print}'
  assert_eq "$(printf '%s\n' "$out" | awk "$kids" | wc -l | tr -d ' ')" "10" "Settings holds the chart, the daily summary, the Shortcuts, the update check, the language, the sounds, the two submenus of lists, Open configuration and Setup…"
  assert_contains "$(printf '%s\n' "$out" | awk "$kids" | sed -n 9p)" "--Open configuration | shell=/bin/sh" "the ninth entry opens the config file..."
  assert_contains "$(printf '%s\n' "$out" | awk "$kids" | sed -n 10p)" "--Setup… | shell=" "...and the tenth is the setup"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^----Open configuration\|^----Setup')" "0" "neither is left in Tools"
  assert_eq "$(printf '%s\n' "$(plug MENUBAR_STYLE=text)" | awk "$kids" | wc -l | tr -d ' ')" "9" "with the text style there is no chart to switch: nine entries"
}

test_toggle_flips_the_chart_in_the_config() {
  printf '# my settings\nLLU_EMAIL=x@y.z\nMENUBAR_STYLE=image\n' > "$SB/conf"
  plug LLU_CONFIG="$SB/conf" -- --toggle MENUBAR_CHART; assert_eq "$?" "0" "the toggle works"
  assert_contains "$(cat "$SB/conf")" "MENUBAR_CHART=0" "on (the default) becomes off, and the line is added"
  assert_contains "$(cat "$SB/conf")" "# my settings" "the comments stay"
  assert_contains "$(cat "$SB/conf")" "MENUBAR_STYLE=image" "and the other settings"
  plug LLU_CONFIG="$SB/conf" -- --toggle MENUBAR_CHART >/dev/null
  assert_eq "$(grep -c '^MENUBAR_CHART=' "$SB/conf")" "1" "toggled again: still one line..."
  assert_contains "$(cat "$SB/conf")" "MENUBAR_CHART=1" "...and on again"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1)" "--■ Chart in the menu bar" "the menu follows the file"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_STUCK_ON; assert_contains "$(cat "$SB/conf")" "ALERT_STUCK_ON=0" "the stuck alert (on by default) is switched off the same way"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_STUCK_ON; assert_contains "$(cat "$SB/conf")" "ALERT_STUCK_ON=1" "and on again"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_POSTMEAL_ON; assert_contains "$(cat "$SB/conf")" "ALERT_POSTMEAL_ON=1" "the fall-after-a-meal alert (off by default) is switched on the same way"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_POSTMEAL_ON; assert_contains "$(cat "$SB/conf")" "ALERT_POSTMEAL_ON=0" "and off again"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --toggle NOPE 2>&1)" "usage: --toggle LOG_ENABLED|MENUBAR_CHART|ALERT_LOW_ON|ALERT_HIGH_ON|ALERT_PREDICT_ON|ALERT_NODATA_ON|ALERT_STUCK_ON|ALERT_POSTMEAL_ON|REPORT_AUTO|SENSOR_REPORT_ON|DAILY_SUMMARY_ON|SHORTCUT_ON|UPDATE_CHECK_ON" "other settings are not toggled"
  plug LLU_CONFIG="$SB/conf" -- --toggle SENSOR_REPORT_ON; assert_contains "$(cat "$SB/conf")" "SENSOR_REPORT_ON=1" "the report after a sensor change (off by default) is switched on the same way"
  plug LLU_CONFIG="$SB/conf" -- --toggle SENSOR_REPORT_ON; assert_contains "$(cat "$SB/conf")" "SENSOR_REPORT_ON=0" "and off again"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_PREDICT_ON; assert_contains "$(cat "$SB/conf")" "ALERT_PREDICT_ON=0" "the predictive alert (on by default) is switched off the same way"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_NODATA_ON; assert_contains "$(cat "$SB/conf")" "ALERT_NODATA_ON=0" "the no-data alert too"
  plug LLU_CONFIG="$SB/conf" -- --toggle REPORT_AUTO; assert_contains "$(cat "$SB/conf")" "REPORT_AUTO=1" "the weekly and monthly reports (off by default) are switched on"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1)" "--□ Predicted low or high" "the menu shows the predictive alert off..."
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1)" "--□ No data" "...the no-data alert off..."
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1 LOG_ENABLED=1)" "--■ Weekly and monthly report" "...and the reports on (in Reports)"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1 LOG_ENABLED=1 LANG_CODE=pl)" "--■ Raport tygodniowy i miesięczny" "in Polish too"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --toggle 2>&1)" "usage: --toggle" "nor an empty name"
  assert_eq "$(stat -f %Lp "$SB/conf")" "600" "the config file stays private"
}

# --- lists in Settings: unit, limits, sounds -----------------------------------------------------------
test_settings_lists() {
  local out set
  out=$(plug FK_NO_RENDER=1)
  set=$out
  assert_contains "$set" "----Unit: mg/dL | shell=/usr/bin/true terminal=false" "the unit is a submenu with its value..."
  assert_contains "$set" "------■ mg/dL | shell=$SB/plugin.sh param1=--set param2=GLUCOSE_UNIT param3=mgdl terminal=false refresh=true" "...the one in use is checked"
  assert_contains "$set" "------□ mmol/L | shell=$SB/plugin.sh param1=--set param2=GLUCOSE_UNIT param3=mmol" "...and the other offered"
  assert_contains "$set" "----Low limit: 70 mg/dL |" "the low limit with its value..."
  assert_contains "$set" "------■ 70 mg/dL | shell=$SB/plugin.sh param1=--set param2=GLUCOSE_LOW param3=70" "...the value in force checked"
  assert_contains "$set" "------□ 160 mg/dL | shell=$SB/plugin.sh param1=--set param2=GLUCOSE_HIGH param3=160" "usual values for the high limit"
  assert_contains "$(plug FK_NO_RENDER=1 GLUCOSE_UNIT=mmol)" "------■ 3.9 mmol/L | shell=$SB/plugin.sh param1=--set param2=GLUCOSE_LOW param3=3.9" "in mmol/L the values are mmol/L"
  assert_contains "$set" "--Alert sounds | shell=/usr/bin/true terminal=false" "the sounds are a submenu of Settings..."
  assert_contains "$set" "----Low: Basso |" "...with a list for each kind of alert..."
  assert_eq "$(printf '%s\n' "$set" | awk '/^--Alert sounds \|/{a=1; next} a&&/^--[^-]/{exit} a&&/^----[^-]/{print}' | sed 's/ | .*//' | tr '\n' ';')" "----Listen (without choosing);----Low: Basso;----High: Basso;----Urgent low: Basso;----Other alerts: Basso;" "...exactly four, each named as a whole (\"Urgent low\" and \"Other alerts\" have a space in them)"
  assert_contains "$set" "------■ Basso | shell=$SB/plugin.sh param1=--set param2=ALERT_SOUND_LOW param3=Basso" "...the sound in use checked"
  assert_contains "$set" "------□ No sound | shell=$SB/plugin.sh param1=--set param2=ALERT_SOUND_URGENT param3=none" "...and silence among them"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=pl)" "--Dźwięki alarmów" "in Polish"
}

test_health_beside_diagnostics() {
  local out
  out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "--Diagnostics: all fine | shell=$SB/plugin.sh param1=--doctor param2=--open terminal=false" "nothing wrong: all fine"
  out=$(plug FK_NO_RENDER=1 GLUCOSE_LOW=abc ALERT_REPEAT_MIN=x)
  assert_contains "$out" "--⚠️ Diagnostics: 2 to check | shell=$SB/plugin.sh param1=--doctor param2=--open terminal=false color=orange" "two configuration warnings: two things to check, in orange"
  out=$(plug FK_NO_RENDER=1 FK_AGE_MIN=25)
  assert_contains "$out" "--⚠️ Diagnostics: 1 to check" "an old reading counts once"
  echo "1797000000 401 403" > "$C/loginfail"
  assert_contains "$(plug FK_NO_RENDER=1)" "--⚠️ Diagnostics: 1 to check" "so does a rejected sign-in that waits to be retried"
  rm -f "$C/loginfail"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=pl GLUCOSE_LOW=abc)" "--⚠️ Diagnostyka: do sprawdzenia: 1 |" "in Polish"
}

test_getting_started_list() {
  rm -f "$C/started"
  local out
  out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "Getting started: 0 of 3 | shell=/usr/bin/true terminal=false" "a new installation (no log yet): the list, nothing done"
  assert_contains "$out" "--□ Turn on logging (notes and reports need it) | shell=$SB/plugin.sh param1=--toggle param2=LOG_ENABLED terminal=false refresh=true" "its first item switches logging on"
  assert_contains "$out" "--□ Add your first note (a meal, insulin, exercise) | shell=/usr/bin/true" "the others wait for it (greyed out)..."
  assert_not_contains "$out" "param1=--report param2=7 terminal=false refresh" "...and do nothing yet"
  assert_contains "$out" "--Hide this list | shell=$SB/plugin.sh param1=--started terminal=false refresh=true" "the list can be hidden"
  out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_contains "$out" "Getting started: 1 of 3" "with logging on: one of three"
  assert_contains "$out" "--✓ Logging is on" "...ticked"
  assert_contains "$out" "--□ Add your first note (a meal, insulin, exercise) | shell=$SB/plugin.sh param1=--note terminal=false refresh=true" "the note step now adds a note"
  assert_contains "$out" "--□ Look at a report of the last 7 days | shell=$SB/plugin.sh param1=--report param2=7 terminal=false" "and the report step makes a report"
  mkdir -p "$BASE/log"; printf 'epoch,date,time,note\n1,2026-01-01,08:00,Tea\n' > "$BASE/log/notes.csv"
  out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_contains "$out" "Getting started: 2 of 3" "a note: two of three"
  assert_contains "$out" "--✓ You have written a note" "...ticked"
  mkdir -p "$BASE/report"; : > "$BASE/report/report-7d.html"
  out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_not_contains "$out" "Getting started" "a report too: all three, the list is gone"
  assert_eq "$(cat "$C/started")" "1" "and stays gone (cache/started)"
  rm -f "$C/started" "$BASE/report/report-7d.html"
  assert_contains "$(plug FK_NO_RENDER=1 LOG_ENABLED=1 LANG_CODE=pl)" "Pierwsze kroki: 2 z 3" "Polish"
  plug -- --started; assert_eq "$(cat "$C/started")" "1" "--started hides the list"
  assert_not_contains "$(plug FK_NO_RENDER=1 LOG_ENABLED=1)" "Getting started" "for good"
  rm -f "$C/started" "$C/last"
  assert_not_contains "$(plug FK_MODE=network LOG_ENABLED=1 FK_NO_RENDER=1)" "Getting started" "no list on a screen without a reading"
}

test_alerts_menu_has_the_switches() {
  local out al
  out=$(plug FK_NO_RENDER=1)
  al=$(printf '%s\n' "$out" | awk '/^Alerts \| /{a=1; next} a&&/^[^-]/{exit} a&&/^--[^-]/{print}')
  assert_contains "$(printf '%s\n' "$al" | sed -n 5p)" "--■ Low glucose | shell=$SB/plugin.sh param1=--toggle param2=ALERT_LOW_ON terminal=false refresh=true" "after the snooze (three entries) and the training: Low glucose, on by default"
  assert_contains "$(printf '%s\n' "$al" | sed -n 6p)" "--□ High glucose | shell=$SB/plugin.sh param1=--toggle param2=ALERT_HIGH_ON" "High glucose, off by default"
  assert_contains "$(printf '%s\n' "$al" | sed -n 7p)" "--■ Predicted low or high |" "then the predicted low or high..."
  assert_contains "$(printf '%s\n' "$al" | sed -n 8p)" "--■ No data |" "...no data..."
  assert_contains "$(printf '%s\n' "$al" | sed -n 9p)" "--■ Value not changing |" "...the value that does not change..."
  assert_contains "$(printf '%s\n' "$al" | sed -n 10p)" "--□ Fall after a meal |" "...the fall after a meal..."
  assert_eq "$(printf '%s\n' "$al" | wc -l | tr -d ' ')" "10" "...and nothing else (the sounds are in Settings)"
  assert_contains "$(plug FK_NO_RENDER=1 ALERT_HIGH_ON=1 ALERT_LOW_ON=0)" "--■ High glucose" "the switches follow the settings"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=pl)" "--■ Niska glikemia |" "Polish"
  printf 'LLU_EMAIL=x@y.z\n' > "$SB/conf"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_HIGH_ON; assert_contains "$(cat "$SB/conf")" "ALERT_HIGH_ON=1" "the high alert is switched on from the menu"
  plug LLU_CONFIG="$SB/conf" -- --toggle ALERT_LOW_ON; assert_contains "$(cat "$SB/conf")" "ALERT_LOW_ON=0" "the low one off"
  assert_not_contains "$(plug FK_NO_RENDER=1)" "--■ Weekly and monthly report" "the reports are not among the alerts"
}

test_reports_menu_has_the_automatic_reports() {
  local out rp
  mkdir -p "$BASE/log"
  out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  rp=$(printf '%s\n' "$out" | awk '/^Reports \| /{a=1; next} a&&/^[^-]/{exit} a&&/^--[^-]/{print}')
  assert_contains "$rp" "--□ Weekly and monthly report | shell=$SB/plugin.sh param1=--toggle param2=REPORT_AUTO" "Reports ends with the weekly and monthly report, off by default..."
  assert_contains "$(printf '%s\n' "$rp" | tail -1)" "--□ Report after a sensor change | shell=$SB/plugin.sh param1=--toggle param2=SENSOR_REPORT_ON" "...and the report after a sensor change"
}

test_meal_words_from_the_notes() {
  mkdir -p "$BASE/log"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Kawka wypita\n2,2026-01-01,09:00,Meal\n3,2026-01-01,10:00,Exercise\n4,2026-01-01,11:00,Śniadanie: jajka\n5,2026-01-01,12:00,a;b|c\n' > "$BASE/log/notes.csv"
  local out; out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_contains "$out" "----Count as a meal | shell=/usr/bin/true terminal=false" "More… has a list of words to count as meals..."
  assert_contains "$out" "------kawka | shell=$SB/plugin.sh param1=--meal-word param2=kawka terminal=false refresh=true" "...the first word of a note that is no meal word yet..."
  assert_not_contains "$out" "param2=meal " "...not a meal word that is one already"
  assert_not_contains "$out" "param2=exercise" "...nor an activity word"
  assert_not_contains "$out" "param1=--meal-word param2=a;b" "...nor a word the config file cannot hold"
  assert_contains "$(plug FK_NO_RENDER=1 LOG_ENABLED=1 LANG_CODE=pl)" "Licz jako posiłek" "in Polish"
  printf 'LLU_EMAIL=x@y.z\n' > "$SB/conf"
  plug LLU_CONFIG="$SB/conf" -- --meal-word kawka; assert_eq "$?" "0" "a click adds the word"
  assert_contains "$(cat "$SB/conf")" "MEAL_WORDS_EXTRA=kawka" "to MEAL_WORDS_EXTRA in the config file (the list of the language is not copied there)"
  assert_not_contains "$(cat "$SB/conf")" "MEAL_WORDS=" "so it does not take the place of that list"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1 LOG_ENABLED=1)" "🍎 Kawka wypita" "and the note has the apple from now on"
  assert_not_contains "$(plug LLU_CONFIG="$SB/conf" FK_NO_RENDER=1 LOG_ENABLED=1)" "param1=--meal-word param2=kawka" "and is not offered again"
  plug LLU_CONFIG="$SB/conf" LANG_CODE=pl -- --meal-word ciastko >/dev/null
  plug LLU_CONFIG="$SB/conf" -- --meal-word "śledź"; assert_eq "$?" "0" "a word with Polish letters is written too"
  assert_contains "$(cat "$SB/conf")" "MEAL_WORDS_EXTRA=kawka;ciastko;śledź" "as it is"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --meal-word 'a;b' 2>&1)" "not a word for meals" "a word with a semicolon is refused"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --meal-word 'ab' 2>&1)" "not a word for meals" "so is a short one"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --meal-word 'x"y z' 2>&1)" "not a word for meals" "and quotes and spaces"
  assert_eq "$(grep -c '^MEAL_WORDS_EXTRA=' "$SB/conf")" "1" "one MEAL_WORDS_EXTRA line in the file"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" LANG_CODE=pl FK_NO_RENDER=1 LOG_ENABLED=1)" "🍎 Posiłek" "and the meal words of another language still count (the preset Posiłek has its apple in Polish)"
  plug LLU_CONFIG="$SB/conf" LOG_ENABLED=1 -- --note "Kawka z mlekiem" >/dev/null
  assert_contains "$(plug LLU_CONFIG="$SB/conf" LANG_CODE=pl FK_NO_RENDER=1 LOG_ENABLED=1)" "🍎 Kawka z mlekiem" "...and the word that was added too"
  assert_eq "$(stat -f %Lp "$SB/conf")" "600" "the config file stays private"
}

test_the_list_of_words_can_be_cleared() {
  mkdir -p "$BASE/log"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Kawka wypita\n2,2026-01-01,09:00,Ciasto domowe\n' > "$BASE/log/notes.csv"
  local out; out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_contains "$out" "------Clear list | shell=$SB/plugin.sh param1=--meal-word param2=--clear terminal=false refresh=true" "the list ends with Clear list"
  assert_contains "$out" "------kawka |" "the words are there..."
  plug LOG_ENABLED=1 -- --meal-word --clear; assert_eq "$?" "0" "Clear list works"
  assert_eq "$(cat "$C/mealwords.cleared")" "3" "it remembers how long the notes file is"
  out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_contains "$out" "----Count as a meal | shell=/usr/bin/true terminal=false" "...the submenu stays..."
  assert_contains "$out" "------No words yet: they come from your notes | shell=/usr/bin/true terminal=false" "...and says that there are no words yet"
  assert_not_contains "$out" "param1=--meal-word param2=--clear" "...with nothing left to clear"
  assert_eq "$(wc -l < "$BASE/log/notes.csv" | tr -d ' ')" "3" "the notes themselves are untouched"
  printf '4,2026-01-02,08:00,Zupa pomidorowa\n' >> "$BASE/log/notes.csv"
  out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1)
  assert_contains "$out" "------zupa |" "a note written after that gives a word again..."
  assert_not_contains "$out" "------kawka |" "...and the old ones do not come back"
  assert_contains "$(plug FK_NO_RENDER=1 LOG_ENABLED=1 LANG_CODE=pl)" "------Wyczyść listę" "Polish"
}

test_coffee_link_in_tools() {
  local out; out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "--☕ Buy me a coffee | href=https://buycoffee.to/gdanecki" "Tools has a link to say thanks (it only opens a page)"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=pl)" "--☕ Postaw kawę | href=https://buycoffee.to/gdanecki" "Postaw kawę in Polish"
  assert_eq "$(printf '%s\n' "$out" | grep -A1 'Buy me a coffee' | tail -1 | cut -c1-23)" "--About / documentation" "right before About"
  assert_not_contains "$(printf '%s\n' "$out" | grep 'Buy me a coffee')" "shell=" "and starts nothing"
}

test_more_lists_in_settings() {
  local out
  out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "----Night low limit: off | shell=/usr/bin/true" "Settings has a list for the night low limit, off by default..."
  assert_contains "$out" "------■ off | shell=$SB/plugin.sh param1=--set param2=ALERT_LOW_NIGHT param3=0 terminal=false refresh=true" "...with off checked..."
  assert_contains "$out" "------□ 90 mg/dL | shell=$SB/plugin.sh param1=--set param2=ALERT_LOW_NIGHT param3=90" "...and the values to choose"
  assert_contains "$out" "----Training limit: 100 mg/dL |" "the training limit with its value"
  assert_contains "$out" "------■ 100 mg/dL | shell=$SB/plugin.sh param1=--set param2=TRAINING_LOW param3=100" "...checked"
  assert_contains "$out" "----Quiet hours: off | shell=/usr/bin/true" "quiet hours: off by default"
  assert_contains "$out" "------□ 22:00-07:00 | shell=$SB/plugin.sh param1=--set param2=QUIET_HOURS param3=22:00-07:00" "...with usual ranges"
  assert_contains "$out" "----Repeat alerts every: 15 min |" "the minutes between two alerts"
  assert_contains "$out" "------■ 15 min | shell=$SB/plugin.sh param1=--set param2=ALERT_REPEAT_MIN param3=15" "...15 checked"
  assert_contains "$out" "----Goal for time in range: 70% |" "the goal"
  assert_contains "$out" "------□ 80% | shell=$SB/plugin.sh param1=--set param2=TIR_TARGET param3=80" "...with 50 to 90"
  out=$(plug FK_NO_RENDER=1 ALERT_LOW_NIGHT=90 QUIET_HOURS=22:00-07:00 TRAINING_LOW=110 ALERT_REPEAT_MIN=30 TIR_TARGET=80)
  assert_contains "$out" "----Night low limit: 90 mg/dL |" "what is set is in the title..."
  assert_contains "$out" "------■ 90 mg/dL | shell=$SB/plugin.sh param1=--set param2=ALERT_LOW_NIGHT" "...and checked"
  assert_contains "$out" "----Quiet hours: 22:00-07:00 |" "quiet hours too"
  assert_contains "$out" "----Training limit: 110 mg/dL |" "the training limit"
  assert_contains "$out" "----Repeat alerts every: 30 min |" "the repeat"
  assert_contains "$out" "----Goal for time in range: 80% |" "and the goal"
  assert_contains "$(plug FK_NO_RENDER=1 QUIET_HOURS='23:00-06:30;12:00-13:00')" "----Quiet hours: 23:00-06:30;12:00-13:00 |" "quiet hours that are not in the list are shown as they are"
  assert_contains "$(plug FK_NO_RENDER=1 GLUCOSE_UNIT=mmol)" "------■ 5.6 mmol/L | shell=$SB/plugin.sh param1=--set param2=TRAINING_LOW param3=5.6" "in mmol/L the limits are mmol/L (the default 100 mg/dL is 5.6 and checked)"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=pl)" "----Dolny limit nocny: wyłączone |" "Polish"
}

test_night_hours() {
  local out
  out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "----Night hours: 00:00-06:00 | shell=/usr/bin/true" "the hours of the night are a list, with the default shown..."
  assert_contains "$out" "------■ 00:00-06:00 | shell=$SB/plugin.sh param1=--set param2=NIGHT_HOURS param3=0-6" "...and checked"
  assert_contains "$out" "------□ 22:00-06:00 | shell=$SB/plugin.sh param1=--set param2=NIGHT_HOURS param3=22-6" "with usual nights to choose"
  assert_contains "$(plug FK_NO_RENDER=1 NIGHT_START=23 NIGHT_END=7)" "----Night hours: 23:00-07:00 |" "what is set is in the title"
  printf '# my settings\nLLU_EMAIL=x@y.z\nNIGHT_START=1\n' > "$SB/conf"
  plug LLU_CONFIG="$SB/conf" -- --set NIGHT_HOURS 22-6; assert_eq "$?" "0" "a night is chosen"
  assert_contains "$(cat "$SB/conf")" "NIGHT_START=22" "the start is written in place of the old one"
  assert_contains "$(cat "$SB/conf")" "NIGHT_END=6" "and the end is added"
  assert_eq "$(grep -c '^NIGHT_START=' "$SB/conf")" "1" "one line each"
  local e
  for e in 5-5 24-3 x-y 22 22-6-7 '' '1-2;3-4'; do
    assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set NIGHT_HOURS "$e" 2>&1)" "not hours of the night" "'$e' is refused"
  done
  assert_contains "$(cat "$SB/conf")" "NIGHT_START=22" "and nothing changed by the refusals"
  assert_eq "$(stat -f %Lp "$SB/conf")" "600" "the config file stays private"
}

test_set_rules() {
  printf '# my settings\nLLU_EMAIL=x@y.z\nGLUCOSE_LOW=70\nGLUCOSE_HIGH=180\n' > "$SB/conf"
  local c="LLU_CONFIG=$SB/conf" e
  plug "$c" -- --set QUIET_HOURS 22:00-07:00; assert_contains "$(cat "$SB/conf")" "QUIET_HOURS=22:00-07:00" "quiet hours from the list are written"
  plug "$c" -- --set QUIET_HOURS off
  assert_eq "$(grep -c '^QUIET_HOURS=$' "$SB/conf")" "1" "off empties them"
  e=$(plug "$c" -- --set QUIET_HOURS '25:00-06:00' 2>&1); assert_contains "$e" "not a range of hours" "an hour that does not exist is refused"
  e=$(plug "$c" -- --set QUIET_HOURS '22:00-22:00' 2>&1); assert_contains "$e" "not a range of hours" "so is an empty range"
  e=$(plug "$c" -- --set QUIET_HOURS '22:00-07:00;x' 2>&1); assert_contains "$e" "not a range of hours" "and a list (the file takes that by hand)"
  plug "$c" -- --set ALERT_REPEAT_MIN 30; assert_contains "$(cat "$SB/conf")" "ALERT_REPEAT_MIN=30" "the minutes are written"
  e=$(plug "$c" -- --set ALERT_REPEAT_MIN 0 2>&1); assert_contains "$e" "not a number from 1 to 1440" "0 minutes is refused"
  e=$(plug "$c" -- --set ALERT_REPEAT_MIN 'x' 2>&1); assert_contains "$e" "not a number" "and so is text"
  plug "$c" -- --set TIR_TARGET 0; assert_contains "$(cat "$SB/conf")" "TIR_TARGET=0" "a goal of 0 (none) is allowed"
  e=$(plug "$c" -- --set TIR_TARGET 101 2>&1); assert_contains "$e" "not a number from 0 to 100" "a goal above 100 is not"
  plug "$c" -- --set TRAINING_LOW 110; assert_contains "$(cat "$SB/conf")" "TRAINING_LOW=110" "a training limit below the high one"
  plug "$c" -- --set TRAINING_LOW 0; assert_contains "$(cat "$SB/conf")" "TRAINING_LOW=0" "or 0 (off)"
  e=$(plug "$c" -- --set TRAINING_LOW 200 2>&1); assert_contains "$e" "must be below the high limit" "not above it"
  plug "$c" -- --set ALERT_HIGH_NIGHT 200; assert_contains "$(cat "$SB/conf")" "ALERT_HIGH_NIGHT=200" "a night high limit above the low one"
  e=$(plug "$c" -- --set ALERT_HIGH_NIGHT 60 2>&1); assert_contains "$e" "must be above the low limit" "not below it"
  e=$(plug "$c" -- --set GLUCOSE_LOW 0 2>&1); assert_contains "$e" "not a valid limit" "the main limits cannot be 0"
  e=$(plug "$c" -- --set NOPE x 2>&1); assert_contains "$e" "usage: --set GLUCOSE_UNIT|GLUCOSE_LOW|GLUCOSE_HIGH|ALERT_LOW_NIGHT|ALERT_HIGH_NIGHT|TRAINING_LOW|ALERT_REPEAT_MIN|TIR_TARGET|QUIET_HOURS|NIGHT_HOURS|LANG_CODE|ALERT_SOUND|ALERT_SOUND_LOW|ALERT_SOUND_HIGH|ALERT_SOUND_URGENT VALUE" "the use lists what can be set, from the table"
  e=$(plug "$c" -- --set ALERT_LOW_ON 1 2>&1); assert_contains "$e" "usage: --set" "a switch is not set but toggled"
  e=$(plug "$c" -- --toggle GLUCOSE_LOW 2>&1); assert_contains "$e" "usage: --toggle LOG_ENABLED|MENUBAR_CHART" "and a limit is not toggled"
  plug "$c" -- --toggle UPDATE_CHECK_ON; assert_contains "$(cat "$SB/conf")" "UPDATE_CHECK_ON=1" "the update check is a switch"
  assert_eq "$(stat -f %Lp "$SB/conf")" "600" "the config file stays private"
}

test_listen_to_the_sounds() {
  local set
  set=$(plug FK_NO_RENDER=1)
  assert_contains "$set" "----Listen (without choosing) | shell=/usr/bin/true terminal=false" "the sounds have a Listen list..."
  assert_contains "$set" "------Glass | shell=$SB/plugin.sh param1=--play param2=Glass terminal=false" "...that only plays (no refresh, no setting)"
  assert_not_contains "$set" "param1=--play param2=none" "silence is not played"
  rm -f "$SB/afplay.log"
  plug LLU_CONFIG="$SB/conf" -- --play Hero; assert_eq "$?" "0" "--play plays a sound"
  settle; assert_contains "$(cat "$SB/afplay.log")" "afplay /System/Library/Sounds/Hero.aiff" "once"
  assert_no_file "$SB/conf" "and writes nothing"
  assert_contains "$(plug -- --play '../x' 2>&1)" "not a sound" "a path is refused"
  assert_contains "$(plug LANG_CODE=pl FK_NO_RENDER=1)" "----Posłuchaj (bez wyboru)" "in Polish"
}

test_language_list() {
  local out
  out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "--Language: English | shell=/usr/bin/true terminal=false" "Settings has Language, with the language in use..."
  assert_contains "$out" "----□ Automatic (from macOS) | shell=$SB/plugin.sh param1=--set param2=LANG_CODE param3=auto terminal=false refresh=true" "...Automatic..."
  assert_contains "$out" "----■ English | shell=$SB/plugin.sh param1=--set param2=LANG_CODE param3=en" "...every installed translation by its own name, the one that is set checked..."
  assert_contains "$out" "----□ Polski | shell=$SB/plugin.sh param1=--set param2=LANG_CODE param3=pl" "...and the others not"
  out=$(plug FK_NO_RENDER=1 LANG_CODE=pl)
  assert_contains "$out" "--Język: Polski |" "in Polish"
  assert_contains "$out" "----■ Polski |" "Polski is the one that is set"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE= )" "----■ Automatic (from macOS) |" "with no LANG_CODE the automatic entry is checked"
  printf 'T_LANG_NAME="Deutsch"\n' > "$BASE/i18n/de.lang"; printf '# no name\n' > "$BASE/i18n/fr.lang"; printf 'T_LANG_NAME="x"\n' > "$BASE/i18n/xx1.lang"; printf 'T_LANG_NAME="x"\n' > "$BASE/i18n/Bad.lang"
  out=$(plug FK_NO_RENDER=1)
  assert_contains "$out" "----□ Deutsch | shell=$SB/plugin.sh param1=--set param2=LANG_CODE param3=de" "a translation that is installed is listed by the name in its file..."
  assert_contains "$out" "----□ fr |" "...or by its code when the file has no name"
  assert_not_contains "$out" "param3=Bad" "a file whose name is not a language code is not listed"
  assert_not_contains "$out" "param3=xx1" "(digits are no code either)"
  rm -f "$BASE/i18n/de.lang" "$BASE/i18n/es.lang" "$BASE/i18n/fr.lang" "$BASE/i18n/xx1.lang" "$BASE/i18n/Bad.lang" "$BASE/i18n/pl.lang"
  assert_not_contains "$(plug FK_NO_RENDER=1)" "Language:" "with only one translation there is no choice and no Language entry"
}

test_language_is_set_from_the_menu() {
  printf '# my settings\nLLU_EMAIL=x@y.z\n' > "$SB/conf"
  plug LLU_CONFIG="$SB/conf" -- --set LANG_CODE pl; assert_eq "$?" "0" "an installed translation is chosen"
  assert_contains "$(cat "$SB/conf")" "LANG_CODE=pl" "and written"
  plug LLU_CONFIG="$SB/conf" -- --set LANG_CODE auto
  assert_eq "$(grep -c '^LANG_CODE=$' "$SB/conf")" "1" "Automatic empties it"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set LANG_CODE fr 2>&1)" "no such language installed: fr" "a translation that is not there is refused"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set LANG_CODE '../en' 2>&1)" "no such language installed" "so is a path"
  assert_eq "$(grep -c '^LANG_CODE=' "$SB/conf")" "1" "still one line in the file"
  assert_eq "$(stat -f %Lp "$SB/conf")" "600" "the config file stays private"
}

test_set_command() {
  printf '# my settings\nGLUCOSE_LOW=65\nGLUCOSE_HIGH=200\nALERT_RATE=3\nALERT_LOW_NIGHT=0\n' > "$SB/conf"
  plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_LOW 75; assert_eq "$?" "0" "a limit from the list is written"
  assert_contains "$(cat "$SB/conf")" "GLUCOSE_LOW=75" "in the file"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_LOW 250 2>&1)" "the limit must be below the high limit" "a low limit above the high one is refused"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_HIGH 70 2>&1)" "the limit must be above the low limit" "and the other way round"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_LOW 5 2>&1)" "not a valid limit" "an implausible number is refused"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_LOW 'x;y' 2>&1)" "not a valid limit" "so is text"
  assert_contains "$(cat "$SB/conf")" "GLUCOSE_LOW=75" "nothing changed by the refusals"
  plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_UNIT mmol; assert_eq "$?" "0" "the unit is switched"
  assert_contains "$(cat "$SB/conf")" "GLUCOSE_UNIT=mmol" "in the file"
  assert_contains "$(cat "$SB/conf")" "GLUCOSE_LOW=4.2" "and the limits in the file follow it (75 mg/dL = 4.2 mmol/L)"
  assert_contains "$(cat "$SB/conf")" "GLUCOSE_HIGH=11.1" "(200 mg/dL = 11.1 mmol/L)"
  assert_contains "$(cat "$SB/conf")" "ALERT_RATE=0.2" "the rate too"
  assert_contains "$(cat "$SB/conf")" "ALERT_LOW_NIGHT=0" "a 0 stays 0"
  plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_UNIT mgdl >/dev/null
  assert_contains "$(cat "$SB/conf")" "GLUCOSE_LOW=76" "and back (4.2 mmol/L is 76 mg/dL)"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set GLUCOSE_UNIT feet 2>&1)" "usage: --set GLUCOSE_UNIT mgdl|mmol" "no other unit"
  plug LLU_CONFIG="$SB/conf" -- --set ALERT_SOUND_HIGH Glass; assert_eq "$?" "0" "a sound is chosen"
  assert_contains "$(cat "$SB/conf")" "ALERT_SOUND_HIGH=Glass" "in the file"
  settle; assert_contains "$(cat "$SB/afplay.log")" "afplay /System/Library/Sounds/Glass.aiff" "and played once as a sample"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set ALERT_SOUND_HIGH '../x' 2>&1)" "not a sound" "a path is not a sound"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set ALERT_SOUND_HIGH 'Glass Hero' 2>&1)" "not a sound" "nor two"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" -- --set NOPE x 2>&1)" "usage: --set GLUCOSE_UNIT|" "other settings are not set this way"
  assert_eq "$(stat -f %Lp "$SB/conf")" "600" "the config file stays private"
}

# --- menu actions ----------------------------------------------------------------------------------
test_unsafe_paths_hide_file_actions() {
  mkdir -p "$SB/odd dir"
  local out; out=$(plug CGM_HOME="$SB/odd dir/base")
  assert_not_contains "$out" "Open configuration" "a working directory with a space: no 'open configuration'"
  assert_not_contains "$out" "Forget session" "…and no 'forget session'"
  assert_contains "$out" "About / documentation" "harmless entries stay"
  cp "$SB/plugin.sh" "$SB/odd dir/plugin.sh"
  out=$(env -i HOME="$H" PATH="$SB/bin:$ORIG_PATH" SB="$SB" LLU_EMAIL=x@y.z LANG_CODE=en /bin/bash "$SB/odd dir/plugin.sh")
  assert_not_contains "$out" "Snooze alerts" "a script path with a space: no snooze entries"
  assert_not_contains "$out" "param1=--report" "…and no report entries"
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

test_recent_notes_are_one_click_notes_in_a_submenu() {
  mkdir -p "$BASE/log"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Coffee\n2,2026-01-01,09:00,Meal\n3,2026-01-01,10:00,Walk 20\n4,2026-01-01,11:00,Coffee\n5,2026-01-01,12:00,bad"quote\n6,2026-01-01,13:00,Tea\n' > "$BASE/log/notes.csv"
  local out ln; out=$(plug LOG_ENABLED=1)
  ln=$(printf '%s\n' "$out" | grep -n '^--Recent | ' | head -1 | cut -d: -f1)
  assert_match "$ln" '^[0-9]+$' "there is a Recent submenu in Notes"
  assert_contains "$out" '--Recent | shell=/usr/bin/true terminal=false' "not greyed out"
  assert_contains "$(printf '%s\n' "$out" | sed -n "$((ln + 1))p")" '----Tea | shell=' "the newest note is first, one level deeper (four dashes)"
  assert_contains "$out" 'param1=--note param2="Tea" terminal=false' "it saves its own text"
  assert_contains "$out" '----Coffee | shell=' "an earlier note"
  assert_contains "$out" '----💪 Walk 20 | shell=' "three in all, with the flexed arm on the activity"
  assert_contains "$out" 'param2="Walk 20" terminal=false' "which is not in the saved text"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^----Coffee')" "1" "a note written twice is offered once"
  assert_not_contains "$out" "----🍎 Meal" "a preset is not offered twice"
  assert_not_contains "$out" 'bad' "and a note that is not safe in a menu parameter is left out"
  assert_not_contains "$out" '----note |' "the header of the file is not a note"
  assert_not_contains "$out" "Again:" "the old Again: entries are gone"
  assert_eq "$(printf '%s\n' "$(plug LOG_ENABLED=1 NOTE_RECENT=1)" | grep -c '^----.*param1=--note param2=\"')" "1" "NOTE_RECENT limits the number"
  assert_not_contains "$(plug LOG_ENABLED=1 NOTE_RECENT=0)" "--Recent" "0 leaves no submenu"
  rm -f "$BASE/log/notes.csv"
  assert_not_contains "$(plug LOG_ENABLED=1)" "--Recent" "no note, no submenu"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Tea\n' > "$BASE/log/notes.csv"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "--Ostatnie | shell=/usr/bin/true" "Polish"
}

test_symbols_in_front_of_notes() {
  mkdir -p "$BASE/log"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,breakfast and insulin 4\n2,2026-01-01,09:00,gym then lunch\n3,2026-01-01,10:00,Dose 3\n4,2026-01-01,11:00,plain\n' > "$BASE/log/notes.csv"
  local out; out=$(plug LOG_ENABLED=1 NOTE_RECENT=5)
  assert_contains "$out" '----🍎💉 breakfast and insulin 4 | shell=' "a meal and insulin together: the apple, then the syringe"
  assert_contains "$out" '----🍎💪 gym then lunch | shell=' "a meal and activity: the apple, then the arm"
  assert_contains "$out" '----💉 Dose 3 | shell=' "insulin alone"
  assert_contains "$out" '----plain | shell=' "no symbol for a note about nothing in particular"
  assert_contains "$out" 'param2="breakfast and insulin 4" terminal=false' "the saved text has no symbols"
  out=$(plug LOG_ENABLED=1 NOTE_PRESETS='Snack;Bike;Bolus;Other' INSULIN_WORDS=bolus MEAL_WORDS=snack ACTIVITY_WORDS=bike)
  assert_contains "$out" '--🍎 Snack | shell=' "own presets get the symbols of the word lists..."
  assert_contains "$out" '--💪 Bike | shell=' "...own lists"
  assert_contains "$out" '--💉 Bolus | shell=' "insulin too"
  assert_contains "$out" '--Other | shell=' "and none without a match"
  out=$(plug LOG_ENABLED=1 INSULIN_WORDS= )
  assert_contains "$out" '--Insulin | shell=' "an empty INSULIN_WORDS leaves insulin without its syringe"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" '--💪 Wysiłek | shell=' "Polish: Wysiłek is activity"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" '--💉 Insulina | shell=' "Polish: Insulina is insulin"
}

test_reports_menu_nests_the_rest_in_more() {
  local out ln; mkdir -p "$BASE/log" "$BASE/report/archive"; out=$(plug LOG_ENABLED=1)
  ln=$(printf '%s\n' "$out" | grep -n '^Reports | ' | head -1 | cut -d: -f1)
  assert_contains "$(printf '%s\n' "$out" | sed -n "$((ln + 3))p")" "--More… | shell=/usr/bin/true terminal=false" "after the 7 and 14 day reports comes More…, not greyed out"
  assert_eq "$(printf '%s\n' "$out" | sed -n "$((ln + 4)),$((ln + 9))p" | grep -c '^----')" "6" "and the next six entries sit one level deeper (four dashes)"
  assert_contains "$(printf '%s\n' "$out" | sed -n "$((ln + 4))p")" "----One page for your visit (PDF) | shell=" "the one page for a visit is the first of them"
  assert_contains "$(printf '%s\n' "$out" | sed -n "$((ln + 5))p")" "----Save as PDF: last 14 days | shell=" "then the PDF"
  assert_contains "$out" "----Open saved reports | shell=/usr/bin/open" "the saved reports are in there too"
  assert_not_contains "$(printf '%s\n' "$out" | sed -n "$((ln + 1)),$((ln + 2))p")" "----" "the 7 and 14 day reports are not nested"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "--Więcej… | shell=/usr/bin/true" "Polish"
}

test_clear_recent_notes() {
  mkdir -p "$BASE/log"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Coffee\n2,2026-01-01,09:00,Tea\n' > "$BASE/log/notes.csv"
  local out ln; out=$(plug LOG_ENABLED=1)
  ln=$(printf '%s\n' "$out" | grep -n '^--Recent | ' | head -1 | cut -d: -f1)
  assert_contains "$(printf '%s\n' "$out" | sed -n "$((ln + 3))p")" '----Clear recent notes | shell=' "the last entry of Recent clears it"
  assert_contains "$out" 'param1=--note param2=--clear-recent terminal=false refresh=true' "it runs --note --clear-recent and refreshes the menu"
  plug LOG_ENABLED=1 -- --note --clear-recent >/dev/null; assert_eq "$?" "0" "clearing works"
  out=$(plug LOG_ENABLED=1)
  assert_not_contains "$out" "--Recent" "afterwards there is no Recent submenu until a new note is added..."
  assert_not_contains "$out" "Clear recent notes" "...and nothing to clear"
  assert_eq "$(wc -l < "$BASE/log/notes.csv" | tr -d ' ')" "3" "the notes themselves are still in notes.csv"
  assert_contains "$(cat "$C/recent.cleared")" "3" "what is remembered is the length of the file"
  plug LOG_ENABLED=1 FK_NOTE=Lunch -- --note >/dev/null
  out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "----🍎 Lunch | shell=" "a note added after that is offered"
  assert_not_contains "$out" "----Tea" "but not the ones from before"
  assert_not_contains "$out" "----Coffee" "or the older ones"
  plug LOG_ENABLED=1 -- --note --undo >/dev/null
  assert_not_contains "$(plug LOG_ENABLED=1)" "--Recent" "after Undo of the only new note the submenu is gone again"
  plug LOG_ENABLED=1 FK_NOTE=Walk -- --note >/dev/null
  assert_contains "$(plug LOG_ENABLED=1)" "----💪 Walk | shell=" "and a new note brings it back"
  rm -f "$BASE/log/notes.csv" "$C/recent.cleared"
  plug LOG_ENABLED=1 -- --note --clear-recent >/dev/null; assert_eq "$?" "0" "clearing with no notes at all is not an error"
  assert_not_contains "$(plug LOG_ENABLED=1)" "--Recent" "no notes, no submenu"
  assert_contains "$(plug LOG_ENABLED=0 -- --note --clear-recent 2>&1)" "Logging is off" "with logging off it says so"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Tea\n' > "$BASE/log/notes.csv"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "----Wyczyść ostatnie notatki" "Polish"
}

test_every_note_entry_refreshes_the_menu() {
  mkdir -p "$BASE/log"
  printf 'epoch,date,time,note\n1,2026-01-01,08:00,Coffee\n2,2026-01-01,09:00,Tea\n' > "$BASE/log/notes.csv"
  local out all with; out=$(plug LOG_ENABLED=1)
  all=$(printf '%s\n' "$out" | grep -c 'param1=--note')
  with=$(printf '%s\n' "$out" | grep 'param1=--note' | grep -c 'refresh=true')
  assert_eq "$all" "$with" "every entry that starts --note refreshes the menu, so a new note shows in Recent at once ($all entries)"
  assert_eq "$(( all >= 8 ))" "1" "and there are the add, earlier, presets, recent, clear and undo entries to check"
}

run_tests
finish
