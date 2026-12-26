# --- Commands ---
# Commands: what the script does when it is started with an argument (--note, --snooze, --setup, --toggle, ...) and the dispatch.

# `script --snooze MINUTES|morning|off`: started from the Tools menu; sets or clears the alert snooze.
# "morning" = the next 07:00 local time. 1-1440 minutes are accepted.
snooze_cmd() {
  local arg=$1 until=0
  case $arg in
    off) rm -f "$SNOOZE_FILE"; return 0 ;;
    morning) until=$(date -v7H -v0M -v0S +%s 2>/dev/null) || return 1; (( until > NOW )) || until=$(( until + 86400 )) ;;
    *) if ! [[ $arg =~ ^[0-9]{1,4}$ ]] || (( 10#$arg < 1 || 10#$arg > 1440 )); then echo "usage: --snooze MINUTES|morning|off" >&2; return 1; fi
       until=$(( NOW + 10#$arg * 60 )) ;;
  esac
  state_save "$SNOOZE_FILE" "$until" && return 0
  return 1
}

# `script --training MINUTES|off` (Alerts -> Training): switches the training mode on for 1-720 minutes, or off; see TRAINING_FILE. Switching it on also saves a note
# ("Training 60 min") at that time.
training_cmd() {
  local arg=$1
  case $arg in
    off) rm -f "$TRAINING_FILE"; return 0 ;;
    *) if ! [[ $arg =~ ^[0-9]{1,3}$ ]] || (( 10#$arg < 1 || 10#$arg > 720 )); then echo "usage: --training MINUTES|off" >&2; return 1; fi
       state_save "$TRAINING_FILE" $(( NOW + 10#$arg * 60 )) || return 1
       # a note, so the training shows in the reports (it holds a word of ACTIVITY_WORDS, "Training" / "Trening"); without logging there is none
       [ -n "$LOG_DIR" ] && note_add "$NOW" "$(note_clean "$(tr_ "$T_TRAINING_NOTE" "n=$(( 10#$arg ))")")"
       return 0 ;;
  esac
}

# note_clean TEXT: the text of a note as it is saved: commas become semicolons, control characters are dropped, at most 200 characters, trimmed.
note_clean() {
  local txt=$1
  txt=$(printf '%s' "${txt:0:400}" | LC_ALL=C tr -d '\000-\037\177' | tr ',' ';' | iconv -c -f UTF-8 -t UTF-8 2>/dev/null)
  txt=${txt:0:200}
  txt=${txt#"${txt%%[![:space:]]*}"}; txt=${txt%"${txt##*[![:space:]]}"}
  printf '%s' "$txt"
}
# note_add EPOCH CLEANED_TEXT: appends the note to notes.csv (the file is made with its header when it is missing); fails without logging.
note_add() {
  local d f="$LOG_DIR/notes.csv"
  [ -n "$LOG_DIR" ] && [ -n "$2" ] || return 1
  ensure_dir "$LOG_DIR" || return 1
  d=$(date -r "$1" '+%Y-%m-%d,%H:%M' 2>/dev/null) || return 1
  { [ -s "$f" ] || echo "epoch,date,time,note" > "$f"; echo "$1,$d,$2" >> "$f"; } 2>/dev/null
}

# `script --note [--ago MINUTES|ask] [--] [TEXT]` and `script --note --undo`: notes (meal, insulin, exercise, ...) in
# notes.csv next to the logs; the report shows them with the glucose around them.
#   TEXT          the note; without it (Notes -> Add a note) a dialog asks for it
#   --ago N       the note is about something N minutes ago (1-1440), e.g. a meal written down afterwards;
#                 --ago ask (Notes -> Add an earlier note) asks for the minutes in a dialog first
#   --undo        removes the note added last (the file keeps its other lines, in the order they were added)
# Commas become semicolons and control characters are dropped, so the file stays one simple line per note; the text is
# cut at 200 characters.
note_dialog() {   # note_dialog PROMPT TITLE DEFAULT: the text the user typed; fails when the dialog is cancelled
  osascript -e 'on run argv' -e 'text returned of (display dialog (item 1 of argv) default answer (item 3 of argv) with title (item 2 of argv) buttons {"Cancel", "OK"} default button "OK")' \
            -e 'end run' "$1" "$2" "$3" 2>/dev/null
}

note_cmd() {
  local txt ago=0 undo=0 had f ep
  [ -n "$LOG_DIR" ] || { echo "$T_NOTE_NOLOG" >&2; return 1; }
  f="$LOG_DIR/notes.csv"
  while [ $# -gt 0 ]; do
    case $1 in
      --undo) undo=1; shift ;;
      --clear-recent)     # the recent notes of the menu start afresh: remember how many lines the notes file has now; nothing is deleted
        if [ -s "$f" ]; then ep=$(wc -l < "$f"); else ep=0; fi
        state_save "$CACHE_DIR/recent.cleared" "${ep//[[:space:]]/}" || return 1
        return 0 ;;
      --ago)
        if [ "${2:-}" = ask ]; then
          ago=$(note_dialog "$T_NOTE_AGO_PROMPT" "$T_NOTE_TITLE" 30) || return 0
          ago=${ago//[[:space:]]/}
          if ! [[ $ago =~ ^[0-9]{1,4}$ ]] || (( 10#$ago < 1 || 10#$ago > 1440 )); then echo "$T_NOTE_BAD_AGO" >&2; return 1; fi
          ago=$(( 10#$ago )); shift 2
        else
          if ! [[ ${2:-} =~ ^[0-9]{1,4}$ ]] || (( 10#$2 < 1 || 10#$2 > 1440 )); then echo "usage: --note [--ago MINUTES] TEXT" >&2; return 1; fi
          ago=$(( 10#$2 )); shift 2
        fi ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  if (( undo )); then
    if [ -s "$f" ] && [ "$(sed -n '$p' "$f")" != "epoch,date,time,note" ]; then
      sed '$d' "$f" > "$f.tmp.$$" 2>/dev/null && mv "$f.tmp.$$" "$f" 2>/dev/null && return 0
      rm -f "$f.tmp.$$"; return 1
    fi
    echo "$T_NOTE_NOTHING_TO_UNDO" >&2; return 1
  fi
  had=$#; txt=${1-}
  if (( ! had )); then
    txt=$(note_dialog "$T_NOTE_PROMPT" "$T_NOTE_TITLE" "") || return 0          # Cancel: nothing to do
  fi
  txt=$(note_clean "$txt")
  if [ -z "$txt" ]; then (( had )) && { echo "usage: --note [--ago MINUTES] TEXT" >&2; return 1; }; return 0; fi
  note_add $(( NOW - ago * 60 )) "$txt" || return 1
  return 0
}

# `script --show-error`: started by clicking an error line in the menu; shows the last failed exchange with the server in a dialog
# (Copy puts the text on the clipboard). Without a recorded exchange it says so.
show_error_cmd() {
  local ep url code rc body msg="" when
  if [ -r "$LASTERR" ]; then
    { IFS= read -r ep; IFS= read -r url; IFS= read -r code; IFS= read -r rc; IFS= read -r body; } < "$LASTERR"
    [[ $ep =~ ^[0-9]+$ ]] && when=$(date -r "$ep" '+%d-%m-%Y %H:%M:%S' 2>/dev/null)
    msg="$(tr_ "$T_ERR_DLG_WHEN" "t=${when:-?}")"$'\n'"$(tr_ "$T_ERR_DLG_REQ" "r=${url#https://}")"$'\n'
    if [ "${code:-000}" = 000 ]; then msg="$msg$(tr_ "$T_ERR_DLG_NORESP" "x=$(curl_why "${rc:-0}")")"
    else msg="$msg$(tr_ "$T_ERR_DLG_CODE" "c=$code")"$'\n'"$T_ERR_DLG_BODY ${body:-$T_ERR_DLG_EMPTY}"; fi
  else msg=$T_ERR_DLG_NONE; fi
  osascript -e 'on run argv' \
    -e 'set r to display dialog (item 1 of argv) with title (item 2 of argv) buttons {(item 3 of argv), "OK"} default button "OK"' \
    -e 'if button returned of r is (item 3 of argv) then set the clipboard to (item 1 of argv)' \
    -e 'end run' "$msg" "$T_ERR_DLG_TITLE" "$T_ERR_DLG_COPY" >/dev/null 2>&1
  return 0
}

# `script --setup` (Tools -> Setup, and the first thing the "no e-mail" screen offers): asks, in a few dialogs, for the e-mail address, the server region,
# the unit, the language and whether to alert about high glucose, writes the answers to the config file (the other lines and comments of the file stay as they
# are) and, when the Keychain has no password yet, opens Terminal at the secure prompt of `security`. The password is never typed into a dialog or put in an
# argument: it is asked for by `security` itself. Nothing is written when a dialog is cancelled.
# ask_choice PROMPT DEFAULT ITEM...: the item chosen in a list dialog; fails when it is cancelled.
ask_choice() {
  local prompt=$1 def=$2; shift 2
  osascript -e 'on run argv' -e 'set r to choose from list (items 4 thru -1 of argv) with prompt (item 1 of argv) with title (item 3 of argv) default items {item 2 of argv} without multiple selections allowed' \
    -e 'if r is false then error number -128' -e 'return item 1 of r' -e 'end run' "$prompt" "$def" "$T_SETUP_TITLE" "$@" 2>/dev/null
}

# config_set KEY VALUE: sets KEY=VALUE in the config file: replaces the first line of that key, drops further ones, adds the line at the end when there was
# none; comments and the other keys stay. The file is written to a temporary file and moved into place.
config_set() {
  local key=$1 val=$2 line done=0 tmp="$CONF.tmp.$$"
  local ok_val=${3:-'^[A-Za-z0-9._@+%:;-]*$'}              # (in a variable: a ";" would end a pattern written inside [[ ]]); a caller may allow more, for text
  [[ $key =~ ^[A-Z_]+$ && $val =~ $ok_val ]] || return 1
  ensure_dir "${CONF%/*}" || return 1
  {
    if [ -r "$CONF" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        if [[ $line =~ ^[[:space:]]*${key}[[:space:]]*= ]]; then
          (( done )) || printf '%s=%s\n' "$key" "$val"
          done=1
        else printf '%s\n' "$line"; fi
      done < "$CONF"
    else printf '# LibreLinkUp plugin settings (written by the setup; see config.example in the repository for every setting)\n'; fi
    (( done )) || printf '%s=%s\n' "$key" "$val"
  } > "$tmp" 2>/dev/null
  if ! mv "$tmp" "$CONF" 2>/dev/null; then rm -f "$tmp"; return 1; fi
}

# `script --toggle KEY` (the check boxes of the menu): flips a yes/no setting of the config file (only the ones in TOGGLE_KEYS) and ends; the menu refreshes itself.
TOGGLE_KEYS="LOG_ENABLED MENUBAR_CHART ALERT_LOW_ON ALERT_HIGH_ON ALERT_PREDICT_ON ALERT_NODATA_ON ALERT_STUCK_ON ALERT_POSTMEAL_ON REPORT_AUTO SENSOR_REPORT_ON DAILY_SUMMARY_ON SHORTCUT_ON"
toggle_cmd() {
  if [ -n "${1:-}" ] && [[ " $TOGGLE_KEYS " == *" $1 "* ]]; then
    config_set "$1" $(( 1 - ${!1} )) || { echo "cannot write $CONF" >&2; return 1; }
    return 0
  fi
  echo "usage: --toggle ${TOGGLE_KEYS// /|}" >&2; return 1
}

# convert_thresholds UNIT: the settings that hold a glucose value in the user's unit (the limits, the night and training limits, the narrow range, the rates)
# are rewritten in the config file in UNIT, from the values in force (mg/dL inside), so changing the unit keeps every limit where it was.
convert_thresholds() {
  local k cv keys="GLUCOSE_LOW GLUCOSE_HIGH ALERT_LOW_NIGHT ALERT_HIGH_NIGHT TRAINING_LOW NARROW_LOW NARROW_HIGH ALERT_RATE ALERT_POSTMEAL_FALL ALERT_HYST"
  [ -r "$CONF" ] || return 0
  for k in $keys; do
    grep -q "^[[:space:]]*${k}[[:space:]]*=" "$CONF" 2>/dev/null || continue
    [[ ${!k} =~ ^[0-9]+$ ]] || continue
    GLUCOSE_UNIT=$1 fmt_into cv "${!k}"
    config_set "$k" "$cv" || return 1
  done
}

# `script --meal-word WORD` (Notes -> More… -> Count as a meal): adds the word to MEAL_WORDS_EXTRA in the config file (the words added this way; they come after the list of the language, which is not copied into the file, so a change of language keeps its own meal words); only a word that
# meal_word_ok allows, and not one that is a meal word already. The value may hold letters of any language, so the file is written with a wider pattern than the
# usual one (still nothing a config line or a menu line could mistake for something else).
meal_word_cmd() {
  local w=${1:-} list=${MEAL_WORDS_EXTRA:-} re n=0
  if [ "$w" = --clear ]; then       # the list of the menu starts afresh: remember how many lines the notes file has now; nothing is deleted
    [ -s "$LOG_DIR/notes.csv" ] && n=$(wc -l < "$LOG_DIR/notes.csv")
    state_save "$CACHE_DIR/mealwords.cleared" "${n//[[:space:]]/}" || return 1
    return 0
  fi
  meal_word_ok "$w" || { echo "not a word for meals: $w" >&2; return 1; }
  is_meal_note "$w" && return 0
  [ -n "$list" ] && list="$list;"
  re='^[^[:cntrl:]"'"'"'\\`$|<>&#=]*$'
  config_set MEAL_WORDS_EXTRA "$list$w" "$re" || { echo "cannot write $CONF" >&2; return 1; }
}

# `script --play SOUND` (Settings -> Alert sounds -> Listen): plays a sound once, changes nothing.
play_cmd() {
  [[ ${1:-} =~ ^[A-Za-z]+$ && $ALERT_SOUNDS == *" $1 "* ]] || { echo "not a sound: ${1:-}" >&2; return 1; }
  play_sound "$1" 1
}

# `script --set KEY VALUE` (Settings -> Unit, Low limit, High limit, Language, Alert sounds): writes one setting that is chosen from a list in the menu. Only these
# keys and only valid values: GLUCOSE_UNIT (mgdl or mmol; the other limits in the file are converted), GLUCOSE_LOW and GLUCOSE_HIGH (in the unit in use, the low below
# the high), LANG_CODE (an installed translation, or auto), the four ALERT_SOUND* (a system sound or none; the sound is played once as a sample).
set_cmd() {
  local key=${1:-} val=${2:-} t
  case $key in
    GLUCOSE_UNIT)
      [[ $val == mgdl || $val == mmol ]] || { echo "usage: --set GLUCOSE_UNIT mgdl|mmol" >&2; return 1; }
      convert_thresholds "$val" || { echo "cannot write $CONF" >&2; return 1; } ;;
    GLUCOSE_LOW|GLUCOSE_HIGH)
      t=$val; thr t 0 20 600
      (( t > 0 )) || { echo "not a valid limit: $val" >&2; return 1; }
      if [ "$key" = GLUCOSE_LOW ]; then (( t < GLUCOSE_HIGH )) || { echo "the low limit must be below the high one" >&2; return 1; }
      else (( t > GLUCOSE_LOW )) || { echo "the high limit must be above the low one" >&2; return 1; }; fi ;;
    LANG_CODE)
      if [ "$val" = auto ]; then val=""
      else [[ $val =~ ^[a-z]{2,3}$ && -n "$I18N_DIR" && -f "$I18N_DIR/$val.lang" ]] || { echo "no such language installed: $val" >&2; return 1; }; fi ;;
    ALERT_SOUND|ALERT_SOUND_LOW|ALERT_SOUND_HIGH|ALERT_SOUND_URGENT)
      [[ $val =~ ^[A-Za-z]+$ && $ALERT_SOUNDS == *" $val "* ]] || { echo "not a sound: $val" >&2; return 1; }
      config_set "$key" "$val" || { echo "cannot write $CONF" >&2; return 1; }
      play_sound "$val" 1 </dev/null >/dev/null 2>&1 &
      return 0 ;;
    *) echo "usage: --set GLUCOSE_UNIT|GLUCOSE_LOW|GLUCOSE_HIGH|LANG_CODE|ALERT_SOUND|ALERT_SOUND_LOW|ALERT_SOUND_HIGH|ALERT_SOUND_URGENT VALUE" >&2; return 1 ;;
  esac
  config_set "$key" "$val" || { echo "cannot write $CONF" >&2; return 1; }
}

# setup_cmd: the setup dialogs (Settings -> Setup…): the basics, then, if asked for, the goal, the quiet hours and the limits, then the file and the password.
# The steps share the variables of this function; each ends with 0 (go on), 1 (a mistake, said on stderr) or 2 (the user cancelled a dialog).
setup_cmd() {
  local email region unit lang high yes langs l cur_lang="${LANG_CODE:-}" cur_unit="mg/dL" cur_high="$T_SETUP_NO" pwd_q more
  local goal="" quiet="" trl="" nlo="" nhi="" r bad=0
  [ "$GLUCOSE_UNIT" = mmol ] && cur_unit="mmol/L"
  (( ALERT_HIGH_ON )) && cur_high=$T_SETUP_YES
  setup_ask_basics || { [ $? -eq 2 ] && return 0; return 1; }
  setup_ask_more || { [ $? -eq 2 ] && return 0; return 1; }
  setup_write || return 1
  setup_password
  return 0
}

# setup_ask_basics: the e-mail address, the region, the unit, the language and the high alert.
setup_ask_basics() {
  email=$(note_dialog "$T_SETUP_EMAIL" "$T_SETUP_TITLE" "$EMAIL") || return 2
  email=${email//[[:space:]]/}
  if ! [[ $email =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]]; then
    osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_SETUP_BADMAIL" >/dev/null 2>&1; echo "$T_SETUP_BADMAIL" >&2; return 1
  fi
  region=$(ask_choice "$T_SETUP_REGION" "$REGION" eu eu2 de fr us ca au ap jp ae la) || return 2
  [[ $region =~ ^(eu|eu2|de|fr|us|ca|au|ap|jp|ae|la)$ ]] || return 1
  unit=$(ask_choice "$T_SETUP_UNIT" "$cur_unit" "mg/dL" "mmol/L") || return 2
  langs=("$T_SETUP_AUTO")
  if [ -n "$I18N_DIR" ]; then for l in "$I18N_DIR"/*.lang; do l=${l##*/}; l=${l%.lang}; [[ $l =~ ^[a-z]{2,3}$ ]] && langs+=("$l"); done; fi
  lang=$(ask_choice "$T_SETUP_LANG" "${cur_lang:-$T_SETUP_AUTO}" "${langs[@]}") || return 2
  [ "$lang" = "$T_SETUP_AUTO" ] && lang=""
  [[ $lang =~ ^[a-z]{0,3}$ ]] || return 1
  high=$(ask_choice "$T_SETUP_HIGH" "$cur_high" "$T_SETUP_YES" "$T_SETUP_NO") || return 2
  yes=0; [ "$high" = "$T_SETUP_YES" ] && yes=1
  if [ "$unit" = "mmol/L" ]; then unit=mmol; else unit=mgdl; fi
  return 0
}

# setup_ask_more: the goal, the quiet hours and the limits, only when asked for.
setup_ask_more() {
  # the goal, the quiet hours and the limits only when asked for (an empty goal or training limit keeps what is set; empty quiet hours or night limits mean none)
  more=$(ask_choice "$T_SETUP_MORE" "$T_SETUP_NO" "$T_SETUP_YES" "$T_SETUP_NO") || return 2
  if [ "$more" = "$T_SETUP_YES" ]; then
    local GLUCOSE_UNIT=$unit cur_t cur_n          # the numbers are shown, asked for and written in the unit that was just chosen
    fmt_into cur_t "$TRAINING_LOW"
    goal=$(note_dialog "$T_SETUP_GOAL" "$T_SETUP_TITLE" "$TIR_TARGET") || return 2
    quiet=$(note_dialog "$T_SETUP_QUIET" "$T_SETUP_TITLE" "${QUIET_HOURS:-}") || return 2
    trl=$(note_dialog "$(tr_ "$T_SETUP_TRAINING" "u=$([ "$unit" = mmol ] && echo mmol/L || echo mg/dL)")" "$T_SETUP_TITLE" "$cur_t") || return 2
    nlo=$(note_dialog "$(tr_ "$T_SETUP_NIGHTLOW" "u=$([ "$unit" = mmol ] && echo mmol/L || echo mg/dL)")" "$T_SETUP_TITLE" "$( ((ALERT_LOW_NIGHT)) && { fmt_into cur_n "$ALERT_LOW_NIGHT"; echo "$cur_n"; } )") || return 2
    nhi=$(note_dialog "$(tr_ "$T_SETUP_NIGHTHIGH" "u=$([ "$unit" = mmol ] && echo mmol/L || echo mg/dL)")" "$T_SETUP_TITLE" "$( ((ALERT_HIGH_NIGHT)) && { fmt_into cur_n "$ALERT_HIGH_NIGHT"; echo "$cur_n"; } )") || return 2
    goal=${goal//[[:space:]]/}; quiet=${quiet//[[:space:]]/}; trl=${trl//[[:space:]]/}; nlo=${nlo//[[:space:]]/}; nhi=${nhi//[[:space:]]/}
    [[ $goal =~ ^([0-9]{1,3})?$ ]] && (( 10#${goal:-0} <= 100 )) || bad=1
    for r in $trl $nlo $nhi; do [[ $r =~ ^[0-9]{1,3}(\.[0-9]{1,2})?$ ]] || bad=1; done
    if [ -n "$quiet" ]; then
      local IFS=';'
      for r in $quiet; do [[ $r =~ ^([01][0-9]|2[0-3]):[0-5][0-9]-([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || bad=1; done
      unset IFS
    fi
    if (( bad )); then
      osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_SETUP_BADNUM" >/dev/null 2>&1; echo "$T_SETUP_BADNUM" >&2; return 1
    fi
  fi
  return 0
}

# setup_write: the answers into the config file.
setup_write() {
  if ! { config_set LLU_EMAIL "$email" && config_set LLU_REGION "$region" && config_set GLUCOSE_UNIT "$unit" \
         && config_set LANG_CODE "$lang" && config_set ALERT_HIGH_ON "$yes"; }; then echo "cannot write $CONF" >&2; return 1; fi
  if [ "$more" = "$T_SETUP_YES" ]; then
    if ! { { [ -z "$goal" ] || config_set TIR_TARGET "$goal"; } && config_set QUIET_HOURS "$quiet" && { [ -z "$trl" ] || config_set TRAINING_LOW "$trl"; } \
           && config_set ALERT_LOW_NIGHT "${nlo:-0}" && config_set ALERT_HIGH_NIGHT "${nhi:-0}"; }; then echo "cannot write $CONF" >&2; return 1; fi
  fi
  return 0
}

# setup_password: when the Keychain has no password for the address, offers to open Terminal at the prompt of `security` (the password is never typed into a dialog).
setup_password() {
  if ! security find-generic-password -s librelinkup -a "$email" >/dev/null 2>&1; then
    pwd_q=$(ask_choice "$(tr_ "$T_SETUP_PASSWORD" "e=$email")" "$T_SETUP_YES" "$T_SETUP_YES" "$T_SETUP_NO") || return 0
    if [ "$pwd_q" = "$T_SETUP_YES" ]; then
      osascript -e 'on run argv' -e 'tell application "Terminal"' -e 'activate' -e 'do script (item 1 of argv)' -e 'end tell' -e 'end run' \
        "security add-generic-password -U -s librelinkup -a $email -w" >/dev/null 2>&1
    fi
  fi
  return 0
}

# dispatch_mode ARGS: `script --report DAYS`, `--export DAYS|all`, `--snooze MINUTES|morning|off` and `--note ...` are started
# from the Tools / Notes / Alerts / Reports menus (or a terminal). Each mode does its job and ends the script; any other
# argument (or none: SwiftBar's normal refresh) falls through to the menu below.
dispatch_mode() {
  case ${1:-} in
    --report) generate_report "${2:-14}" ;;
    --sensor-report) sensor_report_cmd ;;
    --export) generate_export "${2:-30}" ;;
    --pdf)    pdf_cmd "${2:-14}" ;;
    --visit)  CGM_REPORT_BRIEF=1 pdf_cmd "${2:-14}" ;;
    --snooze) snooze_cmd "${2:-}" ;;
    --training) training_cmd "${2:-}" ;;
    --note)   shift; note_cmd "$@" ;;
    --show-error) show_error_cmd ;;
    --doctor) doctor_cmd "${2:-}" ;;
    --setup) setup_cmd ;;
    --toggle) toggle_cmd "${2:-}" ;;
    --set) set_cmd "${2:-}" "${3:-}" ;;
    --play) play_cmd "${2:-}" ;;
    --meal-word) meal_word_cmd "${2:-}" ;;
    --started) state_save "$CACHE_DIR/started" 1 ;;
    *) return 0 ;;                       # no mode: SwiftBar's normal refresh
  esac
  exit $?                                # the mode is done: its status is the status of the script
}
