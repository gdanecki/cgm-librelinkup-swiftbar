
# load_lang_text TEXT: reads T_KEY="value" lines. The text is PARSED, never executed (no source/eval),
# so a third-party translation file cannot run code; $(...) and `...` in values stay plain text.
# The "|" character is removed because in a menu line SwiftBar would treat it as the start of parameters (e.g. shell=).
load_lang_text() {
  local line k v re='^(T_[A-Z0-9_]+)=(.*)$'
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ $line =~ $re ]] || continue
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
    case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac
    printf -v "$k" %s "${v//|/}"
  done <<<"$1"
}
# load_lang FILE: the same for a translation file (missing file = nothing to load).
load_lang() {
  local txt=""
  [ -r "$1" ] || return 0
  IFS= read -r -d '' txt < "$1"
  load_lang_text "$txt"
}
# load_texts: the built-in English texts first (a default for every key), then the chosen language over them.
load_texts() {
  load_lang_text "$EN_LANG"
  [ "$LANG_CODE" = "en" ] || load_lang "$I18N_DIR/$LANG_CODE.lang"
}
load_texts

# tr TEXT KEY=VALUE...  - substitutes {key} placeholders with values (no eval).
tr_() {
  local out=$1 kv; shift
  for kv in "$@"; do out=${out//"{${kv%%=*}}"/${kv#*=}}; done
  printf '%s' "$out"
}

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
      echo "----$( ((ALERT_STUCK_ON)) && echo ■ || echo □ ) $T_TOOL_STUCK | shell=$SELF param1=--toggle param2=ALERT_STUCK_ON terminal=false refresh=true"
    fi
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

