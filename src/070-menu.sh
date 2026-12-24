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
    echo "--$(note_icons "$p")$(tr_ "$T_TOOL_NOTE_PRESET" "n=$p") | shell=$SELF param1=--note param2=\"$p\" terminal=false refresh=true"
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
    rec="$rec----$(note_icons "$t")$(tr_ "$T_TOOL_NOTE_PRESET" "n=$t") | shell=$SELF param1=--note param2=\"$t\" terminal=false refresh=true"$'\n'
    (( ++cnt >= NOTE_RECENT )) && break
  done < <(tail -n +$(( 10#$cleared + 1 )) "$f" 2>/dev/null | tail -n 60 | sed '1!G;h;$!d')
  if [ -n "$rec" ]; then
    echo "--$T_TOOL_RECENT | $NOOP"; printf '%s' "$rec"
    echo "----$T_TOOL_RECENT_CLEAR | shell=$SELF param1=--note param2=--clear-recent terminal=false refresh=true"
  fi
  return 0
}

# print_note_undo: "Undo last note: <text>" while notes.csv has a note. The text is shortened and stripped of anything that
# could start a SwiftBar parameter ("|"), since a note is free text.
print_note_undo() {
  local f="$LOG_DIR/notes.csv" last t
  [ -s "$f" ] || return 0
  last=$(tail -n 1 "$f" 2>/dev/null)
  [[ $last == epoch,date,time,note || $last != *,*,*,* ]] && return 0
  t=${last#*,}; t=${t#*,}; t=${t#*,}
  t=${t//|/ }; t=${t//[[:cntrl:]]/}
  (( ${#t} > 30 )) && t="${t:0:29}…"
  echo "----$(tr_ "$T_TOOL_NOTE_UNDO" "n=$t") | shell=$SELF param1=--note param2=--undo terminal=false refresh=true"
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

# settings_choices: the entries of Tools -> Settings that are chosen from a list: the unit, the low and the high limit and the sounds of the alerts, each a submenu
# whose current value has a check mark (U+25A0, the others U+25A1). They run `--set KEY VALUE`. The limits offered are in the unit in use.
settings_choices() {
  local cur lows highs v k name sn mark
  echo "----$T_TOOL_UNIT: $UNIT_TXT | $NOOP"
  for v in mgdl mmol; do
    mark=□; [ "$GLUCOSE_UNIT" = "$v" ] && mark=■
    echo "------$mark $([ "$v" = mmol ] && echo mmol/L || echo mg/dL) | shell=$SELF param1=--set param2=GLUCOSE_UNIT param3=$v terminal=false refresh=true"
  done
  if [ "$GLUCOSE_UNIT" = mmol ]; then lows="3.3 3.6 3.9 4.2 4.4 5.0"; highs="7.8 8.3 8.9 10.0 11.1 12.2 13.9"
  else lows="60 65 70 75 80 90"; highs="140 150 160 180 200 220 250"; fi
  for k in GLUCOSE_LOW GLUCOSE_HIGH; do
    if [ "$k" = GLUCOSE_LOW ]; then name=$T_TOOL_LOWLIMIT; v=$lows; else name=$T_TOOL_HIGHLIMIT; v=$highs; fi
    fmt_into cur "${!k}"
    echo "----$name: $cur $UNIT_TXT | $NOOP"
    for sn in $v; do
      mark=□; [ "$sn" = "$cur" ] && mark=■
      echo "------$mark $sn $UNIT_TXT | shell=$SELF param1=--set param2=$k param3=$sn terminal=false refresh=true"
    done
  done
  echo "----$T_TOOL_SOUNDS | $NOOP"
  for k in ALERT_SOUND_LOW:$T_SOUND_LOW ALERT_SOUND_HIGH:$T_SOUND_HIGH ALERT_SOUND_URGENT:$T_SOUND_URGENT ALERT_SOUND:$T_SOUND_OTHER; do
    name=${k#*:}; k=${k%%:*}
    echo "------$name: $([ "${!k}" = none ] && echo "$T_SOUND_NONE" || echo "${!k}") | $NOOP"
    for sn in ${ALERT_SOUNDS}; do
      mark=□; [ "$sn" = "${!k}" ] && mark=■
      echo "--------$mark $([ "$sn" = none ] && echo "$T_SOUND_NONE" || echo "$sn") | shell=$SELF param1=--set param2=$k param3=$sn terminal=false refresh=true"
    done
  done
}

# print_footer: the lower part of the menu. Configuration warnings in one submenu (if any) and the tools submenu.
# Submenu items carry the "--" prefix. It is also shown on error screens (where the tools are needed most).
print_footer() {
  local i t
  echo "---"
  if (( ${#WK[@]} > 0 )); then
    echo "⚠️ $(tr_ "$T_CFG_TITLE" "n=${#WK[@]}") | color=orange $NOOP"
    for i in "${!WK[@]}"; do
      t=$(cfg_warn_text "$i")
      echo "--${t//|/} | $NOOP"
    done
  fi
  # Notes menu: add a note to the log (the plugin script itself is started with --note; without text it asks for it)
  # and the one-click presets. Needs logging, and an absolute, safe script path.
  if [ -n "$LOG_DIR" ] && [[ $SELF == /* ]] && safe_path "$SELF"; then
    echo "$T_NOTES | $NOOP"
    echo "--$T_TOOL_NOTE | shell=$SELF param1=--note terminal=false refresh=true"
    print_note_presets
    print_note_recent
    # the less common ones, one level deeper
    echo "--$T_TOOL_MORE | $NOOP"
    echo "----$T_TOOL_NOTE_EARLIER | shell=$SELF param1=--note param2=--ago param3=ask terminal=false refresh=true"
    print_note_undo
  fi
  # Alerts menu: the alert snooze (the plugin script itself is started with --snooze). Needs an absolute, safe script path.
  if [[ $SELF == /* ]] && safe_path "$SELF"; then
    echo "$T_ALERTS | $NOOP"
    if snoozed; then
      echo "--$T_TOOL_UNSNOOZE | shell=$SELF param1=--snooze param2=off terminal=false refresh=true"
    else
      echo "--$T_TOOL_SNOOZE_30 | shell=$SELF param1=--snooze param2=30 terminal=false refresh=true"
      echo "--$T_TOOL_SNOOZE_120 | shell=$SELF param1=--snooze param2=120 terminal=false refresh=true"
      echo "--$T_TOOL_SNOOZE_MORNING | shell=$SELF param1=--snooze param2=morning terminal=false refresh=true"
    fi
    # the training mode is a submenu of its own (four dashes): the two durations, or the end of it while it lasts
    if training_active; then
      echo "--$T_TOOL_TRAINING | $NOOP"
      echo "----$T_TOOL_TRAINING_OFF | shell=$SELF param1=--training param2=off terminal=false refresh=true"
    elif (( TRAINING_LOW > GLUCOSE_LOW )); then
      echo "--$T_TOOL_TRAINING | $NOOP"
      echo "----$T_TOOL_TRAINING_60 | shell=$SELF param1=--training param2=60 terminal=false refresh=true"
      echo "----$T_TOOL_TRAINING_120 | shell=$SELF param1=--training param2=120 terminal=false refresh=true"
    fi
  fi
  # Reports menu: HTML reports (7 and 14 days, the rest in "More…") from the log; the plugin script itself is started with --report.
  if [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && [[ $SELF == /* ]] && safe_path "$SELF"; then
    echo "$T_REPORTS | $NOOP"
    echo "--$(tr_ "$T_TOOL_REPORT" "n=7") | shell=$SELF param1=--report param2=7 terminal=false"
    echo "--$(tr_ "$T_TOOL_REPORT" "n=14") | shell=$SELF param1=--report param2=14 terminal=false"
    # everything else is one level deeper, in "More…" (a submenu of the submenu: four dashes)
    echo "--$T_TOOL_MORE | $NOOP"
    echo "----$T_TOOL_VISIT | shell=$SELF param1=--visit param2=14 terminal=false"
    echo "----$(tr_ "$T_TOOL_PDF" "n=14") | shell=$SELF param1=--pdf param2=14 terminal=false"
    echo "----$T_TOOL_REPORT_MONTH | shell=$SELF param1=--report param2=month terminal=false"
    echo "----$T_TOOL_REPORT_LAST | shell=$SELF param1=--report param2=last-month terminal=false"
    echo "----$T_TOOL_REPORT_RANGE | shell=$SELF param1=--report param2=ask terminal=false"
    if sensor_starts_known; then echo "----$T_TOOL_SENSORREPORT | shell=$SELF param1=--sensor-report terminal=false"; fi
    if [ -d "$BASE/report/archive" ] && safe_path "$BASE/report/archive"; then echo "----$T_TOOL_REPORT_ARCHIVE | shell=/usr/bin/open param1=$BASE/report/archive terminal=false"; fi
  fi
  echo "$T_TOOLS | $NOOP"
  # Info, the first submenu of Tools: the time of the measurement, the change and the sensor (only on the normal screen; error screens have no reading).
  if [ -n "${INFO_ROWS:-}" ]; then
    echo "--$T_INFO | $NOOP"
    printf '%s' "$INFO_ROWS"
  fi
  # Settings, the second submenu of Tools, holds everything about the settings: the switches that take effect at once, each with a check box (U+25A0 on,
  # U+25A1 off) (the chart in front of the value in the menu bar, which only the image style has, and the alert about a value that does not change),
  # the config file in an editor (it is first created with an empty LLU_EMAIL if it is missing) and the setup dialogs.
  local script_ok=0 conf_ok=0
  [[ $SELF == /* ]] && safe_path "$SELF" && script_ok=1
  safe_path "$CONF" && safe_path "$BASE" && conf_ok=1
  if (( script_ok || conf_ok )); then
    echo "--$T_TOOL_SETTINGS | $NOOP"
    if (( script_ok )); then
      if [ "$MENUBAR_STYLE" = image ]; then
        echo "----$( ((MENUBAR_CHART)) && echo ■ || echo □ ) $T_TOOL_CHART | shell=$SELF param1=--toggle param2=MENUBAR_CHART terminal=false refresh=true"
      fi
      echo "----$( ((ALERT_PREDICT_ON)) && echo ■ || echo □ ) $T_TOOL_PREDICT | shell=$SELF param1=--toggle param2=ALERT_PREDICT_ON terminal=false refresh=true"
      echo "----$( ((ALERT_NODATA_ON)) && echo ■ || echo □ ) $T_TOOL_NODATA | shell=$SELF param1=--toggle param2=ALERT_NODATA_ON terminal=false refresh=true"
      echo "----$( ((ALERT_STUCK_ON)) && echo ■ || echo □ ) $T_TOOL_STUCK | shell=$SELF param1=--toggle param2=ALERT_STUCK_ON terminal=false refresh=true"
      echo "----$( ((ALERT_POSTMEAL_ON)) && echo ■ || echo □ ) $T_TOOL_POSTMEAL | shell=$SELF param1=--toggle param2=ALERT_POSTMEAL_ON terminal=false refresh=true"
      echo "----$( ((REPORT_AUTO)) && echo ■ || echo □ ) $T_TOOL_REPORTAUTO | shell=$SELF param1=--toggle param2=REPORT_AUTO terminal=false refresh=true"
      echo "----$( ((DAILY_SUMMARY_ON)) && echo ■ || echo □ ) $T_TOOL_DAILY | shell=$SELF param1=--toggle param2=DAILY_SUMMARY_ON terminal=false refresh=true"
      echo "----$( ((SHORTCUT_ON)) && echo ■ || echo □ ) $T_TOOL_SHORTCUT | shell=$SELF param1=--toggle param2=SHORTCUT_ON terminal=false refresh=true"
      echo "----$( ((SENSOR_REPORT_ON)) && echo ■ || echo □ ) $T_TOOL_SENSORREPORT_AUTO | shell=$SELF param1=--toggle param2=SENSOR_REPORT_ON terminal=false refresh=true"
    fi
    (( script_ok )) && settings_choices
    if (( conf_ok )); then
      echo "----$T_TOOL_CONFIG | shell=/bin/sh param1=-c param2=\"if [ ! -e $CONF ]; then mkdir -p $BASE; echo LLU_EMAIL= > $CONF; fi; open -e $CONF\" terminal=false"
    fi
    (( script_ok )) && echo "----$T_TOOL_SETUP | shell=$SELF param1=--setup terminal=false refresh=true"
  fi
  if [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && safe_path "$LOG_DIR"; then
    echo "--$T_TOOL_LOGS | shell=/usr/bin/open param1=$LOG_DIR terminal=false"
  fi
  # CSV export of the log; the plugin script itself is started with --export.
  if [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && [[ $SELF == /* ]] && safe_path "$SELF"; then
    echo "--$T_TOOL_EXPORT_30 | shell=$SELF param1=--export param2=30 terminal=false"
    echo "--$T_TOOL_EXPORT_ALL | shell=$SELF param1=--export param2=all terminal=false"
  fi
  # Diagnostics: a report of the installation and the connection, opened in a text editor.
  if [[ $SELF == /* ]] && safe_path "$SELF"; then
    echo "--$T_TOOL_DOCTOR | shell=$SELF param1=--doctor param2=--open terminal=false"
  fi
  # Forgets the session and the pause after a rejected sign-in: the next refresh signs in from scratch.
  if { [ -e "$CACHE" ] || [ -e "$LOGIN_FAIL" ]; } && safe_path "$CACHE" && safe_path "$LOGIN_FAIL"; then
    echo "--$T_TOOL_RELOGIN | shell=/bin/rm param1=-f param2=$CACHE param3=$LOGIN_FAIL terminal=false refresh=true"
  fi
  echo "--$T_TOOL_ABOUT (v$VERSION) | href=https://github.com/gdanecki/cgm-librelinkup-swiftbar"
}

# print_stats: the "Last 24 h" submenu with the chart in its header. When the log covers less than 23 of the
# 24 hours the header says how many hours of data the numbers are based on.
print_stats() {
  local a b c lo hi sd lowest title
  compute_stats || return 0
  fmt_into a "$s_min"; fmt_into b "$s_max"; fmt_into c "$s_avg"; fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"
  fmt_into sd "$s_sd"
  title=$T_STATS_TITLE
  (( s_hrs < 23 )) && title=$(tr_ "$T_STATS_TITLE_PART" "h=$s_hrs")
  echo "$title  $s_spark | $NOOP"
  echo "--$(tr_ "$T_STATS_COUNT" "n=$s_n") | $NOOP"
  echo "--$(tr_ "$T_STATS_MINMAX" "a=$a" "b=$b" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_AVG" "a=$c" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_TIR" "lo=$lo" "hi=$hi" "u=$UNIT_TXT" "r=$s_in") | $NOOP"
  echo "--$(tr_ "$T_STATS_OUT" "b=$s_below" "a=$s_above") | $NOOP"
  if (( TIR_TARGET > 0 )); then
    local gf=$(( s_in * 10 / TIR_TARGET )) gb="" gi gs
    (( gf > 10 )) && gf=10
    for (( gi = 0; gi < 10; gi++ )); do (( gi < gf )) && gb="$gb▰" || gb="$gb▱"; done
    if (( s_in >= TIR_TARGET )); then gs=$(tr_ "$T_STATS_GOAL_MET" "r=$s_in"); else gs=$(tr_ "$T_STATS_GOAL_TODO" "d=$(( TIR_TARGET - s_in ))" "r=$s_in"); fi
    echo "--$(tr_ "$T_STATS_GOAL" "g=$TIR_TARGET" "bar=$gb" "st=$gs") | $NOOP"
  fi
  echo "--$(tr_ "$T_STATS_VAR" "s=$sd" "u=$UNIT_TXT" "c=$s_cv") | $NOOP"
  if (( s_epn > 0 )); then     # low episodes: count, total minutes and the lowest value
    fmt_into lowest "$s_eplow"
    echo "--$(tr_ "$T_STATS_LOWS" "lo=$lo" "n=$s_epn" "m=$s_epmin" "v=$lowest" "u=$UNIT_TXT") | $NOOP"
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
  echo "--$T_GMI_NOTE | href=https://diabetes.org/about-diabetes/a1c"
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
    echo "--$(tr_ "$T_SENSOR_STATS_SINCE" "d=$(date -r "$s_a" '+%Y-%m-%d %H:%M')" "n=$ss_n") | $NOOP"
    echo "--$(tr_ "$T_SENSOR_STATS_AVG" "a=$sa" "u=$UNIT_TXT" "c=$ss_cv") | $NOOP"
    echo "--$(tr_ "$T_SENSOR_STATS_TIR" "lo=$sl" "hi=$sh" "u=$UNIT_TXT" "r=$ss_in" "b=$ss_below" "a=$ss_above") | $NOOP"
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
  local l
  while IFS= read -r l; do
    if [[ $l == *" shell="* ]]; then INFO_ROWS="$INFO_ROWS----$l"$'\n'                              # already harmless (the sensor and the statistics rows)
    elif [[ $l == *" | "* ]]; then INFO_ROWS="$INFO_ROWS----$l $NOOP"$'\n'
    else INFO_ROWS="$INFO_ROWS----$l | $NOOP"$'\n'; fi
  done <<<"$1"
}
