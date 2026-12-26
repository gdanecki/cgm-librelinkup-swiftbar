#!/bin/bash
# Configuration: the config file, environment overrides, validation and warnings, units, thresholds from the app.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

conf() { printf '%s\n' "$@" > "$SB/conf"; }

test_config_file_is_read_and_env_wins() {
  conf 'GLUCOSE_LOW=100' 'GLUCOSE_HIGH=140'
  assert_eq "$(first_line "$(plug LLU_CONFIG=$SB/conf FK_VAL=90)")" "90 → | color=red" "GLUCOSE_LOW from the file"
  assert_eq "$(first_line "$(plug LLU_CONFIG=$SB/conf FK_VAL=150)")" "150 → | color=orange" "GLUCOSE_HIGH from the file"
  assert_eq "$(first_line "$(plug LLU_CONFIG=$SB/conf GLUCOSE_LOW=50 FK_VAL=90)")" "90 →" "an environment variable beats the file"
}

test_config_syntax_is_forgiving_but_safe() {
  printf 'GLUCOSE_LOW = "100"  \r\n# a comment\r\n\r\n  GLUCOSE_HIGH=%s\r\n' "'140'" > "$SB/conf"
  assert_eq "$(first_line "$(plug LLU_CONFIG=$SB/conf FK_VAL=90)")" "90 → | color=red" "quotes, spaces and CRLF are handled"
  conf 'GLUCOSE_LOW=$(touch /tmp/cgm-pwn2)' 'LLU_EMAIL=`touch /tmp/cgm-pwn3`'
  plug LLU_CONFIG=$SB/conf >/dev/null
  assert_no_file /tmp/cgm-pwn2 "command substitution in a value is not executed"
  assert_no_file /tmp/cgm-pwn3 "backticks are not executed either"
}

test_night_limits_of_zero_are_not_a_mistake() {
  local out; out=$(plug FK_NO_RENDER=1 ALERT_LOW_NIGHT=0 ALERT_HIGH_NIGHT=0 TRAINING_LOW=0)
  assert_not_contains "$out" "Config:" "a 0 is how the setup writes \"the same as by day\": no warning"
  assert_contains "$(plug FK_NO_RENDER=1 ALERT_LOW_NIGHT=abc)" "invalid value of ALERT_LOW_NIGHT ('abc')" "a word is still one"
}

test_config_warnings_are_shown() {
  conf 'GLUCOSE_LOWW=60' 'this is garbage' 'GLUCOSE_LOW=abc' 'ALERT_LOW_ON=maybe' 'LLU_REGION=mars' 'ALERT_NODATA_MIN=3' 'MENUBAR_STYLE=banana' 'LLU_CLIENT_VERSION=4;rm'
  local out; out=$(plug LLU_CONFIG=$SB/conf)
  assert_contains "$out" "Configuration warnings (8)" "all problems are counted"
  assert_contains "$out" "unknown setting GLUCOSE_LOWW" "unknown key"
  assert_contains "$out" "line 2 is not KEY=value" "malformed line, with its number"
  assert_contains "$out" "invalid value of GLUCOSE_LOW ('abc'), using default 70" "invalid number shows the default"
  assert_contains "$out" "invalid value of ALERT_LOW_ON ('maybe'), using default 1" "invalid flag"
  assert_contains "$out" "invalid value of LLU_REGION ('mars')" "invalid region"
  assert_contains "$out" "ALERT_NODATA_MIN=3 is below STALE_MIN, raised to 10" "no-data alert not before staleness"
  assert_contains "$out" "invalid value of MENUBAR_STYLE ('banana')" "invalid menu bar style"
  assert_contains "$out" "invalid value of LLU_CLIENT_VERSION" "invalid client version"
  assert_not_contains "$(plug)" "Configuration warnings" "a clean config shows no warnings"
}

test_values_are_sanitised() {
  conf 'GLUCOSE_LOW=a|b|shell=/bin/sh'
  local out; out=$(plug LLU_CONFIG=$SB/conf)
  assert_not_contains "$out" "a|b" "a pipe in a warned value cannot start menu parameters"
  out=$(plug GLUCOSE_LOW=99999999999999999999 ALERT_REPEAT_MIN=99999999999999999999)
  assert_eq "$(first_line "$out")" "120 →" "huge numbers do not overflow the arithmetic"
  assert_contains "$out" "invalid value of GLUCOSE_LOW" "…they are reported"
}

test_range_warning() {
  assert_contains "$(plug GLUCOSE_LOW=150 GLUCOSE_HIGH=100)" "GLUCOSE_LOW (150) should be lower than GLUCOSE_HIGH (100)" "inverted thresholds"
}

test_units_and_thresholds() {
  assert_eq "$(first_line "$(plug GLUCOSE_UNIT=mmol GLUCOSE_LOW=4.5 FK_VAL=80)")" "4.4 → | color=red" "mmol threshold 4.5 = 81 mg/dL"
  assert_eq "$(first_line "$(plug GLUCOSE_UNIT=mmol GLUCOSE_LOW=4.5 FK_VAL=82)")" "4.6 →" "just above it"
  local out; out=$(plug GLUCOSE_UNIT=mmol GLUCOSE_LOW=70 GLUCOSE_HIGH=180)
  assert_contains "$out" "invalid value of GLUCOSE_LOW ('70'), using default 3.9" "mg/dL numbers left in mmol mode are rejected"
  assert_contains "$out" "invalid value of GLUCOSE_HIGH ('180'), using default 10.0" "…both of them"
  out=$(plug GLUCOSE_LOW=3.9 GLUCOSE_HIGH=10)
  assert_contains "$out" "invalid value of GLUCOSE_LOW ('3.9'), using default 70" "mmol numbers left in mg/dL mode are rejected"
  assert_contains "$(plug GLUCOSE_LOW=4)" "invalid value of GLUCOSE_LOW ('4')" "an implausibly small number too"
  assert_not_contains "$(plug GLUCOSE_UNIT=mmol ALERT_HYST=0.3)" "Configuration warnings" "hysteresis 0.3 mmol/L is fine"
  assert_contains "$(plug ALERT_HYST=300)" "invalid value of ALERT_HYST ('300')" "hysteresis 300 is not"
  assert_contains "$(plug GLUCOSE_UNIT=banana)" "invalid value of GLUCOSE_UNIT ('banana'), using default mgdl" "unknown unit"
}

test_flags_accept_several_spellings() {
  local v
  for v in 0 false no off FALSE; do
    assert_eq "$(alerts_enabled "$v")" "no alert" "ALERT_LOW_ON=$v is off"
  done
  for v in 1 true yes on TRUE; do
    assert_eq "$(alerts_enabled "$v")" "alert" "ALERT_LOW_ON=$v is on"
  done
}
alerts_enabled() {
  rm -f "$SB/alerts.log" "$C"/alert.*
  plug ALERT_LOW_ON="$1" FK_VAL=50 >/dev/null; ALERT_WAIT=0.4 alerts >/dev/null
  [ -s "$SB/alerts.log" ] && echo alert || echo "no alert"
}

test_thresholds_follow_the_app() {
  local out
  out=$(plug ACCOUNT_TARGETS=1 FK_TLOW=75 FK_THIGH=170 FK_VAL=72)
  assert_eq "$(first_line "$out")" "72 →" "first run: defaults 70/180 apply"
  assert_eq "$(cat "$C/targets")" "75 170" "the app's range is remembered"
  assert_eq "$(first_line "$(plug ACCOUNT_TARGETS=1 FK_VAL=72)")" "72 → | color=red" "next run: 72 is below the app's 75"
  assert_eq "$(first_line "$(plug ACCOUNT_TARGETS=1 FK_VAL=175)")" "175 → | color=orange" "175 is above the app's 170"
  assert_eq "$(first_line "$(plug ACCOUNT_TARGETS=1 GLUCOSE_LOW=70 GLUCOSE_HIGH=180 FK_VAL=72)")" "72 →" "explicit values win"
  assert_eq "$(first_line "$(plug ACCOUNT_TARGETS=0 FK_VAL=72)")" "72 →" "ACCOUNT_TARGETS=0 ignores the app"
  plug ACCOUNT_TARGETS=1 FK_TLOW=80 FK_THIGH=160 >/dev/null
  assert_eq "$(cat "$C/targets")" "80 160" "a changed range is followed"
  plug ACCOUNT_TARGETS=1 FK_TLOW=200 FK_THIGH=100 >/dev/null
  plug ACCOUNT_TARGETS=1 FK_TLOW=5 FK_THIGH=9000 >/dev/null
  assert_eq "$(cat "$C/targets")" "80 160" "nonsense from the API is ignored"
  echo "abc 999" > "$C/targets"
  assert_eq "$(first_line "$(plug ACCOUNT_TARGETS=1 FK_VAL=72)")" "72 →" "a corrupt cache falls back to 70/180"
}

test_custom_working_directory() {
  rm -f "$C/token"
  local out; out=$(plug CGM_HOME="$SB/other")
  assert_eq "$(first_line "$out")" "120 →" "works from another CGM_HOME (it signs in there)"
  assert_file "$SB/other/cache/token" "the token is kept in the custom directory"
}

# --- the first-run setup ----------------------------------------------------------------------------------------------------
setup_answers() { printf '%s\n' "$@" > "$SB/answers"; }       # setup_answers EMAIL REGION [PASSWORD_IN_TERMINAL]: the dialogs of the setup, in the order they are asked
test_setup_writes_the_answers_to_the_config_file() {
  local conf="$SB/conf"
  setup_answers me@example.com de No
  plug LLU_CONFIG="$conf" FK_NO_PASSWORD=1 -- --setup; assert_eq "$?" "0" "the setup finishes"
  assert_eq "$(cat "$conf")" "# LibreLinkUp plugin settings (written by the setup; see config.example in the repository for every setting)
LLU_EMAIL=me@example.com
LLU_REGION=de" "a new config file with the two answers (the rest is chosen in the Settings and Alerts menus)"
  assert_eq "$(stat -f %Lp "$conf")" "600" "private"
  assert_contains "$(cat "$SB/dialog.log")" "The e-mail address of your LibreLinkUp (follower) account:" "the dialogs ask in English"
  assert_not_contains "$(cat "$SB/dialog.log")" "Unit for the glucose" "and no question that the menu answers (the unit, the language, the alerts, the limits)"
  local out; out=$(plug LLU_CONFIG="$conf" LLU_EMAIL= -- 2>&1)
  assert_not_contains "$out" "Configuration warnings" "the plugin accepts what the setup wrote"
  assert_no_file "$SB/terminal.log" "and Terminal was not opened (the answer was No)"
}

test_setup_keeps_the_other_lines_and_replaces_the_old_values() {
  local conf="$SB/conf"
  printf '# my settings\nGLUCOSE_LOW=65\nLLU_EMAIL=old@example.com   \n# GLUCOSE_UNIT=mmol\n  LLU_REGION = eu\nLLU_EMAIL=duplicate@example.com\nALERT_REPEAT_MIN=10\nGLUCOSE_UNIT=mmol\nLANG_CODE=pl\n' > "$conf"
  setup_answers new@example.com us No
  plug LLU_CONFIG="$conf" FK_KEYCHAIN_EXISTS=1 -- --setup
  assert_eq "$(cat "$conf")" "# my settings
GLUCOSE_LOW=65
LLU_EMAIL=new@example.com
# GLUCOSE_UNIT=mmol
LLU_REGION=us
ALERT_REPEAT_MIN=10
GLUCOSE_UNIT=mmol
LANG_CODE=pl" "the answers replace the old lines in place, a duplicate is dropped, comments and other settings (the unit, the language) stay"
}

test_setup_changes_nothing_when_cancelled_or_wrong() {
  local conf="$SB/conf" out
  setup_answers me@example.com CANCEL
  plug LLU_CONFIG="$conf" -- --setup; assert_eq "$?" "0" "cancelling is not an error"
  assert_no_file "$conf" "and nothing is written, even though a question was answered"
  for bad in 'a;b@example.com' "x@y.z'" 'two words' 'no-at-sign' '$(touch x)@y.z'; do
    setup_answers "$bad" eu No
    out=$(plug LLU_CONFIG="$conf" -- --setup 2>&1); assert_eq "$?" "1" "'$bad' is not accepted as an address"
  done
  assert_contains "$out" "does not look like an e-mail address" "with a message"
  assert_no_file "$conf" "nothing is written for them"
  assert_no_file "$SB/x" "and nothing was run"
  setup_answers me@example.com mars No
  plug LLU_CONFIG="$conf" -- --setup; assert_eq "$?" "1" "a region that is not in the list is refused"
  assert_no_file "$conf" "without writing anything"
}

test_setup_opens_terminal_for_the_password_only_when_there_is_none() {
  setup_answers me@example.com eu Yes
  plug LLU_CONFIG="$SB/conf" FK_NO_PASSWORD=1 -- --setup
  assert_eq "$(cat "$SB/terminal.log")" "terminal security add-generic-password -U -s librelinkup -a me@example.com -w" "Terminal gets the command that asks for the password itself"
  assert_not_contains "$(cat "$SB/security.log" 2>/dev/null)" "-w " "the password is never an argument of anything"
  rm -f "$SB/terminal.log"; setup_answers me@example.com eu
  plug LLU_CONFIG="$SB/conf2" FK_KEYCHAIN_EXISTS=1 -- --setup
  assert_no_file "$SB/terminal.log" "a password that is already in the Keychain is not asked for again"
  assert_eq "$(nlines "$SB/answers")" "0" "and the question is not even asked (no answer was left over)"
  setup_answers me@example.com eu Tak
  plug LLU_CONFIG="$SB/conf3" FK_NO_PASSWORD=1 LANG_CODE=pl -- --setup
  assert_contains "$(cat "$SB/dialog.log")" "Konfiguracja LibreLinkUp" "the dialogs are in Polish"
}

test_setup_in_the_menu() {
  local out; out=$(plug)
  assert_contains "$out" "--Setup… | shell=$SB/plugin.sh param1=--setup terminal=false refresh=true" "Settings -> Setup"
  assert_contains "$(plug LANG_CODE=pl)" "--Konfiguracja… | shell=" "Polish"
  out=$(plug LLU_EMAIL=)
  assert_contains "$out" "Set LLU_EMAIL in" "no e-mail: the hint..."
  assert_contains "$out" "Setup… | shell=$SB/plugin.sh param1=--setup terminal=false refresh=true" "...and a line to start the setup right there"
}

test_goal_and_recent_notes_are_limited() {
  conf 'TIR_TARGET=150' 'NOTE_RECENT=9'
  local out; out=$(plug LLU_CONFIG=$SB/conf)
  assert_contains "$out" "Configuration warnings (2)" "both are counted"
  assert_contains "$out" "invalid value of TIR_TARGET ('150'), using default 100" "a goal above 100% is cut to 100"
  assert_contains "$out" "invalid value of NOTE_RECENT ('9'), using default 5" "at most five recent notes"
}

run_tests
finish
