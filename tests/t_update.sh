#!/bin/bash
# The update check: off by default; on, one request a day to GitHub (nothing about the user in it) and a line in Tools when a newer version exists.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

T0=$(( $(date +%s) - 7200 ))
asked() { settle; local n; n=$(grep -c 'api.github.com' "$SB/curl.log" 2>/dev/null); echo "${n:-0}"; }

test_off_by_default() {
  plug FK_LATEST=9.9.9 NOW_FIX=$T0 >/dev/null; settle
  assert_eq "$(asked)" "0" "no request while the setting is off"
  assert_no_file "$C/update" "and nothing is stored"
  assert_not_contains "$(plug FK_LATEST=9.9.9 FK_NO_RENDER=1)" "Update available" "and no line in the menu"
}

test_a_newer_version_is_said_in_tools() {
  plug UPDATE_CHECK_ON=1 FK_LATEST=9.9.9 NOW_FIX=$T0 >/dev/null; settle
  assert_eq "$(asked)" "1" "on: one request"
  assert_eq "$(cat "$C/update")" "9.9.9" "the newest version is stored"
  local out; out=$(plug UPDATE_CHECK_ON=1 FK_LATEST=9.9.9 NOW_FIX=$((T0 + 60)) FK_NO_RENDER=1)
  assert_contains "$out" "--⬆️ Update available: v9.9.9 (this is v" "Tools says there is a newer version..."
  assert_contains "$out" "href=https://github.com/gdanecki/cgm-librelinkup-swiftbar/releases/latest" "...and a click opens its page"
  assert_eq "$(asked)" "1" "the second refresh a minute later does not ask again"
  plug UPDATE_CHECK_ON=1 FK_LATEST=9.9.9 NOW_FIX=$((T0 + 86400 + 60)) >/dev/null
  assert_eq "$(asked)" "2" "a day later it does"
  assert_contains "$(plug UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 120)) LANG_CODE=pl FK_NO_RENDER=1)" "Jest nowa wersja: v9.9.9" "in Polish"
}

test_no_newer_version_no_line() {
  plug UPDATE_CHECK_ON=1 FK_LATEST=0.0.1 NOW_FIX=$T0 >/dev/null; settle
  assert_eq "$(cat "$C/update")" "0.0.1" "an older (or the same) version is stored..."
  assert_not_contains "$(plug UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 60)) FK_NO_RENDER=1)" "Update available" "...and says nothing"
  rm -f "$C/update"
  assert_not_contains "$(plug UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 120)) FK_NO_RENDER=1)" "Update available" "nothing known yet: nothing said"
}

test_a_bad_answer_is_ignored() {
  plug UPDATE_CHECK_ON=1 FK_LATEST='1.0; rm -rf x' NOW_FIX=$T0 >/dev/null; settle
  assert_no_file "$C/update" "an answer that is not a version number is not stored"
  rm -f "$C/update.check"; plug UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 60)) >/dev/null; settle
  assert_no_file "$C/update" "no answer at all: nothing stored, nothing printed"
  assert_eq "$(plug UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 120)) 2>&1 >/dev/null)" "" "and nothing on stderr"
}

test_the_request_carries_nothing_about_the_user() {
  plug UPDATE_CHECK_ON=1 FK_LATEST=9.9.9 LLU_EMAIL=secret@example.com NOW_FIX=$T0 >/dev/null; settle
  local line; line=$(grep 'api.github.com' "$SB/curl.log")
  assert_contains "$line" "https://api.github.com/repos/gdanecki/cgm-librelinkup-swiftbar/releases/latest" "the public page of the releases"
  assert_not_contains "$line" "secret" "the address is not in it"
  assert_contains "$line" "authargv=0" "and no authorization header"
  assert_contains "$line" "k=0" "no config file with a token either"
}

test_doctor_reports_the_update_check() {
  mkdir -p "$BASE/log"; echo "LLU_EMAIL=x@y.z" > "$SB/conf"
  local out
  out=$(plug LLU_CONFIG="$SB/conf" FK_KEYCHAIN_EXISTS=1 NOW_FIX=$T0 -- --doctor 2>&1)
  assert_contains "$out" "INFO  update check: off (UPDATE_CHECK_ON=0" "off: said so"
  out=$(plug LLU_CONFIG="$SB/conf" FK_KEYCHAIN_EXISTS=1 UPDATE_CHECK_ON=1 NOW_FIX=$T0 -- --doctor 2>&1)
  assert_contains "$out" "INFO  update check: on, not asked yet" "on, never asked"
  echo "$T0" > "$C/update.check"; echo 9.9.9 > "$C/update"
  out=$(plug LLU_CONFIG="$SB/conf" FK_KEYCHAIN_EXISTS=1 UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 600)) -- --doctor 2>&1)
  assert_contains "$out" "INFO  update check: on, asked 10 min ago, the newest version known is 9.9.9" "asked, with the version"
  assert_contains "$out" "INFO  a newer version exists: v9.9.9 (this is v" "and a newer one is said"
  echo 0.0.1 > "$C/update"
  assert_not_contains "$(plug LLU_CONFIG="$SB/conf" FK_KEYCHAIN_EXISTS=1 UPDATE_CHECK_ON=1 NOW_FIX=$((T0 + 600)) -- --doctor 2>&1)" "a newer version exists" "an older one is not"
  assert_contains "$(plug LLU_CONFIG="$SB/conf" FK_KEYCHAIN_EXISTS=1 UPDATE_CHECK_ON=1 LANG_CODE=pl NOW_FIX=$((T0 + 600)) -- --doctor 2>&1)" "sprawdzanie wersji: włączone, pytano 10 min temu" "in Polish"
}

test_the_switch_in_the_menu() {
  assert_contains "$(plug FK_NO_RENDER=1)" "--□ Check for new versions | shell=$SB/plugin.sh param1=--toggle param2=UPDATE_CHECK_ON terminal=false refresh=true" "an unchecked entry in Settings"
  assert_contains "$(plug FK_NO_RENDER=1 UPDATE_CHECK_ON=1)" "--■ Check for new versions" "checked when on"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=pl)" "Sprawdzaj nowe wersje" "in Polish"
}

run_tests
finish
