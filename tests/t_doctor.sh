#!/bin/bash
# `--doctor`: the diagnostics report (Tools -> Diagnostics), checked against sandboxes that are healthy and broken in one way each.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# doc [VAR=VALUE...]: the report; the exit status of the plugin is kept in $SB/rc (read it with rc, as doc runs in a subshell)
doc() { local o; o=$(plug LOG_ENABLED=1 FK_KEYCHAIN_EXISTS=1 "$@" -- --doctor 2>&1); echo $? > "$SB/rc"; printf '%s\n' "$o"; }
rc() { cat "$SB/rc"; }
# healthy: private folders, as the plugin creates them, and a config file
healthy() { mkdir -p "$BASE/log"; chmod 700 "$BASE" "$C" "$BASE/log"; echo "LLU_EMAIL=x@y.z" > "$SB/conf"; }

test_a_healthy_installation() {
  healthy
  local out; out=$(doc LLU_CONFIG="$SB/conf")
  assert_eq "$(rc)" "0" "no problem: exit status 0"
  assert_contains "$out" "Result: 0 problems, 0 warnings" "and the summary says so"
  assert_contains "$out" "OK    jq: " "the tools are found"
  assert_contains "$out" "OK    LLU_EMAIL is set (x***@***)" "the e-mail is there but masked"
  assert_contains "$out" "OK    the password is in the Keychain" "the Keychain has the password"
  assert_contains "$out" "OK    the server answers (HTTP 200)" "the server answers"
  assert_contains "$out" "OK    the account follows one person" "and whom it follows"
  assert_contains "$out" "OK    a session token is stored" "there is a session"
  assert_not_contains "$out" "x@y.z" "the full address is not printed"
  assert_not_contains "$out" "tok.en-1" "nor the token"
  assert_not_contains "$out" "secret" "nor the password"
  assert_eq "$(grep -c . "$SB/curl.log")" "1" "one request in all, the one a refresh makes"
  assert_not_contains "$(cat "$SB/security.log")" " -w" "the password was not even read"
}

test_shortcuts_are_checked() {
  healthy
  local out
  out=$(doc LLU_CONFIG="$SB/conf")
  assert_contains "$out" "INFO  Shortcuts: off" "Shortcuts off: said so"
  out=$(doc LLU_CONFIG="$SB/conf" SHORTCUT_ON=1)
  assert_contains "$out" "INFO  Shortcuts: latest.json is not written yet" "on, no file yet"
  assert_contains "$out" "INFO  Shortcuts: no SHORTCUT_NAME, only latest.json is written" "and no name"
  printf '{"mg_dl":120,"epoch":%s}\n' "$(date +%s)" > "$BASE/latest.json"
  printf 'Other\nGlucose\n' > "$SB/shortcuts.list"
  out=$(doc LLU_CONFIG="$SB/conf" SHORTCUT_ON=1 SHORTCUT_NAME=Glucose)
  assert_contains "$out" "OK    Shortcuts: latest.json written" "a fresh file"
  assert_contains "$out" "OK    Shortcuts: the Shortcut 'Glucose' exists" "the Shortcut is in the list"
  out=$(doc LLU_CONFIG="$SB/conf" SHORTCUT_ON=1 SHORTCUT_NAME=Missing)
  assert_contains "$out" "WARN  Shortcuts: there is no Shortcut named 'Missing'" "a Shortcut that is not there is a warning"
  printf '{"mg_dl":120,"epoch":%s}\n' "$(( $(date +%s) - 7200 ))" > "$BASE/latest.json"
  assert_contains "$(doc LLU_CONFIG="$SB/conf" SHORTCUT_ON=1 SHORTCUT_NAME=Glucose)" "WARN  Shortcuts: latest.json written" "an old file is a warning"
  assert_contains "$(doc LLU_CONFIG="$SB/conf" SHORTCUT_ON=1 LANG_CODE=pl)" "Skróty: brak SHORTCUT_NAME" "in Polish"
}

test_what_is_missing_is_a_failure() {
  local out
  out=$(doc LLU_EMAIL=); assert_eq "$(rc)" "1" "no e-mail: exit status 1"
  assert_contains "$out" "FAIL  LLU_EMAIL is not set (Settings -> Setup asks for it)" "says so, and where to set it"
  out=$(doc FK_NO_PASSWORD=1); assert_eq "$(rc)" "1" "no password: exit status 1"
  assert_contains "$out" "FAIL  no password in the Keychain" "says so, with the command to add it"
  out=$(doc FK_MODE=network); assert_eq "$(rc)" "1" "no server: exit status 1"
  assert_contains "$out" "FAIL  cannot reach https://api-eu.libreview.io (could not resolve the host name)" "with curl's reason"
  out=$(doc FK_MODE=503); assert_contains "$out" "FAIL  unexpected answer (HTTP 503)" "an unexpected answer"
  out=$(doc FK_MODE=noconn); assert_contains "$out" "FAIL  the account follows nobody" "an account without connections"
}

test_warnings_do_not_fail() {
  local out
  out=$(doc FK_MODE=429); assert_eq "$(rc)" "0" "a rate limit is only a warning"
  assert_contains "$out" "WARN  too many requests (HTTP 429)" "and is reported"
  rm -f "$C/token"; out=$(doc FK_MODE=rejected)
  assert_contains "$out" "OK    the server answers (HTTP 401 without a session" "without a token a 401 shows that the server is reachable"
  echo "tok.en-1 u" > "$C/token"; out=$(doc FK_MODE=rejected)
  assert_contains "$out" "WARN  the session was refused (HTTP 401)" "with a token the 401 is a warning"
  out=$(doc FK_PATIENTS="Anna K,Jan N")
  assert_contains "$out" "WARN  the account follows 2 people and LLU_PATIENT is not set" "several people, none chosen"
  out=$(doc FK_PATIENTS="Anna K,Jan N" LLU_PATIENT=2)
  assert_contains "$out" "INFO  the account follows 2 people; LLU_PATIENT is '2'" "several people, one chosen"
  printf 'BOGUS=1\nGLUCOSE_LOW=abc\n' > "$SB/conf"
  out=$(doc LLU_CONFIG="$SB/conf")
  assert_contains "$out" "WARN  config: Config: unknown setting BOGUS (ignored)" "configuration warnings are listed"
  assert_contains "$out" "WARN  config: Config: invalid value of GLUCOSE_LOW ('abc'), using default 70" "all of them"
}

test_folders_and_state() {
  mkdir -p "$BASE/log"; chmod 755 "$C"
  local out; out=$(doc)
  assert_contains "$out" "WARN  $C is readable by others (mode 755" "a cache folder open to others"
  chmod 500 "$C"; out=$(doc)
  assert_contains "$out" "FAIL  $C is not writable" "a folder that cannot be written"
  chmod 700 "$C"
  printf '%s rejected 401\n' "$(date +%s)" > "$C/loginfail"
  assert_contains "$(doc)" "WARN  the last sign-in was rejected (rejected, HTTP 401, 0 min ago): sign-in is paused for 10 min" "the sign-in pause"
  rm -f "$C/loginfail"; plug FK_MODE=503 >/dev/null
  assert_contains "$(doc)" "WARN  the last failed request: api-eu.libreview.io/llu/connections HTTP 503" "the last failed request is mentioned"
  rm -f "$C/lasterror"; : > "$C/gmi.lock"; touch -t 202001010000 "$C/gmi.lock"
  assert_contains "$(doc)" "WARN  a GMI lock older than 10 minutes is left over" "a stuck GMI lock"
}

test_logs_are_checked() {
  have_python || { skip "logs (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_logs.py" "$BASE/log"
  local out; out=$(doc)
  assert_contains "$out" "OK    " "log files are counted"
  assert_match "$out" "[0-9]+ log files, [0-9]+ KB" "with their size"
  assert_match "$out" "INFO  [0-9]+ log file\(s\) in an older format" "old-format files are noted"
  assert_contains "$out" "INFO  $(( $(wc -l < "$BASE/log/notes.csv") - 1 )) notes" "notes are counted"
  rm -rf "$BASE/log"; mkdir -p "$BASE/log"
  local old=$(( $(date +%s) - 7200 ))
  { echo "date,time,value_mg_dl,trend,epoch"; echo "$(date -r $old '+%Y-%m-%d,%H:%M'),110,3,$old"; } > "$BASE/log/$(date -r $old +%d-%m-%Y).log"
  assert_contains "$(doc)" "WARN  the last logged reading is 2 h ago" "a log that stopped growing"
  assert_contains "$(doc LOG_ENABLED=0)" "INFO  logging is off" "logging off"
}

test_swiftbar_folder_and_process() {
  mkdir -p "$SB/plugins"; : > "$SB/plugins/cgm-librelinkup-swiftbar.1m.sh"
  local out; out=$(doc FK_DEFAULTS_OUT="$SB/plugins")
  assert_contains "$out" "OK    SwiftBar is running" "SwiftBar runs"
  assert_contains "$out" "INFO  plugin folder: $SB/plugins" "the plugin folder is found"
  assert_contains "$out" "OK    the plugin folder holds no stray files" "and holds only the plugin"
  : > "$SB/plugins/cgm-librelinkup-swiftbar.2m.sh"; : > "$SB/plugins/pl.lang"; mkdir "$SB/plugins/i18n"
  out=$(doc FK_DEFAULTS_OUT="$SB/plugins")
  assert_contains "$out" "WARN  2 copies of the plugin in the folder" "two copies"
  assert_contains "$out" "WARN  files that are not plugins in the plugin folder" "stray files"
  assert_contains "$(doc FK_NO_SWIFTBAR=1)" "WARN  SwiftBar is not running" "SwiftBar not running"
  assert_contains "$(doc FK_NO_SWIFTBAR=1 FK_PS_SWIFTBAR=1)" "OK    SwiftBar is running" "pgrep finds nothing but ps does: it is running"
  assert_contains "$(doc FK_NO_SWIFTBAR=1 FK_LS_SWIFTBAR=1)" "OK    SwiftBar is running" "or lsappinfo does"
  assert_contains "$(doc FK_PGREP_FAIL=1)" "INFO  could not tell whether SwiftBar is running (pgrep failed with status 3" "pgrep that cannot list the processes is not a warning"
  assert_not_contains "$(doc FK_PGREP_FAIL=1)" "WARN  SwiftBar is not running" "so it does not claim SwiftBar is not running"
  assert_contains "$(doc FK_PGREP_FAIL=1 FK_PS_SWIFTBAR=1)" "OK    SwiftBar is running" "and ps can still settle it"
}

test_open_writes_a_private_file_and_opens_it() {
  local out; out=$(plug LOG_ENABLED=1 FK_KEYCHAIN_EXISTS=1 -- --doctor --open)
  assert_eq "$out" "$BASE/report/doctor.txt" "the path is printed"
  assert_eq "$(stat -f %Lp "$BASE/report/doctor.txt")" "600" "private"
  assert_contains "$(cat "$BASE/report/doctor.txt")" "Result: " "the report is in it"
  assert_contains "$(cat "$SB/open.log")" "open -t $BASE/report/doctor.txt" "opened in the default text editor"
}

test_diagnostics_menu_entry() {
  local out; out=$(plug LOG_ENABLED=1)
  assert_contains "$out" "--Diagnostics: all fine | shell=$SB/plugin.sh param1=--doctor param2=--open terminal=false" "Tools -> Diagnostics, with the state beside it"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=pl)" "--Diagnostyka: wszystko w porządku | shell=" "Polish"
}

test_features_are_checked() {
  healthy
  local out; out=$(doc LLU_CONFIG="$SB/conf" PDF_BROWSER="$SB/bin/fakechrome")
  assert_contains "$out" "OK    Save as PDF will use $SB/bin/fakechrome" "the browser for the PDF is named"
  assert_contains "$out" "INFO  no night limits" "no night limits by default"
  assert_contains "$out" "INFO  no statistics for the current sensor yet" "no sensor statistics without readings"
  out=$(doc LLU_CONFIG="$SB/conf" PDF_BROWSER=/nonexistent)
  assert_not_contains "$out" "Save as PDF will use /nonexistent" "a browser that is not there is not reported"
  out=$(doc LLU_CONFIG="$SB/conf" ALERT_LOW_NIGHT=90 NOW_FIX="$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 02:00" +%s)")
  assert_contains "$out" "INFO  night limits from 00:00 to 06:00: low 90, high as by day mg/dL; in force now" "night limits, and that they are in force now"
  out=$(doc LLU_CONFIG="$SB/conf" ALERT_LOW_NIGHT=90 NOW_FIX="$(date -j -f '%Y-%m-%d %H:%M' "$(date +%Y-%m-%d) 14:00" +%s)")
  assert_contains "$out" "low 90, high as by day mg/dL" "by day they are not in force..."
  assert_not_contains "$out" "in force now" "...and it does not say so"
  mkdir -p "$BASE/report"; : > "$BASE/report/report-7d.html.tmp.9"
  assert_contains "$(doc LLU_CONFIG="$SB/conf")" "INFO  1 temporary report file(s) left over" "leftover temporary files are mentioned"
}

test_the_report_speaks_the_language_of_the_menu() {
  healthy
  local out; out=$(doc LLU_CONFIG="$SB/conf" LANG_CODE=pl)
  assert_contains "$out" "== Wtyczka" "the headings of the sections are translated"
  assert_contains "$out" "== Serwer" "all of them"
  assert_contains "$out" "OK    serwer odpowiada (HTTP 200)" "the line is in Polish, after the status word that stays as it is"
  assert_contains "$out" "OK    token sesji jest zapisany (cache/token, " "with the age..."
  assert_match "$out" "token sesji jest zapisany \\(cache/token, [0-9]+ min temu\\)" "...also in Polish"
  assert_contains "$out" "(można udostępnić: adres e-mail jest zamaskowany" "the line about sharing"
  assert_contains "$out" "Wynik: problemów: 0, ostrzeżeń: 0" "and the result"
  assert_not_contains "$out" "the server answers" "nothing of the English text is left"
  assert_contains "$(doc LLU_CONFIG="$SB/conf" LANG_CODE=pl LLU_EMAIL=)" "FAIL  LLU_EMAIL nie jest ustawiony (zapyta o niego Narzędzia -> Ustawienia -> Konfiguracja)" "a failure too"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^\(OK\|WARN\|FAIL\|INFO\)  ')" "$(printf '%s\n' "$(doc LLU_CONFIG="$SB/conf")" | grep -c '^\(OK\|WARN\|FAIL\|INFO\)  ')" "the same number of lines in both languages"
  assert_eq "$(printf '%s\n' "$out" | grep -c '^\(OK\|WARN\|FAIL\|INFO\) ')" "$(printf '%s\n' "$out" | grep -c '^[A-Z][A-Z]* ')" "every line of the report starts with a status word that is not translated"
}

test_training_mode_in_the_diagnostics() {
  healthy
  local out; out=$(doc LLU_CONFIG="$SB/conf")
  assert_contains "$out" "INFO  no training mode (low alert below 100 mg/dL while it lasts: TRAINING_LOW)" "no training mode"
  echo $(( $(date +%s) + 3600 )) > "$C/training"
  out=$(doc LLU_CONFIG="$SB/conf")
  assert_contains "$out" "INFO  training mode until " "while it lasts the report says until when"
  assert_contains "$out" "(low alert below 100 mg/dL)" "and where the alert is"
  assert_contains "$(doc LLU_CONFIG="$SB/conf" LANG_CODE=pl)" "INFO  tryb treningu do " "in Polish"
  local nh ns; nh=$(date +%H); ns=$(( (10#$nh + 6) % 24 ))      # a night that is not now, whatever the time of the test run
  assert_not_contains "$(doc LLU_CONFIG="$SB/conf" ALERT_LOW_NIGHT=90 NIGHT_START=$ns NIGHT_END=$(( (ns + 2) % 24 )))" "in force now" "the training mode is not taken for the night limits being in force"
}

run_tests
finish
