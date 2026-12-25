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
setup_answers() { printf '%s\n' "$@" > "$SB/answers"; }       # setup_answers EMAIL REGION UNIT LANGUAGE HIGH MORE [GOAL QUIET TRAINING NIGHTLOW NIGHTHIGH] [TERMINAL]
test_setup_writes_the_answers_to_the_config_file() {
  local conf="$SB/conf"
  setup_answers me@example.com de "mmol/L" pl Yes No No
  plug LLU_CONFIG="$conf" FK_NO_PASSWORD=1 -- --setup; assert_eq "$?" "0" "the setup finishes"
  assert_eq "$(cat "$conf")" "# LibreLinkUp plugin settings (written by the setup; see config.example in the repository for every setting)
LLU_EMAIL=me@example.com
LLU_REGION=de
GLUCOSE_UNIT=mmol
LANG_CODE=pl
ALERT_HIGH_ON=1" "a new config file with the five answers"
  assert_eq "$(stat -f %Lp "$conf")" "600" "private"
  assert_contains "$(cat "$SB/dialog.log")" "The e-mail address of your LibreLinkUp (follower) account:" "the dialogs ask in English"
  local out; out=$(plug LLU_CONFIG="$conf" LLU_EMAIL= LANG_CODE= GLUCOSE_UNIT= -- 2>&1)
  assert_not_contains "$out" "Configuration warnings" "the plugin accepts what the setup wrote"
  assert_no_file "$SB/terminal.log" "and Terminal was not opened (the answer was No)"
}

test_setup_keeps_the_other_lines_and_replaces_the_old_values() {
  local conf="$SB/conf"
  printf '# my settings\nGLUCOSE_LOW=65\nLLU_EMAIL=old@example.com   \n# GLUCOSE_UNIT=mmol\n  LLU_REGION = eu\nLLU_EMAIL=duplicate@example.com\nALERT_REPEAT_MIN=10\n' > "$conf"
  setup_answers new@example.com us "mg/dL" automatic No No
  plug LLU_CONFIG="$conf" FK_KEYCHAIN_EXISTS=1 -- --setup
  assert_eq "$(cat "$conf")" "# my settings
GLUCOSE_LOW=65
LLU_EMAIL=new@example.com
# GLUCOSE_UNIT=mmol
LLU_REGION=us
ALERT_REPEAT_MIN=10
GLUCOSE_UNIT=mgdl
LANG_CODE=
ALERT_HIGH_ON=0" "the answers replace the old lines in place, a duplicate is dropped, comments and other settings stay, missing keys are added"
}

test_setup_changes_nothing_when_cancelled_or_wrong() {
  local conf="$SB/conf" out
  setup_answers me@example.com de CANCEL
  plug LLU_CONFIG="$conf" -- --setup; assert_eq "$?" "0" "cancelling is not an error"
  assert_no_file "$conf" "and nothing is written, even though two questions were answered"
  for bad in 'a;b@example.com' "x@y.z'" 'two words' 'no-at-sign' '$(touch x)@y.z'; do
    setup_answers "$bad" eu "mg/dL" automatic No
    out=$(plug LLU_CONFIG="$conf" -- --setup 2>&1); assert_eq "$?" "1" "'$bad' is not accepted as an address"
  done
  assert_contains "$out" "does not look like an e-mail address" "with a message"
  assert_no_file "$conf" "nothing is written for them"
  assert_no_file "$SB/x" "and nothing was run"
  setup_answers me@example.com mars "mg/dL" automatic No
  plug LLU_CONFIG="$conf" -- --setup; assert_eq "$?" "1" "a region that is not in the list is refused"
  assert_no_file "$conf" "without writing anything"
}

test_setup_opens_terminal_for_the_password_only_when_there_is_none() {
  setup_answers me@example.com eu "mg/dL" automatic No No Yes
  plug LLU_CONFIG="$SB/conf" FK_NO_PASSWORD=1 -- --setup
  assert_eq "$(cat "$SB/terminal.log")" "terminal security add-generic-password -U -s librelinkup -a me@example.com -w" "Terminal gets the command that asks for the password itself"
  assert_not_contains "$(cat "$SB/security.log" 2>/dev/null)" "-w " "the password is never an argument of anything"
  rm -f "$SB/terminal.log"; setup_answers me@example.com eu "mg/dL" automatic No No
  plug LLU_CONFIG="$SB/conf2" FK_KEYCHAIN_EXISTS=1 -- --setup
  assert_no_file "$SB/terminal.log" "a password that is already in the Keychain is not asked for again"
  assert_eq "$(nlines "$SB/answers")" "0" "and the question is not even asked (no answer was left over)"
  setup_answers me@example.com eu "mg/dL" automatyczny Nie Nie Tak
  plug LLU_CONFIG="$SB/conf3" FK_NO_PASSWORD=1 LANG_CODE=pl -- --setup
  assert_contains "$(cat "$SB/dialog.log")" "Konfiguracja LibreLinkUp" "the dialogs are in Polish"
}

test_setup_in_the_menu() {
  local out; out=$(plug)
  assert_contains "$out" "----Setup… | shell=$SB/plugin.sh param1=--setup terminal=false refresh=true" "Tools -> Settings -> Setup"
  assert_contains "$(plug LANG_CODE=pl)" "----Konfiguracja… | shell=" "Polish"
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

test_setup_can_also_ask_for_the_goal_the_quiet_hours_and_the_limits() {
  local conf="$SB/conf"
  setup_answers me@example.com eu "mmol/L" automatic No Yes 80 "23:00-06:30;12:00-13:00" 5.8 4.4 11.1
  plug LLU_CONFIG="$conf" FK_KEYCHAIN_EXISTS=1 -- --setup; assert_eq "$?" "0" "the setup with the extra dialogs finishes"
  assert_eq "$(tail -n +7 "$conf")" "TIR_TARGET=80
QUIET_HOURS=23:00-06:30;12:00-13:00
TRAINING_LOW=5.8
ALERT_LOW_NIGHT=4.4
ALERT_HIGH_NIGHT=11.1" "the goal, the quiet hours and the three limits, in the unit that was chosen"
  assert_contains "$(cat "$SB/dialog.log")" "Quiet hours for the alerts" "the quiet hours are asked for"
  assert_contains "$(cat "$SB/dialog.log")" "Low alert limit during the training mode, in mmol/L" "the limits in the unit of the answer"
  local out; out=$(plug LLU_CONFIG="$conf" -- 2>&1)
  assert_not_contains "$out" "Configuration warnings" "the plugin accepts all of it"
  assert_contains "$(plug LLU_CONFIG="$conf" -- --doctor 2>&1)" "INFO  quiet hours: 23:00-06:30;12:00-13:00" "and uses it"
  assert_contains "$(plug LLU_CONFIG="$conf" -- --doctor 2>&1)" "INFO  night limits from 00:00 to 06:00: low 4.4, high 11.1 mmol/L" "and so are the night limits"
  rm -f "$conf"; : > "$SB/dialog.log"
  setup_answers me@example.com eu "mg/dL" automatic No Yes "" "" "" "" ""
  plug LLU_CONFIG="$conf" FK_KEYCHAIN_EXISTS=1 -- --setup
  assert_eq "$(tail -n +7 "$conf")" "QUIET_HOURS=
ALERT_LOW_NIGHT=0
ALERT_HIGH_NIGHT=0" "empty answers: no quiet hours, no night limits, and the goal and the training limit are left as they are (not written)"
  assert_contains "$(cat "$SB/dialog.log")" "Your goal for the time in range" "the goal is asked for as well"
  assert_contains "$(cat "$SB/dialog.log")" "High alert limit at night, in mg/dL" "and the last one"
  rm -f "$conf"
  setup_answers me@example.com eu "mg/dL" automatic No No
  plug LLU_CONFIG="$conf" FK_KEYCHAIN_EXISTS=1 -- --setup
  assert_not_contains "$(cat "$conf")" "TIR_TARGET" "answering No to the extra questions writes none of them"
}

test_setup_refuses_a_wrong_goal_quiet_hours_or_limit() {
  local conf="$SB/conf" out bad
  for bad in "101|||||" "ab|||||" "|25:00-06:00|||" "|23:00-06:30;24:00-01:00|||" "||abc||" "|||1.234|" "||||-4"; do
    rm -f "$conf"; IFS='|' read -r g q t l h <<<"$bad"
    setup_answers me@example.com eu "mg/dL" automatic No Yes "$g" "$q" "$t" "$l" "$h"
    out=$(plug LLU_CONFIG="$conf" FK_KEYCHAIN_EXISTS=1 -- --setup 2>&1); assert_eq "$?" "1" "'$bad' is not accepted"
    assert_no_file "$conf" "and nothing is written for it"
  done
  assert_contains "$out" "One of the answers is not valid" "with a message"
}

run_tests
finish
