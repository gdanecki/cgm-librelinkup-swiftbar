# --- Menu ---
# Menu: the dropdown below the title (notes, the footer with its submenus, the statistics, the A1C, the sensor and the Info rows).

# SwiftBar greys out items without any action, and a greyed-out parent item does not open its submenu. So
# both parent items and the informational rows of a submenu get a harmless action: clicking
# a row does nothing, and a parent item opens its submenu (its action is not run then).
NOOP="shell=/usr/bin/true terminal=false"

# safe_path PATH: the path goes into shell= parameters in the menu without quotes, so it may only contain
# safe characters (no spaces, quotes, "|" etc.); otherwise the item is not shown.
safe_path() { [[ $1 =~ ^[A-Za-z0-9._/~+@-]+$ ]]; }

# print_note_presets: one-click notes for the Tools submenu. NOTE_PRESETS is ";"-separated (default: the translation's
# T_NOTE_PRESETS; an empty value switches them off); at most 6 entries of up to 30 characters. The text goes into a
# quoted SwiftBar parameter, so entries holding anything that could break out of it are left out.
note_preset_ok() {
  local p=$1 c
  for c in '"' "'" '|' '\' '`' '$' '=' '<' '>'; do [[ $p == *"$c"* ]] && return 1; done
  [[ $p != *[[:cntrl:]]* ]]
}

# note_icons TEXT: the symbols that go in front of a note in the menu, each for the words in a list: an apple for a meal (MEAL_WORDS), a flexed arm
# for activity (ACTIVITY_WORDS) and a syringe for insulin (INSULIN_WORDS); a space follows them. Only the menu label has them: the text that is saved
# stays as it is.
note_icons() {
  local ic=""
  is_meal_note "$1" && ic="🍎"
  note_in_list "$1" "${ACTIVITY_WORDS-$T_ACTIVITY_WORDS}" && ic="$ic💪"
  note_in_list "$1" "${INSULIN_WORDS-$T_INSULIN_WORDS}" && ic="$ic💉"
  [ -n "$ic" ] && printf '%s ' "$ic"
  return 0
}

print_note_presets() {
  local presets=${NOTE_PRESETS-$T_NOTE_PRESETS} p cnt=0 IFS=';'
  for p in $presets; do
    p=${p#"${p%%[![:space:]]*}"}; p=${p%"${p##*[![:space:]]}"}
    if [ -z "$p" ] || (( ${#p} > 30 )) || ! note_preset_ok "$p"; then continue; fi
    menu_run 1 "$(note_icons "$p")$(tr_ "$T_TOOL_NOTE_PRESET" "n=$p")" 1 --note "\"$p\""
    (( ++cnt >= 6 )) && break
  done
}

# print_note_recent: the last NOTE_RECENT distinct notes you wrote (newest first), as one-click notes in a submenu "Recent" (one level deeper), apart from
# the presets and the notes that are not safe in a menu parameter. No note, no submenu. "Clear recent notes" (--note --clear-recent) remembers how many
# lines notes.csv has (cache/recent.cleared): only the notes added after that are offered again; the notes themselves stay in the file.
print_note_recent() {
  local f="$LOG_DIR/notes.csv" line t cnt=0 seen=";" presets=${NOTE_PRESETS-$T_NOTE_PRESETS} p rec="" cleared=0 IFS
  (( NOTE_RECENT > 0 )) && [ -s "$f" ] || return 0
  state_load "$CACHE_DIR/recent.cleared" cleared
  IFS=';'; for p in $presets; do p=${p#"${p%%[![:space:]]*}"}; p=${p%"${p##*[![:space:]]}"}; seen="$seen$p;"; done; unset IFS
  while IFS= read -r line; do
    [[ $line == *,*,*,* && $line != "epoch,date,time,note" ]] || continue            # not the header
    t=${line#*,}; t=${t#*,}; t=${t#*,}
    t=${t#"${t%%[![:space:]]*}"}; t=${t%"${t##*[![:space:]]}"}
    if [ -z "$t" ] || (( ${#t} > 30 )) || ! note_preset_ok "$t"; then continue; fi
    [[ $seen == *";$t;"* ]] && continue
    seen="$seen$t;"
    rec="$rec$(menu_run 2 "$(note_icons "$t")$(tr_ "$T_TOOL_NOTE_PRESET" "n=$t")" 1 --note "\"$t\"")"$'\n'
    (( ++cnt >= NOTE_RECENT )) && break
  done < <(tail -n +$(( 10#$cleared + 1 )) "$f" 2>/dev/null | tail -n 60 | sed '1!G;h;$!d')
  if [ -n "$rec" ]; then
    menu_parent 1 "$T_TOOL_RECENT"; printf '%s' "$rec"
    menu_run 2 "$T_TOOL_RECENT_CLEAR" 1 --note --clear-recent
  fi
  return 0
}

# print_note_undo: "Undo last note: <text>" while notes.csv has a note. The text is shortened and stripped of anything that
# could start a SwiftBar parameter ("|"), since a note is free text.
# meal_word_ok WORD: a word that may be added to MEAL_WORDS_EXTRA from the menu: 3 to 20 characters, no space, no ";" and nothing that means something in a config file
# or a menu line; letters of any language.
meal_word_ok() {
  local re='^[^[:cntrl:][:space:];|="'"'"'\\`$<>&#]{3,20}$'
  [[ $1 =~ $re ]]
}

# print_note_mealwords: in Notes -> More…, "Count as a meal": the first words of your recent notes that are not meal, activity or insulin words yet, each an item that
# adds the word to MEAL_WORDS_EXTRA (at most five), and "Clear list" (--meal-word --clear) remembers how many lines notes.csv has (cache/mealwords.cleared): only the
# notes added after that give words again; the notes themselves stay. A note such as "Coffee with milk" is then a meal in the reports from now on. The submenu is always there; with no candidate it says so.
print_note_mealwords() {
  local f="$LOG_DIR/notes.csv" w cnt=0 items="" seen=" " cleared=0
  state_load "$CACHE_DIR/mealwords.cleared" cleared
  while IFS= read -r w; do
    meal_word_ok "$w" || continue
    [[ $seen == *" $w "* ]] && continue
    is_meal_note "$w" && continue
    note_in_list "$w" "${ACTIVITY_WORDS-$T_ACTIVITY_WORDS}" && continue
    note_in_list "$w" "${INSULIN_WORDS-$T_INSULIN_WORDS}" && continue
    seen="$seen$w "
    items="$items$(menu_run 3 "$w" 1 --meal-word "$w")"$'\n'
    (( ++cnt >= 5 )) && break
  done < <(tail -n +$(( 10#$cleared + 1 )) "$f" 2>/dev/null | tail -n 60 | sed '1!G;h;$!d' | awk -F, 'NR > 0 && $1 ~ /^[0-9]+$/ { t = $4; sub(/^[ \t]+/, "", t); split(t, k, /[ \t]+/); w = tolower(k[1]); sub(/[.,;:!?]+$/, "", w); if (w != "") print w }')
  menu_parent 2 "$T_TOOL_MEALWORDS"
  if [ -n "$items" ]; then
    printf '%s' "$items"
    menu_run 3 "$T_TOOL_MEALWORDS_CLEAR" 1 --meal-word --clear
  else menu_parent 3 "$T_TOOL_MEALWORDS_NONE"; fi
}

print_note_undo() {
  local f="$LOG_DIR/notes.csv" last t
  [ -s "$f" ] || return 0
  last=$(tail -n 1 "$f" 2>/dev/null)
  [[ $last == epoch,date,time,note || $last != *,*,*,* ]] && return 0
  t=${last#*,}; t=${t#*,}; t=${t#*,}
  t=${t//|/ }; t=${t//[[:cntrl:]]/}
  (( ${#t} > 30 )) && t="${t:0:29}…"
  menu_run 2 "$(tr_ "$T_TOOL_NOTE_UNDO" "n=$t")" 1 --note --undo
}

# cfg_warn_text I: the text of the I-th configuration warning, in the user's language.
cfg_warn_text() {
  local i=$1
  case ${WK[$i]} in
    unknown)  tr_ "$T_CFG_UNKNOWN" "k=${WKEY[$i]}" ;;
    i18n)     tr_ "$T_CFG_I18N" "k=${WKEY[$i]}" ;;
    line)     tr_ "$T_CFG_LINE" "n=${WKEY[$i]}" ;;
    adjusted) tr_ "$T_CFG_ADJUSTED" "k=${WKEY[$i]}" "v=${WVAL[$i]}" "d=${WDEF[$i]}" ;;
    range)    tr_ "$T_CFG_RANGE" "l=${WVAL[$i]}" "h=${WDEF[$i]}" ;;
    *)        tr_ "$T_CFG_INVALID" "k=${WKEY[$i]}" "v=${WVAL[$i]}" "d=${WDEF[$i]}" ;;
  esac
}

# menu_choices LEVEL KEY TITLE CURRENT VALUE|LABEL...: a submenu to pick one value of a setting: the title with the label of the current value, then an item for each value
# (checked when it is the current one); a click runs `--set KEY VALUE`.
menu_choices() {
  local lv=$1 key=$2 title=$3 cur=$4 shown="" item v l mark
  shift 4
  for item in "$@"; do v=${item%%|*}; [ "$v" = "$cur" ] && shown=${item#*|}; done
  menu_parent "$lv" "$title: ${shown:-$cur}"
  for item in "$@"; do
    v=${item%%|*}; l=${item#*|}
    mark=□; [ "$v" = "$cur" ] && mark=■
    menu_run $(( lv + 1 )) "$mark $l" 1 --set "$key" "$v"
  done
}

# print_settings_lists: the entries of Settings that are chosen from a list: the unit, the low and the high limit, each a submenu whose current
# value has a check mark (U+25A0, the others U+25A1). They run `--set KEY VALUE`. The limits offered are in the unit in use.
print_settings_lists() {
  local lv=${1:-1} cur lows highs v k name sn mark
  menu_parent "$lv" "$T_TOOL_UNIT: $UNIT_TXT"
  for v in mgdl mmol; do
    mark=□; [ "$GLUCOSE_UNIT" = "$v" ] && mark=■
    menu_run $(( lv + 1 )) "$mark $([ "$v" = mmol ] && echo mmol/L || echo mg/dL)" 1 --set GLUCOSE_UNIT "$v"
  done
  if [ "$GLUCOSE_UNIT" = mmol ]; then lows="3.3 3.6 3.9 4.2 4.4 5.0"; highs="7.8 8.3 8.9 10.0 11.1 12.2 13.9"
  else lows="60 65 70 75 80 90"; highs="140 150 160 180 200 220 250"; fi
  for k in GLUCOSE_LOW GLUCOSE_HIGH; do
    if [ "$k" = GLUCOSE_LOW ]; then name=$T_TOOL_LOWLIMIT; v=$lows; else name=$T_TOOL_HIGHLIMIT; v=$highs; fi
    fmt_into cur "${!k}"
    menu_parent "$lv" "$name: $cur $UNIT_TXT"
    for sn in $v; do
      mark=□; [ "$sn" = "$cur" ] && mark=■
      menu_run $(( lv + 1 )) "$mark $sn $UNIT_TXT" 1 --set "$k" "$sn"
    done
  done
}

# print_limits_menu: "Unit and limits", a submenu of Settings: the unit, the low and the high limit, the limits of the night and of the training mode (0 = off; the values
# are in the unit in use) and the goal for the time in range.
print_limits_menu() {
  local lv=2 k name list v cur raw nlow nhigh train
  local -a choices
  menu_parent 1 "$T_TOOL_LIMITS"
  print_settings_lists "$lv"
  if [ "$GLUCOSE_UNIT" = mmol ]; then nlow="4.4 5.0 5.6 6.1"; nhigh="8.9 10.0 11.1 12.2 13.9"; train="5.0 5.6 6.1 6.7 7.2 7.8"
  else nlow="80 90 100 110"; nhigh="160 180 200 220 250"; train="90 100 110 120 130 140"; fi
  for k in ALERT_LOW_NIGHT ALERT_HIGH_NIGHT TRAINING_LOW; do
    case $k in
      ALERT_LOW_NIGHT) name=$T_TOOL_NIGHTLOW; list=$nlow ;;
      ALERT_HIGH_NIGHT) name=$T_TOOL_NIGHTHIGH; list=$nhigh ;;
      *) name=$T_TOOL_TRAININGLIMIT; list=$train ;;
    esac
    raw=${!k}; cur=0; (( raw > 0 )) && fmt_into cur "$raw"
    choices=("0|$T_TOOL_OFF")
    for v in $list; do choices+=("$v|$v $UNIT_TXT"); done
    menu_choices "$lv" "$k" "$name" "$cur" "${choices[@]}"
  done
  choices=(); for v in 50 60 70 80 90; do choices+=("$v|$v%"); done
  menu_choices "$lv" TIR_TARGET "$T_TOOL_GOAL" "$TIR_TARGET" "${choices[@]}"
}

# print_timing_menu: "Hours and repeating", a submenu of Settings: the hours of the night (NIGHT_START and NIGHT_END, written together as NIGHT_HOURS), the quiet hours and the minutes
# between two alerts.
print_timing_menu() {
  local lv=2 v
  local -a choices
  menu_parent 1 "$T_TOOL_TIMING"
  choices=(); for v in 21-6 22-6 22-7 23-7 0-6; do choices+=("$v|$(printf '%02d:00-%02d:00' "${v%-*}" "${v#*-}")"); done
  menu_choices "$lv" NIGHT_HOURS "$T_TOOL_NIGHT" "$NIGHT_START-$NIGHT_END" "${choices[@]}"
  choices=("off|$T_TOOL_OFF")
  for v in 21:00-07:00 22:00-07:00 22:30-07:00 23:00-06:00 00:00-06:00; do choices+=("$v|$v"); done
  menu_choices "$lv" QUIET_HOURS "$T_TOOL_QUIET" "${QUIET_HOURS:-off}" "${choices[@]}"
  choices=(); for v in 5 10 15 20 30 60; do choices+=("$v|$(tr_ "$T_SPAN_M" "m=$v")"); done
  menu_choices "$lv" ALERT_REPEAT_MIN "$T_TOOL_REPEAT" "$ALERT_REPEAT_MIN" "${choices[@]}"
}

# print_language_menu: Language, a submenu of Settings: Automatic (the language of macOS) and every installed translation by its own name, the one that is set
# checked. Only when there is a choice (two or more translations). It runs `--set LANG_CODE code` (auto for the automatic one).
print_language_menu() {
  local lv=${1:-1} c n mark lang_codes=() lang_names=()
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    n=$(lang_name "$I18N_DIR/$c.lang") || n=$c
    lang_codes+=("$c"); lang_names+=("$n")
  done < <(installed_languages)
  (( ${#lang_codes[@]} >= 2 )) || return 0
  menu_parent "$lv" "$T_TOOL_LANGUAGE: ${T_LANG_NAME:-$LANG_CODE}"      # (the name of the language in use is in its own file, already loaded)
  mark=□; [ -z "$LANG_SETTING" ] && mark=■
  menu_run $(( lv + 1 )) "$mark $T_TOOL_LANGAUTO" 1 --set LANG_CODE auto
  for c in "${!lang_codes[@]}"; do
    mark=□; [ "${lang_codes[c]}" = "$LANG_SETTING" ] && mark=■
    menu_run $(( lv + 1 )) "$mark ${lang_names[c]}" 1 --set LANG_CODE "${lang_codes[c]}"
  done
}

# print_sound_menu LEVEL: Alert sounds (a submenu of Settings, so LEVEL 1): the sound of each kind of alert, chosen from a list (the current one is checked), and a list to listen to them without choosing.
print_sound_menu() {
  local k name sn mark lv=${1:-1}      # the level of the submenu itself (1: in Settings, which is in the main menu)
  menu_parent "$lv" "$T_TOOL_SOUNDS"
  menu_parent $(( lv + 1 )) "$T_SOUND_LISTEN"
  for sn in $ALERT_SOUNDS; do
    [ "$sn" = none ] || menu_run $(( lv + 2 )) "$sn" 0 --play "$sn"
  done
  for k in ALERT_SOUND_LOW ALERT_SOUND_HIGH ALERT_SOUND_URGENT ALERT_SOUND; do
    case $k in
      ALERT_SOUND_LOW) name=$T_SOUND_LOW ;;
      ALERT_SOUND_HIGH) name=$T_SOUND_HIGH ;;
      ALERT_SOUND_URGENT) name=$T_SOUND_URGENT ;;
      *) name=$T_SOUND_OTHER ;;
    esac
    menu_parent $(( lv + 1 )) "$name: $([ "${!k}" = none ] && echo "$T_SOUND_NONE" || echo "${!k}")"
    for sn in $ALERT_SOUNDS; do
      mark=□; [ "$sn" = "${!k}" ] && mark=■
      menu_run $(( lv + 2 )) "$mark $([ "$sn" = none ] && echo "$T_SOUND_NONE" || echo "$sn")" 1 --set "$k" "$sn"
    done
  done
}


# menu_prefix VAR LEVEL: VAR = the dashes in front of an item of that level (two for each level).
menu_prefix() {
  local _mp_i _mp_d=""
  for (( _mp_i = 0; _mp_i < $2; _mp_i++ )); do _mp_d="$_mp_d--"; done
  printf -v "$1" %s "$_mp_d"
}

# menu_line LEVEL TEXT [ATTRIBUTES]: one line of the dropdown. LEVEL 0 is a line of the main menu, 1 an item of its submenu (SwiftBar: "--"), 2 an item of
# a submenu of that (four dashes), and so on; the attributes follow " | ".
menu_line() {
  local d
  menu_prefix d "$1"
  if [ -n "${3:-}" ]; then echo "$d$2 | $3"; else echo "$d$2"; fi
}

# menu_parent LEVEL TEXT: a line that only opens a submenu.
menu_parent() { menu_line "$1" "$2" "$NOOP"; }

# menu_run LEVEL TEXT REFRESH ARG...: an item that starts this script with the arguments (SELF is an absolute, safe path where this is used); REFRESH 1
# refreshes the menu afterwards.
menu_run() {
  local lv=$1 text=$2 refresh=$3 attrs n=0 a
  shift 3
  attrs="shell=$SELF"
  for a in "$@"; do n=$(( n + 1 )); attrs="$attrs param$n=$a"; done
  attrs="$attrs terminal=false"
  [ "$refresh" = 1 ] && attrs="$attrs refresh=true"
  menu_line "$lv" "$text" "$attrs"
}

# menu_toggle LEVEL KEY TEXT: a yes/no setting with its check box (U+25A0 on, U+25A1 off); a click flips it in the config file and refreshes.
menu_toggle() {
  local box=□
  (( ${!2} )) && box=■
  menu_run "$1" "$box $3" 1 --toggle "$2"
}

# menu_script_ok: the script path is absolute and safe to put in the menu (the items that start the script need it).
menu_script_ok() { [[ $SELF == /* ]] && safe_path "$SELF"; }

# health_count: HEALTH_N = how many things need a look, from what a refresh already knows (no extra request): configuration warnings, no connection
# or an old reading, a rejected sign-in waiting to be retried, a log folder that cannot be written to. The Diagnostics entry shows it.
health_count() {
  HEALTH_N=${#WK[@]}
  { [ -n "${offline:-}" ] || [ -n "${stale:-}" ]; } && HEALTH_N=$(( HEALTH_N + 1 ))
  [ -e "$LOGIN_FAIL" ] && HEALTH_N=$(( HEALTH_N + 1 ))
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && [ ! -w "$LOG_DIR" ] && HEALTH_N=$(( HEALTH_N + 1 ))
  return 0
}

# print_footer: the lower part of the menu: the configuration warnings, the getting started list, then Notes, Alerts, Reports, Settings and Tools, each one a submenu (items one level down).
# It is also shown on error screens (where the tools are needed most).
print_footer() {
  echo "---"
  print_config_warnings
  print_start_menu
  print_notes_menu
  print_alerts_menu
  print_reports_menu
  print_settings_menu
  print_tools_menu
}

# print_config_warnings: the mistakes in the settings, in one submenu (if any).
print_config_warnings() {
  local i t
  (( ${#WK[@]} > 0 )) || return 0
  echo "⚠️ $(tr_ "$T_CFG_TITLE" "n=${#WK[@]}") | color=orange $NOOP"
  for i in "${!WK[@]}"; do
    t=$(cfg_warn_text "$i")
    menu_parent 1 "${t//|/}"
  done
}

# print_start_menu: "Getting started", a short list for the first days, on the normal screen only: logging is on, a first note is written, a first report was
# made. Each step that is not done is an item that does it. The list goes away by itself when all three are done, or when "Hide this list" (--started) is clicked;
# cache/started remembers that.
print_start_menu() {
  local done_n=0 total=3 f="$LOG_DIR/notes.csv" lines=0 hidden=0
  [ -n "${INFO_ROWS:-}" ] && menu_script_ok || return 0
  state_load "$CACHE_DIR/started" hidden
  (( hidden )) && return 0
  local log_ok=0 note_ok=0 rep_ok=0
  [ -n "$LOG_DIR" ] && log_ok=1
  if [ -s "$f" ]; then lines=$(wc -l < "$f"); (( lines > 1 )) && note_ok=1; fi
  compgen -G "$BASE/report/report-*.html" >/dev/null && rep_ok=1
  done_n=$(( log_ok + note_ok + rep_ok ))
  if (( done_n == total )); then state_save "$CACHE_DIR/started" 1; return 0; fi
  menu_parent 0 "$(tr_ "$T_START_TITLE" "n=$done_n" "t=$total")"
  if (( log_ok )); then menu_parent 1 "✓ $T_START_LOG_DONE"; else menu_run 1 "□ $T_START_LOG" 1 --toggle LOG_ENABLED; fi
  if (( note_ok )); then menu_parent 1 "✓ $T_START_NOTE_DONE"
  elif (( log_ok )); then menu_run 1 "□ $T_START_NOTE" 1 --note
  else menu_parent 1 "□ $T_START_NOTE"; fi
  if (( rep_ok )); then menu_parent 1 "✓ $T_START_REPORT_DONE"
  elif (( log_ok )); then menu_run 1 "□ $T_START_REPORT" 0 --report 7
  else menu_parent 1 "□ $T_START_REPORT"; fi
  menu_run 1 "$T_START_HIDE" 1 --started
}

# print_notes_menu: add a note to the log (the plugin script itself is started with --note; without text it asks for it) and the one-click presets.
# Needs logging, and an absolute, safe script path.
print_notes_menu() {
  [ -n "$LOG_DIR" ] && menu_script_ok || return 0
  menu_parent 0 "$T_NOTES"
  menu_run 1 "$T_TOOL_NOTE" 1 --note
  print_note_presets
  print_note_recent
  # the less common ones, one level deeper
  menu_parent 1 "$T_TOOL_MORE"
  menu_run 2 "$T_TOOL_NOTE_EARLIER" 1 --note --ago ask
  print_note_undo
  print_note_mealwords
}

# print_alerts_menu: the alert snooze (the plugin script itself is started with --snooze) and the training mode. Needs an absolute, safe script path.
print_alerts_menu() {
  menu_script_ok || return 0
  menu_parent 0 "$T_ALERTS"
  if snoozed; then
    menu_run 1 "$T_TOOL_UNSNOOZE" 1 --snooze off
  else
    menu_run 1 "$T_TOOL_SNOOZE_30" 1 --snooze 30
    menu_run 1 "$T_TOOL_SNOOZE_120" 1 --snooze 120
    menu_run 1 "$T_TOOL_SNOOZE_MORNING" 1 --snooze morning
  fi
  # the training mode is a submenu of its own: the two durations, or the end of it while it lasts
  if training_active; then
    menu_parent 1 "$T_TOOL_TRAINING"
    menu_run 2 "$T_TOOL_TRAINING_OFF" 1 --training off
  elif (( TRAINING_LOW > GLUCOSE_LOW )); then
    menu_parent 1 "$T_TOOL_TRAINING"
    menu_run 2 "$T_TOOL_TRAINING_60" 1 --training 60
    menu_run 2 "$T_TOOL_TRAINING_120" 1 --training 120
  fi
  # what is alerted about, each with its check box (the sounds of the alerts are in Settings)
  menu_toggle 1 ALERT_LOW_ON "$T_TOOL_ALERT_LOW"
  menu_toggle 1 ALERT_HIGH_ON "$T_TOOL_ALERT_HIGH"
  menu_toggle 1 ALERT_PREDICT_ON "$T_TOOL_PREDICT"
  menu_toggle 1 ALERT_NODATA_ON "$T_TOOL_NODATA"
  menu_toggle 1 ALERT_STUCK_ON "$T_TOOL_STUCK"
  menu_toggle 1 ALERT_POSTMEAL_ON "$T_TOOL_POSTMEAL"
}

# print_reports_menu: HTML reports (7 and 14 days, the rest in "More…") from the log; the plugin script itself is started with --report. Then the CSV export of the log and the reports that are made by themselves.
print_reports_menu() {
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && menu_script_ok || return 0
  menu_parent 0 "$T_REPORTS"
  menu_run 1 "$(tr_ "$T_TOOL_REPORT" "n=7")" 0 --report 7
  menu_run 1 "$(tr_ "$T_TOOL_REPORT" "n=14")" 0 --report 14
  # everything else is one level deeper, in "More…"
  menu_parent 1 "$T_TOOL_MORE"
  menu_run 2 "$T_TOOL_VISIT" 0 --visit 14
  menu_run 2 "$(tr_ "$T_TOOL_PDF" "n=14")" 0 --pdf 14
  menu_run 2 "$T_TOOL_REPORT_MONTH" 0 --report month
  menu_run 2 "$T_TOOL_REPORT_LAST" 0 --report last-month
  menu_run 2 "$T_TOOL_REPORT_RANGE" 0 --report ask
  if sensor_starts_known; then menu_run 2 "$T_TOOL_SENSORREPORT" 0 --sensor-report; fi
  if [ -d "$BASE/report/archive" ] && safe_path "$BASE/report/archive"; then menu_line 2 "$T_TOOL_REPORT_ARCHIVE" "shell=/usr/bin/open param1=$BASE/report/archive terminal=false"; fi
  # CSV export of the log; the plugin script itself is started with --export.
  menu_run 1 "$T_TOOL_EXPORT_30" 0 --export 30
  menu_run 1 "$T_TOOL_EXPORT_ALL" 0 --export all
  # the reports that are made by themselves, each with its check box
  menu_toggle 1 REPORT_AUTO "$T_TOOL_REPORTAUTO"
  menu_toggle 1 SENSOR_REPORT_ON "$T_TOOL_SENSORREPORT_AUTO"
}

# print_tools_menu: Info (the facts about the reading) and the tools: the log folder, the diagnostics, signing in again, About.
print_tools_menu() {
  menu_parent 0 "$T_TOOLS"
  # Info, the first submenu of Tools: the time of the measurement, the change and the sensor (only on the normal screen; error screens have no reading).
  if [ -n "${INFO_ROWS:-}" ]; then
    menu_parent 1 "$T_INFO"
    printf '%s' "$INFO_ROWS"
  fi
  local newer; newer=$(update_newer)
  [ -n "$newer" ] && menu_line 1 "⬆️ $(tr_ "$T_UPDATE_AVAILABLE" "v=$newer" "c=$VERSION")" "href=https://github.com/gdanecki/cgm-librelinkup-swiftbar/releases/latest color=blue"
  if [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && safe_path "$LOG_DIR"; then
    menu_line 1 "$T_TOOL_LOGS" "shell=/usr/bin/open param1=$LOG_DIR terminal=false"
  fi
  # Diagnostics: a report of the installation and the connection, opened in a text editor; the label says whether anything needs a look.
  if menu_script_ok; then
    health_count
    if (( HEALTH_N > 0 )); then menu_line 1 "⚠️ $T_TOOL_DOCTOR: $(tr_ "$T_HEALTH_N" "n=$HEALTH_N")" "shell=$SELF param1=--doctor param2=--open terminal=false color=orange"
    else menu_run 1 "$T_TOOL_DOCTOR: $T_HEALTH_OK" 0 --doctor --open; fi
  fi
  # Forgets the session and the pause after a rejected sign-in: the next refresh signs in from scratch.
  if { [ -e "$CACHE" ] || [ -e "$LOGIN_FAIL" ]; } && safe_path "$CACHE" && safe_path "$LOGIN_FAIL"; then
    menu_line 1 "$T_TOOL_RELOGIN" "shell=/bin/rm param1=-f param2=$CACHE param3=$LOGIN_FAIL terminal=false refresh=true"
  fi
  menu_line 1 "$T_TOOL_COFFEE" "href=https://buycoffee.to/gdanecki"
  menu_line 1 "$T_TOOL_ABOUT (v$VERSION)" "href=https://github.com/gdanecki/cgm-librelinkup-swiftbar"
}

# print_settings_menu: Settings, a menu of its own in the main menu: the general settings. The switches that take effect at once have a check box (the chart in front
# of the value in the menu bar, which only the image style has, the daily summary and the Shortcuts), then the lists (unit, limits), the config file in an
# editor (it is first created with an empty LLU_EMAIL if it is missing) and the setup dialogs. The alerts have their own menu, and so do the reports.
print_settings_menu() {
  local script_ok=0 conf_ok=0
  menu_script_ok && script_ok=1
  safe_path "$CONF" && safe_path "$BASE" && conf_ok=1
  (( script_ok || conf_ok )) || return 0
  menu_parent 0 "$T_TOOL_SETTINGS"
  if (( script_ok )); then
    [ "$MENUBAR_STYLE" = image ] && menu_toggle 1 MENUBAR_CHART "$T_TOOL_CHART"
    menu_toggle 1 DAILY_SUMMARY_ON "$T_TOOL_DAILY"
    menu_toggle 1 SHORTCUT_ON "$T_TOOL_SHORTCUT"
    menu_toggle 1 UPDATE_CHECK_ON "$T_TOOL_UPDATE"
    print_language_menu 1
    print_sound_menu 1
    print_limits_menu
    print_timing_menu
  fi
  if (( conf_ok )); then
    menu_line 1 "$T_TOOL_CONFIG" "shell=/bin/sh param1=-c param2=\"if [ ! -e $CONF ]; then mkdir -p $BASE; echo LLU_EMAIL= > $CONF; fi; open -e $CONF\" terminal=false"
  fi
  (( script_ok )) && menu_run 1 "$T_TOOL_SETUP" 1 --setup
}

# print_stats [today]: the "Last 24 h" submenu (with "today": the "Today" one, from midnight) with the chart in its header. When the log covers less than 23 of the
# 24 hours the header says how many hours of data the numbers are based on.
print_stats() {
  local a b c lo hi sd lowest title
  compute_stats "${1:-}" || return 0
  fmt_into a "$s_min"; fmt_into b "$s_max"; fmt_into c "$s_avg"; fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"
  fmt_into sd "$s_sd"
  title=$T_STATS_TITLE
  if [ "${1:-}" = today ]; then title=$T_TODAY_TITLE
  elif (( s_hrs < 23 )); then title=$(tr_ "$T_STATS_TITLE_PART" "h=$s_hrs"); fi
  echo "$title  $s_spark | $NOOP"
  menu_parent 1 "$(tr_ "$T_STATS_COUNT" "n=$s_n")"
  menu_parent 1 "$(tr_ "$T_STATS_MINMAX" "a=$a" "b=$b" "u=$UNIT_TXT")"
  menu_parent 1 "$(tr_ "$T_STATS_AVG" "a=$c" "u=$UNIT_TXT")"
  menu_parent 1 "$(tr_ "$T_STATS_TIR" "lo=$lo" "hi=$hi" "u=$UNIT_TXT" "r=$s_in")"
  menu_parent 1 "$(tr_ "$T_STATS_OUT" "b=$s_below" "a=$s_above")"
  if (( TIR_TARGET > 0 )); then
    local gf=$(( s_in * 10 / TIR_TARGET )) gb="" gi gs
    (( gf > 10 )) && gf=10
    for (( gi = 0; gi < 10; gi++ )); do (( gi < gf )) && gb="$gb▰" || gb="$gb▱"; done
    if (( s_in >= TIR_TARGET )); then gs=$(tr_ "$T_STATS_GOAL_MET" "r=$s_in"); else gs=$(tr_ "$T_STATS_GOAL_TODO" "d=$(( TIR_TARGET - s_in ))" "r=$s_in"); fi
    menu_parent 1 "$(tr_ "$T_STATS_GOAL" "g=$TIR_TARGET" "bar=$gb" "st=$gs")"
  fi
  menu_parent 1 "$(tr_ "$T_STATS_VAR" "s=$sd" "u=$UNIT_TXT" "c=$s_cv")"
  if (( s_epn > 0 )); then     # low episodes: count, total minutes and the lowest value
    fmt_into lowest "$s_eplow"
    menu_parent 1 "$(tr_ "$T_STATS_LOWS" "lo=$lo" "n=$s_epn" "m=$s_epmin" "v=$lowest" "u=$UNIT_TXT")"
  fi
}

# print_gmi: the GMI submenu for 14/30/90-day windows; the header shows the first reliable value.
print_gmi() {
  local d n line mean g cov best_g="" best_d="" rows="" disp
  (( GMI_ENABLED )) && [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 0
  gmi_refresh
  [ -r "$GMI_FILE" ] || { echo "$T_GMI_CALC | $NOOP"; return 0; }
  for d in 14 30 90; do printf -v "gm_$d" %s ""; printf -v "gg_$d" %s ""; printf -v "gc_$d" %s 0; done
  { read -r line   # first line: computation time
    while IFS='|' read -r d mean g cov; do
      [[ $d =~ ^(14|30|90)$ && $mean =~ ^[0-9]{1,4}$ && $g =~ ^[0-9]{1,2}\.[0-9]$ && $cov =~ ^[0-9]{1,3}$ ]] || continue
      printf -v "gm_$d" %s "$mean"; printf -v "gg_$d" %s "$g"; printf -v "gc_$d" %s "$cov"
    done; } < "$GMI_FILE"
  for d in 14 30 90; do
    n=gg_$d; g=${!n}; n=gc_$d; cov=${!n}; n=gm_$d; mean=${!n}   # indirect reference, no eval
    if [ -n "$g" ] && (( cov >= GMI_MIN_COVERAGE )); then
      [ -n "$best_g" ] || { best_g=$g; best_d=$d; }
      fmt_into disp "$mean"
      rows="$rows--$(tr_ "$T_GMI_ROW" "d=$d" "g=$g" "m=$disp" "u=$UNIT_TXT" "c=$cov") | $NOOP"$'\n'
    else
      rows="$rows--$(tr_ "$T_GMI_LOW" "d=$d" "c=$cov") | $NOOP"$'\n'
    fi
  done
  if [ -n "$best_g" ]; then echo "$(tr_ "$T_GMI_TITLE" "g=$best_g" "d=$best_d") | $NOOP"
  else echo "$T_GMI_NONE | $NOOP"; fi
  printf '%s' "$rows"
  # The last row opens the ADA page about A1C in the browser (what it is and how to interpret it).
  menu_line 1 "$T_GMI_NOTE" "href=https://diabetes.org/about-diabetes/a1c"
}

# print_sensor: one dropdown line with the sensor's age and remaining time. Orange when less than a day
# is left, red once the nominal wear time has passed; during warm-up it shows the minutes left.
print_sensor() {
  local el rem line color="" sub=0 sa sl sh
  (( SENSOR_DAYS > 0 )) || return 0
  sensor_load
  [[ $s_a =~ ^[0-9]{9,11}$ ]] || return 0
  el=$(( NOW - s_a ))
  (( el >= 0 && el < 400 * 86400 )) || return 0           # ignore nonsense values
  if [[ $s_w =~ ^[0-9]+$ ]] && (( s_w > 0 && el < s_w * 60 )); then
    tr_ "$T_SENSOR_WARMUP" "n=$(( (s_w * 60 - el + 59) / 60 ))"; echo; return 0
  fi
  rem=$(( SENSOR_DAYS * 86400 - el ))
  if (( rem > 0 )); then
    line=$(tr_ "$T_SENSOR" "n=$(( el / 86400 + 1 ))" "t=$SENSOR_DAYS" "l=$(fmt_span "$rem")")
    (( rem < 86400 )) && color="color=orange"
  else
    line=$(tr_ "$T_SENSOR_EXPIRED" "l=$(fmt_span $(( -rem )))"); color="color=red"
  fi
  # the numbers of this sensor go in a submenu of the line
  (( STATS_ENABLED )) && compute_sensor_stats && sub=1
  if (( sub )); then echo "$line | $NOOP${color:+ $color}"
  elif [ -n "$color" ]; then echo "$line | $color"
  else echo "$line"; fi
  if (( sub )); then
    fmt_into sa "$ss_avg"; fmt_into sl "$GLUCOSE_LOW"; fmt_into sh "$GLUCOSE_HIGH"
    menu_parent 1 "$(tr_ "$T_SENSOR_STATS_SINCE" "d=$(date -r "$s_a" '+%Y-%m-%d %H:%M')" "n=$ss_n")"
    menu_parent 1 "$(tr_ "$T_SENSOR_STATS_AVG" "a=$sa" "u=$UNIT_TXT" "c=$ss_cv")"
    menu_parent 1 "$(tr_ "$T_SENSOR_STATS_TIR" "lo=$sl" "hi=$sh" "u=$UNIT_TXT" "r=$ss_in" "b=$ss_below" "a=$ss_above")"
  fi
}

# print_patient: only when the account follows several people, so it is clear whose glucose this is.
print_patient() {
  (( patient_n > 1 && patient_i > 0 )) || return 0
  if [ -n "$LLU_PATIENT" ]; then tr_ "$T_PATIENT" "n=$patient_name" "i=$patient_i" "c=$patient_n"; echo
  else echo "$(tr_ "$T_PATIENT_HINT" "n=$patient_name" "c=$patient_n") | color=orange"; echo "--$patient_list"; fi
}

# We format the measurement time ourselves, from the epoch (local time). Raw API text would reach the menu, where
# "|" starts SwiftBar parameters (injection of e.g. shell=), so we never print it.
# The facts about the reading (when, change, sensor) are collected for the Info submenu in the footer (print_footer).
# info_row TEXT: a row of the Info submenu (in Tools, so four dashes). A multi-line TEXT (the sensor line and its own submenu) has the four dashes in front of
# every line, which puts the lines of its own submenu (they start with two dashes) one level deeper, six dashes in all.
info_row() {
  local l p
  menu_prefix p 2
  while IFS= read -r l; do
    if [[ $l == *" shell="* ]]; then INFO_ROWS="$INFO_ROWS$p$l"$'\n'                              # already harmless (the sensor and the statistics rows)
    elif [[ $l == *" | "* ]]; then INFO_ROWS="$INFO_ROWS$p$l $NOOP"$'\n'
    else INFO_ROWS="$INFO_ROWS$p$l | $NOOP"$'\n'; fi
  done <<<"$1"
}
