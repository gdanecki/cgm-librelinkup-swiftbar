#!/bin/bash
# Basic output: the menu bar line, colours, stale / offline states, error screens, languages, units.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

test_normal_reading() {
  local out; out=$(plug)
  assert_eq "$(first_line "$out")" "120 →" "menu bar shows value and arrow"
  assert_contains "$out" "Measured: " "dropdown has the measurement line"
  assert_contains "$out" "(just now)" "a fresh reading is 'just now'"
  assert_contains "$out" "Tools" "tools submenu is present"
}

test_colours() {
  assert_eq "$(first_line "$(plug FK_VAL=55)")" "55 → | color=red" "low is red"
  assert_eq "$(first_line "$(plug FK_VAL=250)")" "250 → | color=orange" "high is orange"
  assert_eq "$(first_line "$(plug FK_VAL=70)")" "70 →" "exactly the low threshold is not low"
  assert_eq "$(first_line "$(plug FK_VAL=180)")" "180 →" "exactly the high threshold is not high"
}

test_trend_arrows() {
  local t expect=("?" "↓" "↘" "→" "↗" "↑")
  for t in 1 2 3 4 5; do
    assert_eq "$(first_line "$(plug FK_TREND=$t)")" "120 ${expect[$t]}" "TrendArrow $t is ${expect[$t]}"
  done
  assert_eq "$(first_line "$(plug FK_TREND=9)")" "120 ?" "an unknown trend becomes ?"
}

test_stale_reading() {
  local out; out=$(plug FK_AGE_MIN=15)
  assert_eq "$(first_line "$out")" "120 → ⚠️15m | color=gray" "stale reading shows its age in gray"
  assert_contains "$out" "Data may be outdated" "stale warning in the dropdown"
  out=$(plug FK_AGE_MIN=125)
  assert_contains "$(first_line "$out")" "⚠️2h" "hours are shown for long gaps"
  assert_contains "$out" "(2 h 5 min ago)" "age text in hours and minutes"
}

test_offline_uses_last_reading() {
  plug FK_VAL=133 >/dev/null
  local out; out=$(plug FK_MODE=network)
  assert_contains "$(first_line "$out")" "133 →" "offline shows the last reading"
  assert_contains "$(first_line "$out")" "⚠️offline" "and marks it offline"
  assert_contains "$out" "Cannot reach the LibreLinkUp server" "with the reason"
}

test_no_data_at_all() {
  local out; out=$(plug FK_MODE=network)
  assert_eq "$(first_line "$out")" "🩸 ?" "no reading and no cache"
  assert_contains "$out" "Cannot reach the LibreLinkUp server" "reason is shown"
  assert_contains "$out" "Tools" "tools stay available on error screens"
}

test_http_failures_show_a_reason() {
  assert_contains "$(plug FK_MODE=429)" "Too many requests" "HTTP 429"
  assert_contains "$(plug FK_MODE=500)" "LibreLinkUp server error (HTTP 500)" "HTTP 5xx"
  assert_contains "$(plug FK_MODE=noconn)" "The account follows nobody" "no connections"
  assert_no_file "$C/loginfail" "none of them triggers a sign-in back-off"
}

test_no_email_hint() {
  local out; out=$(plug LLU_EMAIL=)
  assert_eq "$(first_line "$out")" "🩸 ?" "no e-mail"
  assert_contains "$out" "Set LLU_EMAIL" "hint to set it"
}

test_bad_reading_is_rejected() {
  local out; out=$(plug FK_VAL=abc)
  assert_contains "$out" "Invalid reading from the API" "non-numeric value"
  out=$(plug 'FK_VAL=1$(touch /tmp/cgm-pwn)')
  assert_no_file /tmp/cgm-pwn "arithmetic injection through the value does not run"
  assert_contains "$out" "Invalid reading from the API" "…and is rejected"
  assert_contains "$(plug FK_FTS_RAW=garbage)" "(age unknown)" "an unparsable timestamp gives 'age unknown'"
}

test_api_text_cannot_inject_menu_parameters() {
  local out; out=$(plug 'FK_TS_RAW=x | shell=/bin/sh param1=-c')
  assert_not_contains "$out" "x | shell" "the raw Timestamp text is never printed"
  assert_match "$out" "Measured: [0-9]{2}-[0-9]{2}-[0-9]{4} [0-9:]{8} \(" "time is formatted from the parsed epoch"
}

test_languages() {
  assert_contains "$(plug LANG_CODE=pl)" "Pomiar: " "Polish"
  assert_contains "$(plug LANG_CODE=en)" "Measured: " "English"
  local out; out=$(plug LANG_CODE=pl FK_DEFAULTS_OUT=x)
  assert_contains "$out" "Pomiar: " "explicit LANG_CODE wins over detection"
  out=$(plug LANG_CODE= 'FK_DEFAULTS_OUT=(
    "pl-PL",
    "en-US"
)')
  assert_contains "$out" "Pomiar: " "language is detected from the macOS list"
  assert_file "$C/lang" "and cached"
  out=$(plug LANG_CODE=xx)
  assert_contains "$out" "invalid value of LANG_CODE ('xx')" "an unknown language is reported"
  assert_contains "$out" "Measured: " "…and English is used"
}

test_built_in_english_without_i18n_folder() {
  rm -rf "$BASE/i18n"
  local out; out=$(plug)
  assert_contains "$out" "Measured: " "labels are present"
  assert_eq "$(printf '%s\n' "$out" | grep -cE '^(-- )?\| |^: |\(\)$|^$')" "0" "no blank labels or empty rows"
  out=$(plug LANG_CODE=pl)
  assert_contains "$out" "Measured: " "another language falls back to English"
  assert_contains "$out" "Translations folder (i18n/) not found" "and says why"
  out=$(plug LANG_CODE=en)
  assert_not_contains "$out" "Translations folder" "no warning for English users"
}

test_missing_jq_is_reported() {
  local d="$SB/nojq" c p
  mkdir -p "$d"
  for c in curl date find sort awk sed cat rm mkdir mv tr tail head wc cut shasum security defaults uname open osascript afplay readlink dirname stat grep; do
    p=$(command -v "$c") && [ -x "$p" ] && ln -sf "$p" "$d/$c"
  done
  cp "$SB"/bin/* "$d/" 2>/dev/null
  local out; out=$(env -i HOME="$H" PATH="$d" SB="$SB" LLU_EMAIL=x@y.z LANG_CODE=en /bin/bash "$SB/plugin.sh")
  assert_contains "$out" "jq is not installed" "plain message instead of a misleading one"
  assert_not_contains "$out" "Invalid reading" "…not the old 'Invalid reading from the API'"
}

test_mmol_display() {
  assert_eq "$(first_line "$(plug GLUCOSE_UNIT=mmol FK_VAL=100)")" "5.6 →" "100 mg/dL is 5.6 mmol/L"
  assert_eq "$(first_line "$(plug GLUCOSE_UNIT=mmol FK_VAL=180)")" "10.0 →" "180 mg/dL is 10.0 mmol/L"
  assert_eq "$(first_line "$(plug GLUCOSE_UNIT=mmol FK_VAL=60)")" "3.3 → | color=red" "low in mmol/L"
}

test_change_since_previous_reading() {
  local t; t=$(date +%s)
  plug FK_VAL=100 NOW_FIX=$((t - 120)) FK_AGE_MIN=0 >/dev/null
  local out; out=$(plug FK_VAL=104 NOW_FIX=$((t - 60)))
  assert_contains "$out" "Change: +4 mg/dL in 1 min" "rise"
  out=$(plug FK_VAL=97 NOW_FIX=$t)
  assert_contains "$out" "Change: -7 mg/dL in 1 min" "fall"
  out=$(plug FK_VAL=97 NOW_FIX=$t)
  assert_contains "$out" "Change: -7 mg/dL in 1 min" "the same reading again keeps the change"
}

test_footer_tools() {
  local out; out=$(plug)
  assert_contains "$out" "--Open configuration | shell=/bin/sh" "open configuration"
  assert_not_contains "$out" "Refresh now" "no refresh entry: SwiftBar has its own"
  assert_contains "$out" "--About / documentation (v" "version in the footer"
  assert_contains "$out" "--Forget session and sign in again | shell=/bin/rm" "forget session (a token is cached)"
  assert_contains "$out" "Snooze alerts for 30 min" "snooze entries (the script path is absolute and safe)"
  assert_not_contains "$out" "param1=--report" "no report entries while logging is off"
  assert_not_contains "$out" "Reports |" "and no Reports menu"
  mkdir -p "$BASE/log"; out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "--Last 14 days | shell=$SB/plugin.sh param1=--report param2=14" "report entries (logging on)"
  assert_contains "$out" "--Last 30 days | shell=$SB/plugin.sh param1=--report param2=30 terminal=false" "including 30 days"
  assert_contains "$out" "Export CSV: all data" "export entries (logging on)"
  assert_contains "$out" "--Open log folder | shell=/usr/bin/open" "open the log folder"
}

test_unknown_arguments_fall_through_to_the_menu() {
  assert_eq "$(first_line "$(plug -- --bogus)")" "120 →" "an unknown option is ignored: the normal menu"
  assert_eq "$(first_line "$(plug -- --report-not 7)")" "120 →" "so is something that only starts like a mode"
  assert_eq "$(first_line "$(plug -- 7)")" "120 →" "and a bare word"
}

test_forecast_line() {
  local now=$(( $(date +%s) )) k out
  mkdir -p "$C"
  for (( k = 8; k >= 1; k-- )); do echo "$(( now - 5 - 60 * k )) $(( 150 - 3 * k ))" >> "$C/recent"; done
  out=$(plug NOW_FIX=$now FK_VAL=150 ALERT_LOW_ON=1)
  assert_contains "$out" "In 30 min: about 240 mg/dL (an estimate from the last 10 minutes) | color=orange" "a rise of 3 mg/dL per minute leads above the high limit in 30 minutes"
  assert_contains "$(plug NOW_FIX=$now FK_VAL=150 GLUCOSE_UNIT=mmol)" "In 30 min: about 13.3 mmol/L" "in mmol/L"
  assert_contains "$(plug NOW_FIX=$now FK_VAL=150 FORECAST_MIN=15)" "In 15 min: about 195 mg/dL" "another horizon"
  assert_not_contains "$(plug NOW_FIX=$now FK_VAL=150 FORECAST_MIN=0)" "In 30 min" "0 switches it off"
  assert_contains "$(plug NOW_FIX=$now FK_VAL=150 LANG_CODE=pl)" "Za 30 min: około 240 mg/dL" "Polish"
  assert_contains "$(plug NOW_FIX=$now FK_VAL=150 FORECAST_MIN=90)" "invalid value of FORECAST_MIN" "a horizon over an hour is refused"
  rm -f "$C/recent"
  for (( k = 8; k >= 1; k-- )); do echo "$(( now - 5 - 60 * k )) 150" >> "$C/recent"; done
  assert_not_contains "$(plug NOW_FIX=$now FK_VAL=150)" "In 30 min" "a flat curve has no forecast"
  rm -f "$C/recent"
  for (( k = 8; k >= 1; k-- )); do echo "$(( now - 5 - 60 * k )) $(( 150 - 3 * k ))" >> "$C/recent"; done
  assert_not_contains "$(plug NOW_FIX=$now FK_VAL=150 FK_AGE_MIN=30)" "In 30 min" "an old reading has none"
  rm -f "$C/recent"
  for (( k = 8; k >= 1; k-- )); do echo "$(( now - 5 - 60 * k )) $(( 150 - 3 * k ))" >> "$C/recent"; done
  out=$(plug NOW_FIX=$now FK_VAL=150 | grep -c "In 30 min")
  assert_eq "$out" "1" "one line"
}

run_tests
finish
