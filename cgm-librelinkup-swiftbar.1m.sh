#!/bin/bash
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <xbar.title>Continuous Glucose Monitoring</xbar.title>
# <xbar.version>v1.38.0</xbar.version>
# <xbar.codename>Willard Decker</xbar.codename>
# <xbar.author>Grzegorz Danecki</xbar.author>
# <xbar.author.github>gdanecki</xbar.author.github>
# <xbar.desc>CGM Level in the menu bar</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <xbar.abouturl>https://github.com/gdanecki/cgm-librelinkup-swiftbar</xbar.abouturl>

# shellcheck disable=SC2154
# (SC2154: many variables are assigned indirectly, through `printf -v` and `${!name}`, which shellcheck cannot follow)

# This file is BUILT: edit the pieces in src/ (and the English texts in i18n/en.lang), then run tools/build.sh and commit the result with them.

# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Grzegorz Danecki

# SwiftBar often runs plugins with a minimal PATH (so Homebrew's jq would not be found).
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# The script runs every minute, so it avoids needless processes (fork/exec): wherever possible it uses
# bash built-ins instead of dirname/sed/tail/cat/rm etc.
VERSION="1.38.0"          # keep in sync with xbar.version above and the top section of CHANGELOG.md
SELF="${BASH_SOURCE[0]}"  # path SwiftBar used to start us (needed for the report menu action)
umask 077                 # every file we create is private (token, cache, log)
NOW=$(date +%s)

# ensure_dir DIR: creates the directory only when it is missing (no process is spawned in the common case).
ensure_dir() { [ -d "$1" ] || mkdir -p "$1" 2>/dev/null; }

# The small state files of the cache (the time of the last alert, the snooze, the run of one and the same value, ...) hold numbers on one line.
# state_load FILE VAR...: reads them into the variables, in that order; the variables are all 0, and the status is 1, when the file is missing or anything in it
# is not a whole number (a damaged or a foreign file is never believed).
state_load() {
  local _sl_f=$1 _sl_v _sl_ok=1       # (names that a caller's variable can hardly have: the variables are set by name, in the caller's scope)
  shift
  for _sl_v in "$@"; do printf -v "$_sl_v" %s ""; done
  [ -r "$_sl_f" ] && read -r "$@" < "$_sl_f"
  for _sl_v in "$@"; do [[ ${!_sl_v} =~ ^[0-9]+$ ]] || _sl_ok=0; done
  (( _sl_ok )) && return 0
  for _sl_v in "$@"; do printf -v "$_sl_v" %s 0; done
  return 1
}
# state_save FILE VALUE...: writes the values on one line, separated by spaces (the folder is made if it is missing); the status is the one of the write.
state_save() {
  local _ss_f=$1
  shift
  ensure_dir "${_ss_f%/*}"
  echo "$*" > "$_ss_f" 2>/dev/null
}

# show_note TITLE MESSAGE: a system notification (the text goes in as an argument, never into the AppleScript code).
show_note() {
  osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null 2>&1
}
# --- Core ---
# Core: where things live, the settings of the config file and the environment, thresholds and units.

# Everything the plugin creates lives in one directory (outside SwiftBar's plugin folder, which
# treats every file as a plugin):
#   ~/.cgm-librelinkup-swiftbar/config   settings (KEY=value)
#   ~/.cgm-librelinkup-swiftbar/cache/   token, last reading, alert state, etc.
#   ~/.cgm-librelinkup-swiftbar/log/     CSV logs (dd-mm-yyyy.log)
#   ~/.cgm-librelinkup-swiftbar/i18n/    translations (*.lang)
BASE="${CGM_HOME:-$HOME/.cgm-librelinkup-swiftbar}"

CACHE_DIR="$BASE/cache"

# Mistakes in the settings do not stop the plugin (the defaults apply) but are shown in the menu.
WK=(); WKEY=(); WVAL=(); WDEF=()

cfg_warn() {  # cfg_warn KIND KEY [VALUE] [DEFAULT]; the value is shortened and stripped of "|" (SwiftBar parameters)
  local v=${3//|/}
  WK+=("$1"); WKEY+=("$2"); WVAL+=("${v:0:30}"); WDEF+=("${4:-}")
}

# Sources (highest priority first): environment variables, the file ~/.cgm-librelinkup-swiftbar/config, the defaults
# below. The file holds simple KEY=value lines (see config.example); it is PARSED, never
# executed. From a terminal: LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh
CONF="${LLU_CONFIG:-$BASE/config}"

# SETTINGS_TABLE: every setting of the config file and the environment, one row each: TYPE NAME DEFAULT [MIN MAX].
#   flag  1/0, yes/no, on/off, true/false          num   a whole number 0-99999        snd   a sound of ALERT_SOUNDS
#   thr   a glucose value in the user's unit, kept in mg/dL (MIN and MAX in mg/dL, default 20 and 600)    thr0  the same, 0 is allowed
#   any   a setting that is looked at where it is used (text, or a choice checked in check_choices), so only its name is known here
# A DEFAULT that starts with $ is the name of a variable that holds it (a default worked out first). The rows run in this order; what depends on
# several settings (a limit above the other, minutes of one alert and its switch) is checked after them, in check_limits. Which names are known
# (an unknown one in the config file is a warning) comes from this table, and tests/t_meta.sh checks that every row is in docs/configuration.md and config.example.
SETTINGS_TABLE='
any  LLU_EMAIL
any  LLU_REGION
any  LLU_CLIENT_VERSION
any  LLU_PATIENT
any  LANG_CODE
any  GLUCOSE_UNIT
any  ACCOUNT_TARGETS
thr  GLUCOSE_LOW $acc_low
thr  GLUCOSE_HIGH $acc_high
flag ALERT_LOW_ON 1
flag ALERT_HIGH_ON 0
flag ALERT_NODATA_ON $nodata_on
num  ALERT_NODATA_MIN 20
num  ALERT_REPEAT_MIN 15
num  ALERT_SENSOR_HOURS 24
flag ALERT_PREDICT_ON $predict_on
num  ALERT_PREDICT_MIN 20
flag ALERT_RATE_ON 1
thr  ALERT_RATE 3 1 20
thr  ALERT_HYST 5 1 200
num  ALERT_HIGH_LONG_MIN 120
flag ALERT_STUCK_ON 1
num  ALERT_STUCK_MIN 45
flag ALERT_POSTMEAL_ON 0
thr  ALERT_POSTMEAL_FALL 40 10 300
thr0 ALERT_LOW_NIGHT 0
thr0 ALERT_HIGH_NIGHT 0
thr0 TRAINING_LOW 100
any  QUIET_HOURS
any  QUIET_HOURS_WEEKEND
snd  ALERT_SOUND Basso
snd  ALERT_SOUND_LOW Basso
snd  ALERT_SOUND_HIGH Basso
snd  ALERT_SOUND_URGENT Basso
num  STALE_MIN 10
num  NIGHT_START 0
num  NIGHT_END 6
thr  NARROW_LOW 80
thr  NARROW_HIGH 140
num  TIR_TARGET 70
num  SENSOR_DAYS 14
flag STATS_ENABLED 1
flag GMI_ENABLED 1
any  MENUBAR_STYLE
flag MENUBAR_CHART 1
flag LOG_ENABLED 1
any  LOG_DIR
num  LOG_BACKFILL_MIN 20
any  NOTE_PRESETS
num  NOTE_RECENT 3
any  MEAL_WORDS
any  MEAL_WORDS_EXTRA
any  ACTIVITY_WORDS
any  INSULIN_WORDS
flag REPORT_AUTO 0
any  REPORT_THEME
any  PDF_BROWSER
flag SENSOR_REPORT_ON 0
flag DAILY_SUMMARY_ON 0
num  DAILY_SUMMARY_HOUR 21
flag SHORTCUT_ON 0
any  SHORTCUT_NAME
flag UPDATE_CHECK_ON 0
'

# cfg_keys: CFG_KEYS = the names in the table, with a space on both sides
cfg_keys() {
  local ty n
  CFG_KEYS=" "
  while read -r ty n _; do [ -n "$n" ] && CFG_KEYS="$CFG_KEYS$n "; done <<<"$SETTINGS_TABLE"
}

parse_config_file() {
  local conf_re CFG_KEYS lineno line k v
  if [ -r "$CONF" ]; then
    conf_re='^[[:space:]]*([A-Z_]+)[[:space:]]*=[[:space:]]*(.*)$'
    cfg_keys
    lineno=0
    while IFS= read -r line || [ -n "$line" ]; do
      lineno=$(( lineno + 1 ))
      line=${line%$'\r'}
      [[ $line =~ ^[[:space:]]*(#.*)?$ ]] && continue                          # comments and blank lines
      if ! [[ $line =~ $conf_re ]]; then cfg_warn line "$lineno"; continue; fi   # not KEY=value
      k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
      v=${v%"${v##*[![:space:]]}"}                 # trailing spaces removed
      case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac   # surrounding quotes removed
      if [[ $CFG_KEYS == *" $k "* ]]; then
        [ -z "${!k+x}" ] && printf -v "$k" %s "$v"   # an environment variable takes precedence
      else
        cfg_warn unknown "$k"
      fi
    done < "$CONF"
  fi
}

# num NAME DEFAULT: integer 0-99999 (the digit limit protects against overflow of the 64-bit arithmetic).
# An invalid (non-empty) value produces a warning in the menu and the default.
num()  { local n=$1 raw=${!1-}
  if [[ $raw =~ ^[0-9]{1,5}$ ]]; then printf -v "$n" %d "$((10#$raw))"
  else [ -n "$raw" ] && cfg_warn invalid "$n" "$raw" "$2"; printf -v "$n" %s "$2"; fi; }

flag() { local n=$1 raw=${!1-}
  case $raw in 1|true|TRUE|True|yes|on) printf -v "$n" 1;; 0|false|FALSE|False|no|off) printf -v "$n" 0;;
    *) [ -n "$raw" ] && cfg_warn invalid "$n" "$raw" "$2"; printf -v "$n" %s "$2";; esac; }

# The system sounds an alert can use (/System/Library/Sounds/<name>.aiff), and "none" for silence.
ALERT_SOUNDS=" Basso Blow Bottle Frog Funk Glass Hero Morse Ping Pop Purr Sosumi Submarine Tink none "

# snd NAME DEFAULT: a sound setting: one of ALERT_SOUNDS. Invalid value: warning + default.
snd() {
  local n=$1 raw=${!1-}
  if [ -n "$raw" ] && { [[ ! $raw =~ ^[A-Za-z]+$ ]] || [[ $ALERT_SOUNDS != *" $raw "* ]]; }; then cfg_warn invalid "$n" "$raw" "$2"; raw=""; fi
  printf -v "$n" %s "${raw:-$2}"
}

# fmt_into VAR MG: stores the value MG (mg/dL) in the user's unit (mmol/L: one decimal place).
fmt_into() {
  local t
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    t=$(( ($2 * 10000 + 9009) / 18018 )); printf -v "$1" '%d.%d' $(( t / 10 )) $(( t % 10 ))
  else printf -v "$1" %d "$2"; fi
}

# thr NAME DEFAULT_MG: a threshold given in the user's unit -> mg/dL. Invalid value: warning + default.
thr() {
  local n=$1 def=$2 min=${3:-20} max=${4:-600} raw=${!1-} ip fp d v=""
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    if [[ $raw =~ ^([0-9]{1,2})(\.([0-9]{1,2}))?$ ]]; then
      ip=${BASH_REMATCH[1]}; fp=${BASH_REMATCH[3]}00; fp=${fp:0:2}
      v=$(( ( (10#$ip * 100 + 10#$fp) * 18018 + 50000 ) / 100000 ))
    fi
  elif [[ $raw =~ ^[0-9]{1,5}$ ]]; then v=$((10#$raw))
  fi
  # Plausibility: a value outside MIN..MAX mg/dL (default 20-600, i.e. about 1.1-33 mmol/L) is almost certainly
  # in the wrong unit (e.g. "70" left in the config after switching to mmol/L), so it is rejected with a warning
  # instead of silently turning every reading into a "low".
  if [ -n "$v" ] && (( v >= min && v <= max )); then printf -v "$n" %d "$v"; return 0; fi
  if [ -n "$raw" ]; then fmt_into d "$def"; cfg_warn invalid "$n" "$raw" "$d"; fi
  printf -v "$n" %s "$def"
}

# parse_quiet_hours NAME VAR: sets VAR to the ranges of the setting NAME ("HH:MM-HH:MM;..." up to four) as "from:to" minutes of the day separated by spaces;
# a wrong value is a configuration warning and VAR stays empty.
parse_quiet_hours() {
  local raw=${!1:-} qr qok=1 qn=0 out="" IFS=';'
  printf -v "$2" %s ""
  [ -n "$raw" ] || return 0
  for qr in $raw; do
    qr=${qr//[[:space:]]/}; [ -n "$qr" ] || continue
    if [[ $qr =~ ^([01][0-9]|2[0-3]):([0-5][0-9])-([01][0-9]|2[0-3]):([0-5][0-9])$ ]] && (( qn < 4 )); then
      local qf=$(( 10#${BASH_REMATCH[1]} * 60 + 10#${BASH_REMATCH[2]} )) qt=$(( 10#${BASH_REMATCH[3]} * 60 + 10#${BASH_REMATCH[4]} ))
      if (( qf == qt )); then qok=0; else out="$out$qf:$qt "; qn=$(( qn + 1 )); fi
    else qok=0; fi
  done
  if (( ! qok )); then cfg_warn invalid "$1" "$raw" "22:30-07:00"; return 0; fi
  printf -v "$2" %s "${out% }"
}

# thr0 NAME DEFAULT [MIN MAX]: like thr, and a plain 0 is a value too (0 = off, or the same as by day).
thr0() { if [ "${!1-}" = 0 ]; then printf -v "$1" 0; else thr "$@"; fi; }

# apply_table: validates every row of SETTINGS_TABLE (the environment and the config file were merged by parse_config_file): the value, or the default
# with a warning in the menu when it is wrong.
apply_table() {
  local ty n def min max d
  while read -r ty n def min max; do
    [ -n "$n" ] || continue
    if [[ $def == '$'* ]]; then d=${def#\$}; def=${!d}; fi
    # (MIN and MAX are left unquoted on purpose: when a row has none they are not passed and thr uses its own bounds)
    # shellcheck disable=SC2086
    case $ty in
      flag) flag "$n" "$def" ;;
      num)  num "$n" "$def" ;;
      thr)  thr "$n" "$def" $min $max ;;
      thr0) thr0 "$n" "$def" $min $max ;;
      snd)  snd "$n" "$def" ;;
    esac
  done <<<"$SETTINGS_TABLE"
}

# apply_settings: validates every setting and applies the defaults; mistakes become warnings in the menu. The settings are global variables.
# (acc_low, acc_high, nodata_on and predict_on are the defaults that rows of SETTINGS_TABLE name with a $: apply_table reads them by name)
# shellcheck disable=SC2034
apply_settings() {
  local acc_low acc_high nodata_on=1 predict_on=1
  check_unit
  # Defaults for the two thresholds: the target range set in the Libre app ("targetLow"/"targetHigh" of the
  # connection, remembered in cache/targets after the first successful fetch), unless ACCOUNT_TARGETS=0 or the
  # config sets GLUCOSE_LOW / GLUCOSE_HIGH itself. Until the first fetch (and without the app's values) 70 / 180.
  flag ACCOUNT_TARGETS 1
  TARGETS_FILE="$CACHE_DIR/targets"
  acc_low=70; acc_high=180
  if (( ACCOUNT_TARGETS )) && [ -r "$TARGETS_FILE" ]; then
    read -r t_lo t_hi < "$TARGETS_FILE"
    if [[ $t_lo =~ ^[0-9]{2,3}$ && $t_hi =~ ^[0-9]{2,3}$ ]] && (( t_lo >= 40 && t_hi <= 400 && t_lo < t_hi )); then
      acc_low=$t_lo; acc_high=$t_hi
    fi
  fi
  # The yes/no switches of the predictive and the no-data alert (Tools -> Alerts) sit on top of the minutes: a 0 in the config still means off.
  [ "${ALERT_NODATA_MIN:-}" = 0 ] && nodata_on=0
  [ "${ALERT_PREDICT_MIN:-}" = 0 ] && predict_on=0
  apply_table
  check_choices
  check_limits
  # what is used as it is, with the empty default
  LLU_PATIENT="${LLU_PATIENT:-}"   # which connection to show when the account follows several people: a number or part of the name
  PDF_BROWSER=${PDF_BROWSER:-}     # a Chromium-based browser used for "Save as PDF" (empty = look for Chrome, Edge, Brave, Chromium)
  SHORTCUT_NAME=${SHORTCUT_NAME:-}
  if [ -n "$SHORTCUT_NAME" ] && { (( ${#SHORTCUT_NAME} > 80 )) || [[ $SHORTCUT_NAME == -* || $SHORTCUT_NAME == *[[:cntrl:]]* ]]; }; then
    cfg_warn invalid SHORTCUT_NAME "${SHORTCUT_NAME//[[:cntrl:]]/}" ""; SHORTCUT_NAME=""
  fi
  LOG_DIR="${LOG_DIR:-}"      # empty = default directory (see below)
  LANG_CODE="${LANG_CODE:-}"  # empty = automatic, from the macOS settings
  EMAIL="${LLU_EMAIL:-}"
}

# check_unit: display unit, mgdl (default) or mmol. Internally everything is mg/dL; thresholds from the config
# are given in the selected unit (in mmol/L with a decimal part, e.g. 3.9), and the logs stay in mg/dL.
check_unit() {
  case ${GLUCOSE_UNIT:-mgdl} in
    mgdl|MGDL|mg/dL|mg) GLUCOSE_UNIT=mgdl ;;
    mmol|MMOL|mmol/L)   GLUCOSE_UNIT=mmol ;;
    *) cfg_warn invalid GLUCOSE_UNIT "$GLUCOSE_UNIT" mgdl; GLUCOSE_UNIT=mgdl ;;
  esac
  UNIT_TXT="mg/dL"; [ "$GLUCOSE_UNIT" = mmol ] && UNIT_TXT="mmol/L"
}

# check_choices: the settings that are one of a few words.
check_choices() {
  case ${REPORT_THEME:-auto} in                        # the look of the reports: follow the system (auto), or always light or dark
    auto|AUTO|Auto) REPORT_THEME=auto ;;
    light|LIGHT|Light) REPORT_THEME=light ;;
    dark|DARK|Dark) REPORT_THEME=dark ;;
    *) cfg_warn invalid REPORT_THEME "$REPORT_THEME" auto; REPORT_THEME=auto ;;
  esac
  # Menu bar look: text (default) or image. In image mode the value is drawn as a picture (PNG),
  # so the item has no text title that changes every minute (this helps Bartender, among others).
  case ${MENUBAR_STYLE:-text} in
    text|image) ;;
    *) cfg_warn invalid MENUBAR_STYLE "$MENUBAR_STYLE" text; MENUBAR_STYLE=text ;;
  esac
  MENUBAR_STYLE=${MENUBAR_STYLE:-text}
}

# check_limits: what depends on more than one setting, or on a bound: a switch and the minutes of its alert, the no-data alert not before the staleness
# threshold, the low limit below the high one, the night, the narrow range, the night and training limits, the quiet hours.
check_limits() {
  local lo_t hi_t
  if (( ! ALERT_NODATA_ON )); then ALERT_NODATA_MIN=0; elif (( ALERT_NODATA_MIN == 0 )); then ALERT_NODATA_MIN=20; fi
  if (( ! ALERT_PREDICT_ON )); then ALERT_PREDICT_MIN=0; elif (( ALERT_PREDICT_MIN == 0 )); then ALERT_PREDICT_MIN=20; fi
  (( ALERT_STUCK_MIN < 20 )) && ALERT_STUCK_MIN=20      # at least 20 minutes
  if (( TIR_TARGET > 100 )); then cfg_warn invalid TIR_TARGET "$TIR_TARGET" 100; TIR_TARGET=100; fi
  if (( NOTE_RECENT > 5 )); then cfg_warn invalid NOTE_RECENT "$NOTE_RECENT" 5; NOTE_RECENT=5; fi
  if (( DAILY_SUMMARY_HOUR > 23 )); then cfg_warn invalid DAILY_SUMMARY_HOUR "$DAILY_SUMMARY_HOUR" 21; DAILY_SUMMARY_HOUR=21; fi
  # The no-data alert must not come before the staleness threshold, otherwise it could never fire
  # (a reading younger than STALE_MIN is "fresh" and subject to the threshold alerts).
  if (( ALERT_NODATA_MIN > 0 && ALERT_NODATA_MIN < STALE_MIN )); then
    cfg_warn adjusted ALERT_NODATA_MIN "$ALERT_NODATA_MIN" "$STALE_MIN"; ALERT_NODATA_MIN=$STALE_MIN
  fi
  if (( GLUCOSE_LOW >= GLUCOSE_HIGH )); then
    fmt_into lo_t "$GLUCOSE_LOW"; fmt_into hi_t "$GLUCOSE_HIGH"; cfg_warn range GLUCOSE_LOW "$lo_t" "$hi_t"
  fi
  # The night of the report's "Night and day" table: from NIGHT_START to NIGHT_END (hours 0-23; it may span midnight, e.g. 22 to 6).
  if (( NIGHT_START > 23 || NIGHT_END > 23 || NIGHT_START == NIGHT_END )); then
    cfg_warn invalid NIGHT_START "$NIGHT_START-$NIGHT_END" "0-6"; NIGHT_START=0; NIGHT_END=6
  fi
  # The narrow range of the report ("tight range", default 80-140 mg/dL), in the selected unit.
  if (( NARROW_LOW >= NARROW_HIGH )); then
    cfg_warn invalid NARROW_LOW "$NARROW_LOW-$NARROW_HIGH" "80-140"; NARROW_LOW=80; NARROW_HIGH=140
  fi
  # Other limits for the alerts (and the colour of the value) during the night, NIGHT_START to NIGHT_END: 0 or empty = the same as by day.
  if (( ALERT_LOW_NIGHT > 0 && ALERT_LOW_NIGHT >= GLUCOSE_HIGH )); then fmt_into lo_t "$ALERT_LOW_NIGHT"; cfg_warn invalid ALERT_LOW_NIGHT "$lo_t" 0; ALERT_LOW_NIGHT=0; fi
  if (( ALERT_HIGH_NIGHT > 0 && ALERT_HIGH_NIGHT <= GLUCOSE_LOW )); then fmt_into hi_t "$ALERT_HIGH_NIGHT"; cfg_warn invalid ALERT_HIGH_NIGHT "$hi_t" 0; ALERT_HIGH_NIGHT=0; fi
  if (( ALERT_LOW_NIGHT > 0 && ALERT_HIGH_NIGHT > 0 && ALERT_LOW_NIGHT >= ALERT_HIGH_NIGHT )); then
    fmt_into lo_t "$ALERT_LOW_NIGHT"; cfg_warn invalid ALERT_LOW_NIGHT "$lo_t" 0; ALERT_LOW_NIGHT=0
  fi
  # Quiet hours: "22:30-07:00" (up to four ranges, separated by ";"): the alerts are silent like during a snooze, except a reading below URGENT_LOW.
  # QUIET_HOURS_WEEKEND is used instead on Saturdays and Sundays (when it is set). Kept as "from:to" minutes of the day, separated by spaces.
  parse_quiet_hours QUIET_HOURS QUIET_DAY
  parse_quiet_hours QUIET_HOURS_WEEKEND QUIET_WEEKEND
  QUIET_NOW=0; QUIET_END=""
  # Training mode (Alerts -> Training): while it lasts the low alert (and the colour of the value) is at TRAINING_LOW, if that is higher than the usual limit;
  # 0 = the training mode changes nothing.
  if (( TRAINING_LOW >= GLUCOSE_HIGH )); then fmt_into lo_t "$TRAINING_LOW"; cfg_warn invalid TRAINING_LOW "$lo_t" 0; TRAINING_LOW=0; fi
  A_LOW=$GLUCOSE_LOW; A_HIGH=$GLUCOSE_HIGH       # the limits in force now (set_alert_limits changes them at night)
}
# --- Core ---
# Core: the language of the menu and the texts (the English ones are built in, see 025; the others come from i18n/*.lang).

# SwiftBar treats every file in its plugin folder as a plugin, so translations must NOT live there.
# The i18n directory is looked up in this order: next to the script (after resolving symlinks, i.e. in the clone
# of the repository), then in the working directory ($BASE/i18n).
# find_i18n_dir: sets SCRIPT_DIR (where the script really is, symlinks resolved) and I18N_DIR (empty when there is none).
find_i18n_dir() {
  local src t d
  src="${BASH_SOURCE[0]}"
  while [ -L "$src" ]; do
    t=$(readlink "$src"); [[ $t == /* ]] && src=$t || src="${src%/*}/$t"
  done
  SCRIPT_DIR=${src%/*}; [[ $src == */* ]] || SCRIPT_DIR=.
  [[ $SCRIPT_DIR == /* ]] || SCRIPT_DIR=$(cd "$SCRIPT_DIR" 2>/dev/null && pwd)
  I18N_DIR=""
  for d in "$SCRIPT_DIR/i18n" "$BASE/i18n"; do
    [ -n "$d" ] && [ -f "$d/en.lang" ] && { I18N_DIR=$d; break; }
  done
}

# choose_language: sets LANG_CODE (the configured language, else the macOS one, else English) to a language that has a file.
choose_language() {
  local LANG_USER LANG_CACHE out lang_re want_lang
  LANG_USER=$LANG_CODE   # value given by the user (for a warning when there is no language file)
  LANG_SETTING=$LANG_CODE   # ... and for the menu: empty = automatic (LANG_CODE is the language that is used from here on)
  if [ -z "$LANG_CODE" ]; then
    # First preferred macOS language, e.g. "pl-PL" => "pl". The result is cached and recomputed
    # only after the global macOS preferences change (file newer than the cache), because `defaults` is slow.
    LANG_CACHE="$CACHE_DIR/lang"
    if [ -r "$LANG_CACHE" ] && [ "$LANG_CACHE" -nt "$HOME/Library/Preferences/.GlobalPreferences.plist" ]; then
      read -r LANG_CODE < "$LANG_CACHE"
    else
      out=$(defaults read -g AppleLanguages 2>/dev/null)
      lang_re='"([a-z]{2,3})[-_"]'
      [[ $out =~ $lang_re ]] && LANG_CODE=${BASH_REMATCH[1]} || LANG_CODE=en
      ensure_dir "${LANG_CACHE%/*}"; echo "$LANG_CODE" > "$LANG_CACHE" 2>/dev/null
    fi
  fi
  # The code ends up in a file path: letters only, and the matching file must exist; otherwise English.
  want_lang=$LANG_CODE
  [[ $LANG_CODE =~ ^[a-z]{2,3}$ && -n "$I18N_DIR" && -f "$I18N_DIR/$LANG_CODE.lang" ]] \
    || { [ -n "$LANG_USER" ] && [ -n "$I18N_DIR" ] && cfg_warn invalid LANG_CODE "$LANG_USER" en; LANG_CODE="en"; }
  # No i18n folder at all (a copied script, a broken install): English is built in, but someone who wants another
  # language should be told why they do not get it.
  [ -z "$I18N_DIR" ] && [ "$want_lang" != en ] && [[ $want_lang =~ ^[a-z]{2,3}$ ]] && cfg_warn i18n "$want_lang"
}

# lang_name FILE: the name of the language in its own language (the T_LANG_NAME line of a translation file, read without running anything); fails when
# the file has none. Used for the list of languages in Settings -> Language.
lang_name() {
  local l
  while IFS= read -r l || [ -n "$l" ]; do
    if [[ $l == T_LANG_NAME=* ]]; then
      l=${l#T_LANG_NAME=}; l=${l%$'\r'}
      case $l in \"*\"|\'*\') l=${l:1:${#l}-2} ;; esac
      l=${l//|/}; printf '%s' "${l//[[:cntrl:]]/}"
      return 0
    fi
  done < "$1"
  return 1
}

# installed_languages: the codes of the translation files that are installed (two or three letters), one per line, in the order of the file names.
installed_languages() {
  local f c
  [ -n "$I18N_DIR" ] || return 0
  for f in "$I18N_DIR"/*.lang; do
    c=${f##*/}; c=${c%.lang}
    [[ $c =~ ^[a-z]{2,3}$ ]] && echo "$c"
  done
  return 0
}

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

# tr TEXT KEY=VALUE...  - substitutes {key} placeholders with values (no eval).
tr_() {
  local out=$1 kv; shift
  for kv in "$@"; do out=${out//"{${kv%%=*}}"/${kv#*=}}; done
  printf '%s' "$out"
}
# The English texts are built into the script (generated from i18n/en.lang by tools/build.sh, never edit the
# block by hand), so the menu is complete even when the i18n/ folder is missing. Other languages come from files.
# BEGIN EMBEDDED en.lang
read -r -d '' EN_LANG <<'__EN_LANG__'
# English strings. Placeholders: {n} number, {h} hours, {m} minutes.
T_LANG_NAME="English"
T_NO_DATA="No data / login error / no connection"
T_BAD_READING="Invalid reading from the API"
T_MEASURED="Measured"
T_AGE_UNKNOWN="age unknown"
T_JUST_NOW="just now"
T_AGO_MIN="{n} min ago"
T_AGO_HM="{h} h {m} min ago"
T_OFFLINE="offline"
T_OFFLINE_MSG="⚠️ No fresh reading from LibreLinkUp, showing the last known one"
T_STALE_MSG="⚠️ Data may be outdated"
T_ALERT_LOW_TITLE="Low glucose"
T_ALERT_HIGH_TITLE="High glucose"
T_ALERT_NODATA_TITLE="No glucose data"
T_ALERT_NODATA_MSG="No fresh reading for {n} min"
T_ALERT_MSG="{v} {u} {a}"
T_NO_EMAIL="Set LLU_EMAIL in ~/.cgm-librelinkup-swiftbar/config"
T_ERR_NOPASS="Password not found in the macOS Keychain (service: librelinkup)"
T_ERR_REJECTED="Sign-in rejected by the server (HTTP {c}): check e-mail, password and region"
T_ERR_TERMS="Accept the new terms of use / privacy policy in the LibreLinkUp app"
T_ERR_NETWORK="Cannot reach the LibreLinkUp server"
T_ERR_RATELIMIT="Too many requests (HTTP 429), try again later"
T_ERR_SERVER="LibreLinkUp server error (HTTP {c})"
T_ERR_NOCONN="The account follows nobody: accept the invitation in LibreLinkUp"
T_ERR_UNKNOWN="Unexpected server response (HTTP {c})"
T_ERR_RETRY="(next attempt in {n} min)"
T_CFG_UNKNOWN="Config: unknown setting {k} (ignored)"
T_CFG_LINE="Config: line {n} is not KEY=value (ignored)"
T_CFG_INVALID="Config: invalid value of {k} ('{v}'), using default {d}"
T_CFG_ADJUSTED="Config: {k}={v} is below STALE_MIN, raised to {d}"
T_CFG_RANGE="Config: GLUCOSE_LOW ({l}) should be lower than GLUCOSE_HIGH ({h})"
T_CFG_TITLE="Configuration warnings ({n})"
T_TOOLS="Tools"
T_TOOL_CONFIG="Open configuration"
T_TOOL_LOGS="Open log folder"
T_TOOL_RELOGIN="Forget session and sign in again"
T_TOOL_ABOUT="About / documentation"
T_DELTA="Change: {d} {u} in {n} min"
T_STATS_TITLE="Last 24 h"
T_STATS_COUNT="Readings: {n}"
T_STATS_MINMAX="Min / max: {a} / {b} {u}"
T_STATS_AVG="Average: {a} {u}"
T_STATS_TIR="In range ({lo}–{hi} {u}): {r}%"
T_STATS_OUT="Below: {b}%   Above: {a}%"
T_GMI_TITLE="A1C: {g}% ({d} d)"
T_GMI_NONE="A1C: not enough data"
T_GMI_ROW="{d} days: {g}% (mean {m} {u}, data {c}%)"
T_GMI_LOW="{d} days: not enough data ({c}% coverage)"
T_GMI_NOTE="Estimate, not a lab result. Needs 70%+ data coverage"
T_SENSOR="Sensor: day {n} of {t}, {l} left"
T_SENSOR_EXPIRED="Sensor: past its wear time by {l}"
T_SENSOR_WARMUP="Sensor: warming up, {n} min left"
T_SPAN_DH="{d} d {h} h"
T_SPAN_HM="{h} h {m} min"
T_SPAN_M="{m} min"
T_STATS_TITLE_PART="Last 24 h ({h} h of data)"
T_STATS_VAR="Variability: SD {s} {u}, CV {c}%"
T_STATS_LOWS="Below {lo}: {n}x, {m} min, lowest {v} {u}"
T_REP_TITLE="Glucose report"
T_REP_PERIOD="Last {n} days"
T_REP_GENERATED="generated {t} from the local log files; nothing is sent anywhere"
T_REP_NODATA="No readings in the log for the last {n} days."
T_REP_NOLOG="Logging is off or the log folder does not exist, so there is nothing to report."
T_REP_SUMMARY="Summary"
T_REP_READINGS="Readings"
T_REP_COVERAGE="Data coverage"
T_REP_MEAN="Mean glucose"
T_REP_GMI="GMI (est. A1C)"
T_REP_NA="n/a (needs 70% coverage)"
T_REP_SD="Standard deviation"
T_REP_CV="Variability (CV)"
T_REP_MINMAX="Lowest / highest"
T_REP_TIR="Time in ranges"
T_REP_R_VLOW="Very low (below {x} {u})"
T_REP_R_LOW="Low ({x}-{lo} {u})"
T_REP_R_IN="In range ({lo}-{hi} {u})"
T_REP_R_HIGH="High ({hi}-{x} {u})"
T_REP_R_VHIGH="Very high (above {x} {u})"
T_REP_PROFILE="Daily profile"
T_REP_PROFILE_NOTE="Every reading of the period grouped by hour of the day. The line is the median; the shading around it fades from the middle outwards, so the darker it is, the more of the readings lie there, and the whole shaded area holds 90% of them (5-95%). The green area is your target range. Hours with fewer than 3 readings are left out. Hover over an hour for its numbers."
T_REP_DAYS="Day by day"
T_REP_COL_DATE="Date"
T_REP_COL_N="Readings"
T_REP_COL_MEAN="Mean"
T_REP_COL_RANGE="Min - max"
T_REP_COL_TIR="In range"
T_REP_COL_LOW="Below"
T_REP_LOWS="Low episodes (below {lo} {u})"
T_REP_LOWS_NONE="No low episodes in this period."
T_REP_COL_START="Start"
T_REP_COL_DUR="Minutes"
T_REP_COL_LOWEST="Lowest"
T_REP_RATES="Fastest changes (about 15 minutes)"
T_REP_RISE="Fastest rise: +{d} {u} ending {t}"
T_REP_FALL="Fastest fall: -{d} {u} ending {t}"
T_REP_DISCLAIMER="An overview computed from CGM readings; it is not a medical device or medical advice. Discuss patterns with your diabetes care team."
T_TOOL_REPORT="Last {n} days"
T_REP_NA_SHORT="n/a"
T_REP_CMP="Compared with the previous {n} days"
T_REP_CMP_PREV="Previous {n} days"
T_REP_CMP_CUR="Last {n} days"
T_REP_CMP_DELTA="Change"
T_REP_CMP_TIR="Time in range"
T_REP_CMP_BELOW="Time below range"
T_REP_CMP_ABOVE="Time above range"
T_REP_CMP_LOWS="Low episodes"
T_REP_CMP_LOWMIN="Minutes below range"
T_REP_CMP_LOWDATA="The previous period has only {c}% data coverage, so this comparison is rough."
T_SNOOZE_ACTIVE="Alerts snoozed until {t} (below {x} {u} still alerts)"
T_TOOL_SNOOZE_30="Snooze alerts for 30 min"
T_TOOL_SNOOZE_120="Snooze alerts for 2 hours"
T_TOOL_SNOOZE_MORNING="Snooze alerts until 07:00"
T_TOOL_UNSNOOZE="Resume alerts"
T_TOOL_EXPORT_30="Export CSV: last 30 days"
T_TOOL_EXPORT_ALL="Export CSV: all data"
T_EXPORT_NOLOG="Logging is off or the log folder does not exist, so there is nothing to export."
T_ALERT_PREDICT_TITLE="Glucose falling"
T_ALERT_PREDICT_MSG="{v} {u} {a}: below {lo} {u} in about {m} min"
T_ERR_NOJQ="jq is not installed: run 'brew install jq' (newer macOS versions include it in /usr/bin)"
T_CFG_I18N="Translations folder (i18n/) not found, showing English. Run install.sh, or copy i18n/ to ~/.cgm-librelinkup-swiftbar/"
T_GMI_CALC="A1C: calculating…"
T_ALERT_PREDICT_HIGH_TITLE="Glucose rising"
T_ALERT_PREDICT_HIGH_MSG="{v} {u} {a}: above {hi} {u} in about {m} min"
T_REP_SENSORS="Sensors started in this period"
T_TOOL_NOTE="Add a note…"
T_NOTE_TITLE="Glucose note"
T_NOTE_PROMPT="A short note for the log (meal, insulin, exercise, …):"
T_REP_NOTES="Notes"
T_REP_COL_TIME="Time"
T_REP_COL_NOTE="Note"
T_REP_COL_ATNOTE="At note"
T_REP_COL_HIGHEST2="Highest in 2 h"
T_REP_COL_LOWEST2="Lowest in 2 h"
T_REP_PARTS="Night and day"
T_REP_PART_NIGHT="Night ({a}-{b})"
T_REP_PART_DAY="Day ({a}-{b})"
T_REP_COL_HIGH="Above"
T_NOTE_NOLOG="Logging is off, so notes cannot be saved."
T_TOOL_NOTE_PRESET="{n}"
T_NOTE_PRESETS="Meal;Insulin;Exercise"
T_ALERT_SENSOR_TITLE="Sensor ending"
T_ALERT_SENSOR_MSG="The sensor has {l} left. Prepare a new one."
T_ALERT_SENSOR_EXPIRED_MSG="The sensor's wear time ended {l} ago. Replace it."
T_ERR_PATIENT="LLU_PATIENT '{p}' does not name exactly one of the {n} people this account follows. Use a number or more of the name:"
T_PATIENT="Patient: {n} ({i} of {c})"
T_PATIENT_HINT="Patient: {n} (1 of {c}); set LLU_PATIENT to choose"
T_NOTES="Notes"
T_ALERTS="Alerts"
T_INFO="Info"
T_REPORTS="Reports"
T_TOOL_NOTE_EARLIER="Add an earlier note…"
T_TOOL_NOTE_UNDO="Undo last note: {n}"
T_NOTE_AGO_PROMPT="How many minutes ago did it happen? (1-1440)"
T_NOTE_BAD_AGO="That is not a number of minutes between 1 and 1440."
T_NOTE_NOTHING_TO_UNDO="There is no note to undo."
T_MEAL_WORDS="meal;lunch;dinner;breakfast;supper;snack"
T_REP_MEALS="After meals"
T_REP_MEALS_AVG="Average"
T_REP_MEALS_N="{n} meals"
T_REP_MEALS_AT="Glucose at the meal"
T_REP_MEALS_PEAK="Highest in the next 2 h"
T_REP_MEALS_RISE="Rise to the highest"
T_REP_MEALS_TIME="Minutes to the highest"
T_REP_MEALS_2H="Glucose 2 h after"
T_REP_MEALS_NOTE="Notes containing one of these words count as meals: {w}. Each is compared with the readings around it; an overview of your own notes, not advice."
T_ALERT_RATE_FALL_TITLE="Glucose falling fast"
T_ALERT_RATE_FALL_MSG="{v} {u} {a}: dropping about {r} {u} per minute"
T_ALERT_RATE_RISE_TITLE="Glucose rising fast"
T_ALERT_RATE_RISE_MSG="{v} {u} {a}: rising about {r} {u} per minute"
T_REP_NARROW="Time in narrow range ({lo}-{hi} {u})"
T_REP_COL_NARROW="Narrow {lo}-{hi}"
T_REP_GRI="GRI (glycemia risk index)"
T_REP_GRI_NOTE="GRI condenses the time very low, low, high and very high into one number, 0 (best) to 100 (worst), with the consensus limits 54, 70, 180 and 250 mg/dL. Zone A: below 20, B: 20-40, C: 40-60, D: 60-80, E: 80 and more."
T_REP_WEEK="Weekdays and weekends"
T_REP_PART_WEEKDAYS="Weekdays (Mon-Fri)"
T_REP_PART_WEEKEND="Weekends (Sat-Sun)"
T_REP_AN="Analysis and gentle suggestions"
T_REP_AN_INTRO="Plain observations from the numbers above, made by fixed rules (not by a clinician), each with an idea that people often talk through with their diabetes team to make the curve steadier. They are suggestions, not advice, and nothing here tells you what to do about medication."
T_AN_FEWDATA="Too little data for an analysis: only {c}% of the period is covered by readings."
T_AN_CV_OK="Variability is low: CV {cv}% is within the 36% consensus target, so the curve is fairly steady. Keep doing what works."
T_AN_CV_HIGH="Variability is on the high side: CV {cv}% is above the 36% consensus target, so the curve swings a lot. A steadier, more linear curve often goes with regular meal times and similar meal sizes, steady activity and enough sleep. Which of these fits you is a good question for your care team."
T_AN_TIR_OK="Time in range is {tir}%, at or above the 70% consensus target."
T_AN_TIR_LOW="Time in range is {tir}%, below the 70% consensus target. The day-by-day table and the daily profile show when it is lost; worth raising with your care team."
T_AN_TBR_HIGH="Time below range is {tbr}% ({vl}% very low); the consensus targets are under 4% and under 1%. Lows come first: please talk to your care team about them before anything else on this list."
T_AN_TAR_HIGH="Time above range is {tar}% (consensus target: under 25%). Highs after meals or overnight are the usual places to look; the sections above show where they happen."
T_AN_HOURS="The curve is highest around {hh}:00 (median {hv} {u}) and lowest around {lh}:00 (median {lv} {u}); it is least predictable around {sh}:00, where 5% of readings are below {sl} and 5% above {sx} {u}. A steadier curve is mostly about flattening those peaks and the least predictable hours."
T_AN_NIGHT_HIGHER="Nights run higher than days (mean {nm} against {dm} {u}; time in range {nt}% against {dt}%). The evening meal and what happens around bedtime are the usual things to review with your care team."
T_AN_NIGHT_LOWER="Nights run lower than days (mean {nm} against {dm} {u}; time in range {nt}% against {dt}%). Worth a look together with the low episodes, and with your care team."
T_AN_WEEKEND="Weekends differ from weekdays: time in range {wet}% against {wdt}%, CV {wec}% against {wdc}%. A different routine (meal times, sleep, activity) often explains it, and keeping the routine closer to the weekday one tends to steady the curve."
T_AN_LOWS_TIME="{k} of {c} low episodes started around {h}:00. A pattern in time often points to something in the hours before it (a meal, exercise, a dose); a good thing to review with your care team."
T_AN_MEALS_HIGH="After meals the glucose typically rises {r} {u} to a peak about {t} minutes later (average of {m} notes). Big spikes are often smoothed by smaller portions, less fast-absorbing carbohydrate or a short walk afterwards; how meals and doses are timed is a question for your care team."
T_AN_MEALS_OK="After meals the rise is moderate: {r} {u} on average, peaking about {t} minutes later ({m} notes). Meals do not look like the main source of swings."
T_AN_TREND_TIR_UP="Time in range rose by {d} points compared with the previous period."
T_AN_TREND_TIR_DOWN="Time in range fell by {d} points compared with the previous period."
T_AN_TREND_CV_DOWN="Variability (CV) fell by {d} points compared with the previous period: the curve got steadier."
T_AN_TREND_CV_UP="Variability (CV) rose by {d} points compared with the previous period: the curve got less steady."
T_ERR_DLG_TITLE="LibreLinkUp server response"
T_ERR_DLG_WHEN="Time: {t}"
T_ERR_DLG_REQ="Request: {r}"
T_ERR_DLG_CODE="HTTP status: {c}"
T_ERR_DLG_NORESP="No response from the server ({x})"
T_ERR_DLG_BODY="Server response:"
T_ERR_DLG_EMPTY="(empty)"
T_ERR_DLG_NONE="No failed request is recorded: this problem did not come from the server's reply."
T_ERR_DLG_COPY="Copy"
T_TOOL_DOCTOR="Diagnostics"
T_REP_WD_SHORT="Mon;Tue;Wed;Thu;Fri;Sat;Sun"
T_REP_HEATMAP="Heat map: every hour of every day"
T_REP_HEATMAP_WEEK="Heat map: every hour by weekday"
T_REP_HEATMAP_NOTE="Average glucose of each hour (hover for the value and the number of readings); grey = no readings. A column that stays one colour is a steady hour of the day, a row that changes colour is an unsteady day."
T_REP_HOURLY="Time in ranges by hour of the day"
T_REP_HOURLY_NOTE="For every hour of the day, the share of the period's readings in each range, stacked to 100%: very low (below {vlo} {u}) at the bottom, then low (below {lo}), in range ({lo}-{hi}), high and very high (above {vhi}) at the top. A thick green band means that hour is mostly in range; a wide amber or red band shows when highs or lows tend to happen. Hover over an hour for its shares."
T_REP_HQ_BELOW="below"
T_REP_HQ_IN="in range"
T_REP_HQ_ABOVE="above"
T_REP_BESTWORST="Best and hardest day"
T_REP_BESTWORST_NOTE="The day with the most and the day with the least time in range (days with readings in at least 12 hours). Dashed grey lines are your notes (numbered below the chart) and an orange one is a new sensor. The curve takes the colour of the glucose: green in range, amber above it, red below it, melting into each other around the limits."
T_REP_BEST_DAY="Best day: {d}"
T_REP_HARD_DAY="Hardest day: {d}"
T_REP_DAY_STATS="in range {t}%, below {b}%, mean {m} {u}"
T_REP_SENSOR_START="new sensor"
T_REP_ALLMEALS="All meals"
T_REP_MEALS_CURVE="Change after a meal ({u}), by minutes from the note"
T_REP_MEALS_CURVE_NOTE="Each line is the average change from the glucose at the meal, for notes with the same meal word (at least two) and for all meals (black). Hover a line for its numbers."
T_REP_RANGE="{a} to {b}"
T_REP_NODATA_R="No readings in the log from {a} to {b}."
T_REP_CMP_R="Compared with the previous period"
T_REP_CMP_PREV_R="Before ({a} to {b})"
T_REP_CMP_CUR_R="This period ({a} to {b})"
T_REP_MAGE="MAGE (mean swing)"
T_REP_MODD="MODD (day to day)"
T_REP_VAR_NOTE="MAGE is the average size of the swings that are larger than one standard deviation (of the 15-minute means), so it shows how big the real ups and downs are. MODD is the average difference between the same time of day on consecutive days, so it shows how repeatable the days are. Smaller is steadier for both."
T_REP_TG="Against the consensus targets"
T_REP_TG_YOURS="Yours"
T_REP_TG_TARGET="Target"
T_REP_TG_MET="met"
T_REP_TG_NOT="not met"
T_REP_TG_TIR="Time in range ({lo}-{hi} {u})"
T_REP_TG_BELOW="Time below {x} {u}"
T_REP_TG_ABOVE="Time above {x} {u}"
T_REP_TG_NOTE="International consensus targets for adults with type 1 or type 2 diabetes (Battelino et al., 2019), with the fixed limits 3.0 / 3.9 / 10.0 / 13.9 mmol/L (54 / 70 / 180 / 250 mg/dL), not your own range. Older or higher-risk people and pregnancy have different targets: ask your care team."
T_REP_RC="How fast the glucose changes"
T_REP_RC_FF="Falling fast (over {t} per minute)"
T_REP_RC_F="Falling (over {t} per minute)"
T_REP_RC_S="Steady (under {t} per minute)"
T_REP_RC_R="Rising (over {t} per minute)"
T_REP_RC_RF="Rising fast (over {t} per minute)"
T_REP_RC_NOTE="The share of readings by how fast the glucose was changing over the previous 15 minutes. A steadier, more linear curve spends more of its time in the grey middle."
T_REP_LOWS_SPLIT="{k} of {c} low episodes started at night ({a}-{b}) and {d} by day."
T_REP_COL_FALL30="Change in the 30 min before"
T_REP_COL_NOTES3="Notes in the 3 h before"
T_REP_LOWS_NOTE="The change is from 30 minutes before the first reading below the range; a minus sign is a fall. The notes are the ones you wrote in the three hours before."
T_REP_SENSOR_TABLE="Sensor by sensor"
T_REP_COL_FIRST24="Mean, first 24 h"
T_REP_SENSOR_NOTE="Each sensor from its start until the next one (or until now), within this period. Sensors often read a little differently in their first day."
T_REP_WEEKS="Week by week"
T_REP_WEEKS_NOTE="Each bar is a week, Monday to Sunday (labelled with its first date with data): the share of time below (red), in (green) and above (orange) the range. The first and the last week may be partial. Hover for the numbers."
T_REP_QUALITY="Data quality"
T_REP_GAPS="{c} gaps of more than 30 minutes in the readings, {t} in all ({p}% of the period). The longest:"
T_REP_GAPS_NONE="No gaps of more than 30 minutes in the readings."
T_REP_COL_LEN="Length"
T_TOOL_MORE="More…"
T_TOOL_REPORT_MONTH="This month"
T_TOOL_REPORT_LAST="Last month"
T_TOOL_REPORT_RANGE="Custom range…"
T_TOOL_REPORT_ARCHIVE="Open saved reports"
T_REP_ASK_TITLE="Report for a range of dates"
T_REP_ASK_PROMPT="From and to (both included), as YYYY-MM-DD..YYYY-MM-DD, or a month as YYYY-MM:"
T_REP_ASK_BAD="That is not a valid period. Use YYYY-MM-DD..YYYY-MM-DD (at most a year) or YYYY-MM."
T_REP_AUTO_TITLE="Glucose report"
T_REP_AUTO_WEEK="The report of week {w} is ready (Reports -> Open saved reports)."
T_REP_AUTO_MONTH="The report of {m} is ready (Reports -> Open saved reports)."
T_REP_TIP_MEDIAN="median"
T_REP_TIP_READINGS="readings"
T_ALERT_STUCK_TITLE="Value not changing"
T_ALERT_STUCK_MSG="The reading has been {v} {u} for {t} without a change. The sensor may be stuck or not measuring; if unsure, check it another way."
T_TOOL_STUCK="Value not changing"
T_ALERT_LONGHIGH_TITLE="Glucose high for a long time"
T_ALERT_LONGHIGH_MSG="{v} {u} {a}: above {hi} {u} for {t}"
T_TOOL_SETTINGS="Settings"
T_TOOL_CHART="Chart in the menu bar"
T_TOOL_SETUP="Setup…"
T_SETUP_TITLE="LibreLinkUp setup"
T_SETUP_EMAIL="The e-mail address of your LibreLinkUp (follower) account:"
T_SETUP_BADMAIL="That does not look like an e-mail address (letters, digits and . _ % + - only before the @)."
T_SETUP_REGION="Server region (eu: most of Europe; the app tells you when the account lives elsewhere):"
T_SETUP_YES="Yes"
T_SETUP_NO="No"
T_SETUP_PASSWORD="There is no password for {e} in the Keychain yet. Open Terminal to type it there now? (It is asked for by the system, never put in a dialog.)"

# time-in-range goal, patterns, PDF, recent notes
T_STATS_GOAL="Goal {g}%: {bar} {st}"
T_STATS_GOAL_MET="reached"
T_STATS_GOAL_TODO="{d} points to go"
T_AN_GOAL_MET="Your own goal for the time in range is {g}%: you are at {tir}%, so it is reached."
T_AN_GOAL_MISS="Your own goal for the time in range is {g}%: you are at {tir}%, {d} points short."
T_AN_PAT_HIGH="Around {h}:00 the average was above the high limit on {k} of {n} days. A repeating high at one time of day usually has one repeating cause (a meal, a dose, a habit), which is easier to find than a random one."
T_AN_PAT_LOW="Around {h}:00 the average was below the low limit on {k} of {n} days. A low that comes back at the same time of day is worth discussing with your care team."
T_AN_PAT_NOTE_LOWS="{k} of {c} low episodes came within 3 hours after a note starting with “{w}”. It may be a coincidence, but it is worth a look."
T_AN_PAT_NOTE_RISE="After notes starting with “{w}” ({n} times) the glucose rose on average by {r} {u} within 3 hours."
T_TOOL_PDF="Save as PDF: last {n} days"
T_PDF_DONE="The PDF is saved"
T_PDF_NOBROWSER="No Chromium-based browser (Chrome, Edge, Brave, Chromium) was found, so the report is opened instead: press Cmd+P and choose Save as PDF."
T_REP_GOAL_MET="Your goal: {g}% in range. Reached ({r}%)."
T_REP_GOAL_TODO="Your goal: {g}% in range. {d} points to go ({r}%)."
T_TOOL_RECENT_CLEAR="Clear recent notes"
T_TOOL_RECENT="Recent"

# sensor statistics, one page for a visit
T_SENSOR_STATS_SINCE="Since it started ({d}): {n} readings"
T_SENSOR_STATS_AVG="Average: {a} {u}, variability CV {c}%"
T_SENSOR_STATS_TIR="In range ({lo}–{hi} {u}): {r}%   Below: {b}%   Above: {a}%"
T_TOOL_VISIT="One page for your visit (PDF)"

# report footer, PDF without data
T_REP_FOOTER="Report made by {p}, author {a}"
T_PDF_NODATA="There is nothing to put in a PDF: the log has no readings for this period."

# quiet hours, comparing two periods, the weekly summary
T_QUIET_ACTIVE="Quiet hours until {t} (below {x} {u} still alerts)"
T_REP_AUTO_WEEK_SUM="Week {w}: time in range {t}%{c}, {n} low episodes, mean {m} {u}. The report is ready (Reports -> Open saved reports)."
T_REP_AUTO_CHANGE=" ({d} points against the week before)"

# forecast, weekday pattern, note marks, first 24 hours of the sensors
T_ACTIVITY_WORDS="Exercise;Walk;Run;Gym;Bike;Sport;Training"
T_INSULIN_WORDS="Insulin;Dose;Bolus"
T_AN_WEEKDAY="{w} is your hardest day of the week: time in range {a}%, against {b}% on {x}, the best (over at least {n} of each). What is different on that day (meals, routine, activity, sleep) is worth a look."
T_REP_MARKS_NOTE="The ticks under the chart are your notes by time of day (hover for the text): meals and activity, from the words in MEAL_WORDS and ACTIVITY_WORDS."
T_REP_MARK_ACTIVITY="activity"
T_REP_MARK_MEAL="meals"
T_REP_SENSOR_FIRST="The first 24 hours of each sensor ({u})"
T_REP_SENSOR_FIRST_NOTE="Every line is the mean glucose in half-hour steps from the moment a sensor was started, for the latest sensors that started in the period. A line that differs from the others in the first hours points to a sensor that needed time to settle (or to a different start).  The green band is your target range."

# diagnostics (--doctor)
T_DR_AGO_MIN="{n} min ago"
T_DR_AGO_H="{n} h ago"
T_DR_AGO_D="{n} d ago"
T_DR_TITLE="cgm-librelinkup-swiftbar {v}: diagnostics, {t}"
T_DR_SAFE="(safe to share: the e-mail address is masked and no password or token is shown)"
T_DR_H_SYSTEM="System"
T_DR_H_PLUGIN="Plugin"
T_DR_H_SETTINGS="Settings"
T_DR_H_FOLDERS="Folders"
T_DR_H_SERVER="Server"
T_DR_H_SESSION="Session and state"
T_DR_H_LOGS="Logs"
T_DR_H_FEATURES="Features"
T_DR_H_SWIFTBAR="SwiftBar"
T_DR_SYS="macOS {os} ({arch}), bash {bash}, language {lang}"
T_DR_BASH_OK="bash 3.2 (the macOS /bin/bash, what SwiftBar uses)"
T_DR_BASH_OTHER="not the macOS bash 3.2: results may differ from what SwiftBar sees"
T_DR_TOOL_MISSING="{p} not found (PATH: {path})"
T_DR_TOOL_OPT="{p} not found: some features will not work"
T_DR_SCRIPT="script: {p}"
T_DR_EXEC_OK="the script is executable"
T_DR_EXEC_NO="the script is not executable (chmod +x)"
T_DR_PATH_OK="the path is absolute and safe, so the menu actions (snooze, notes, reports) are shown"
T_DR_PATH_BAD="the path is relative or contains characters other than letters, digits and ._/~+@-: the menu actions that start the script are hidden"
T_DR_I18N_OK="translations: {d}"
T_DR_I18N_NO="no i18n folder found: English only"
T_DR_CFG_OK="no configuration warnings"
T_DR_CFG_W="config: {t}"
T_DR_CONF_OK="config file: {f}"
T_DR_CONF_NO="no config file ({f}): defaults apply"
T_DR_EMAIL_NO="LLU_EMAIL is not set (Settings -> Setup asks for it)"
T_DR_EMAIL_OK="LLU_EMAIL is set ({m})"
T_DR_REGION="region {r} (API {a}), unit {u}, range {lo}-{hi} mg/dL, logging {l}"
T_DR_ON="on"
T_DR_OFF="off"
T_DR_PW_OK="the password is in the Keychain (service librelinkup)"
T_DR_PW_NO="no password in the Keychain: security add-generic-password -s librelinkup -a '<your e-mail>' -w"
T_DR_DIR_NONE="{d} does not exist yet (created on first use)"
T_DR_DIR_OK="{d} is writable (mode {m})"
T_DR_DIR_RO="{d} is not writable"
T_DR_DIR_OPEN="{d} is readable by others (mode {m}; the plugin creates it as 700)"
T_DR_SRV_NOMAIL="skipped (no e-mail)"
T_DR_SRV_DOWN="cannot reach {a} ({w})"
T_DR_SRV_OK="the server answers (HTTP 200): {a}"
T_DR_SRV_NOBODY="the account follows nobody: accept the invitation in LibreLinkUp"
T_DR_SRV_MANY_SEL="the account follows {n} people; LLU_PATIENT is '{p}'"
T_DR_SRV_MANY="the account follows {n} people and LLU_PATIENT is not set: the first one is shown"
T_DR_SRV_ONE="the account follows one person"
T_DR_SRV_REFUSED="the session was refused (HTTP {c}): the next refresh signs in again"
T_DR_SRV_NOSESSION="the server answers (HTTP {c} without a session: the next refresh signs in)"
T_DR_SRV_429="too many requests (HTTP 429): wait a few minutes"
T_DR_SRV_UNEXPECTED="unexpected answer (HTTP {c})"
T_DR_SRV_NOTOOLS="skipped (curl or jq missing)"
T_DR_TOKEN_OK="a session token is stored (cache/token, {a})"
T_DR_TOKEN_NO="no session token yet"
T_DR_LOGINFAIL="the last sign-in was rejected ({k}, HTTP {c}, {a}): sign-in is paused for {m} min"
T_DR_LASTERR="the last failed request: {u} HTTP {c} ({a}), see Tools / click the error line"
T_DR_LAST_OK="a last reading is cached"
T_DR_LAST_NO="no cached reading yet"
T_DR_SNOOZED="alerts are snoozed until {t}"
T_DR_GMILOCK="a GMI lock older than 10 minutes is left over: rm cache/gmi.lock"
T_DR_LOG_OFF="logging is off (LOG_ENABLED=0)"
T_DR_LOG_NONE="no log folder yet"
T_DR_LOG_EMPTY="the log folder holds no logs yet"
T_DR_LOG_COUNT="{n} log files, {k} KB"
T_DR_LOG_OLD="{n} log file(s) in an older format (upgraded in place when next written)"
T_DR_LOG_LAST="the last logged reading is {a}"
T_DR_NOTES="{n} notes"
T_DR_EVENTS="{n} sensor starts recorded"
T_DR_PDF_OK="Save as PDF will use {b}"
T_DR_PDF_NO="no Chromium-based browser found for Save as PDF (Chrome, Edge, Brave, Chromium, or PDF_BROWSER): the report is opened instead"
T_DR_IN_FORCE="; in force now"
T_DR_NIGHT="night limits from {a}:00 to {b}:00: low {l}, high {h} {u}{n}"
T_DR_AS_DAY="as by day"
T_DR_NIGHT_NO="no night limits (ALERT_LOW_NIGHT, ALERT_HIGH_NIGHT)"
T_DR_QUIET="quiet hours: {h}{w}{n}"
T_DR_NONE="none"
T_DR_QUIET_WE=", at weekends {x}"
T_DR_QUIET_NOW="; in force now, until {t}"
T_DR_QUIET_NO="no quiet hours (QUIET_HOURS)"
T_DR_SENSOR_OK="the current sensor has {n} readings in the log since {t}"
T_DR_SENSOR_NO="no statistics for the current sensor yet (needs logging and 30 readings since it started)"
T_DR_TMP="{n} temporary report file(s) left over (removed after an hour, at the next report)"
T_DR_SB_OK="SwiftBar is running"
T_DR_SB_NO="SwiftBar is not running"
T_DR_SB_UNKNOWN="could not tell whether SwiftBar is running (pgrep failed with status {s}: no access to the list of processes from here)"
T_DR_SB_DIR="plugin folder: {d}"
T_DR_SB_COPIES="{n} copies of the plugin in the folder: each one fetches and alerts on its own (fine only for two different people)"
T_DR_SB_STRAY="files that are not plugins in the plugin folder (SwiftBar treats every file there as a plugin):{f}"
T_DR_SB_CLEAN="the plugin folder holds no stray files"
T_DR_SB_NODIR="the SwiftBar plugin folder could not be read from its preferences"
T_DR_RESULT="Result: {f} problems, {w} warnings"

# training mode
T_TOOL_TRAINING_60="1 hour"
T_TOOL_TRAINING_120="2 hours"
T_TOOL_TRAINING_OFF="End training mode"
T_TRAINING_ACTIVE="Training mode until {t}: low alert below {x} {u}"
T_DR_TRAINING="training mode until {t} (low alert below {x} mg/dL)"
T_DR_TRAINING_NO="no training mode (low alert below {x} mg/dL while it lasts: TRAINING_LOW)"
T_TOOL_TRAINING="Training"
T_TRAINING_NOTE="Training {n} min"

# fall after a meal
T_ALERT_POSTMEAL_TITLE="Falling fast after a meal"
T_ALERT_POSTMEAL_MSG="{v} {u} {a}: down {d} {u} in the last 30 minutes, after a meal at {t} ({n})."
T_ALERT_POSTMEAL_USUAL="After your meals the biggest fall in 30 minutes is usually {x} {u}."
T_TOOL_POSTMEAL="Fall after a meal"

# sensor change report
T_SC_TITLE="Sensor change report"
T_SC_INTRO="The first {h} hours of the sensor started {c}, next to the same hours of the sensor before it (started {p})."
T_SC_PARTIAL="The current sensor is not yet 3 days old, so only its first {h} hours are compared."
T_SC_COMPARE="The two sensors"
T_SC_CHART="Glucose by hour since the start"
T_SC_CHART_NOTE="Every line is the mean glucose of each hour since the sensor was started. A sensor that differs from the other in the first hours may have needed time to settle; a difference that lasts is worth a look, with your care team if it worries you. The green band is your target range."
T_SC_PREVIOUS="(before)"
T_SC_CURRENT="(now)"
T_SC_NOSENSORS="A sensor change report needs the starts of two sensors in the log; the plugin notes a start when a new sensor is activated."
T_SC_TOOEARLY="The current sensor is less than 6 hours old: too early to compare."
T_SC_NODATA="There are no readings of the current sensor in the log."
T_SC_AUTO="The report of the first days of the sensor started {d} is ready (Reports -> Open saved reports)."
T_TOOL_SENSORREPORT="Sensor change report"
T_TOOL_SENSORREPORT_AUTO="Report after a sensor change"

# setup: the goal, the quiet hours and the limits

# Settings: more switches
T_TOOL_PREDICT="Predicted low or high"
T_TOOL_NODATA="No data"
T_TOOL_REPORTAUTO="Weekly and monthly report"
T_TOOL_SHORTCUT="Send readings to Shortcuts"

# Settings: lists, sounds, daily summary
T_TOOL_UNIT="Unit"
T_TOOL_LOWLIMIT="Low limit"
T_TOOL_HIGHLIMIT="High limit"
T_TOOL_SOUNDS="Alert sounds"
T_SOUND_LOW="Low"
T_SOUND_HIGH="High"
T_SOUND_URGENT="Urgent low"
T_SOUND_OTHER="Other alerts"
T_SOUND_NONE="No sound"
T_TOOL_DAILY="Daily summary"
T_DAILY_TITLE="Daily summary"
T_DAILY_MSG="In range {t}%, lowest {a}, highest {b} {u}, lows: {n}"

# --doctor: Shortcuts
T_DR_SC_OFF="Shortcuts: off (SHORTCUT_ON=0, Settings -> Send readings to Shortcuts)"
T_DR_SC_FILE="Shortcuts: latest.json written {a}"
T_DR_SC_NOFILE="Shortcuts: latest.json is not written yet (it is with the next fresh reading)"
T_DR_SC_NONAME="Shortcuts: no SHORTCUT_NAME, only latest.json is written"
T_DR_SC_NOCMD="Shortcuts: the shortcuts command is missing (macOS 12 or newer has it), only latest.json is written"
T_DR_SC_FOUND="Shortcuts: the Shortcut '{n}' exists"
T_DR_SC_MISSING="Shortcuts: there is no Shortcut named '{n}' (see the list with: shortcuts list)"

# Today, listening to a sound
T_TODAY_TITLE="Today"
T_SOUND_LISTEN="Listen (without choosing)"

# health in the menu, hint in the report
T_HEALTH_OK="all fine"
T_HEALTH_N="{n} to check"
T_REP_MEALS_HINT="There is no meal section and no chart of the glucose after meals: they need at least 3 notes with a meal word ({w}) that have readings around them; this period has {n}."

# Alerts menu
T_TOOL_ALERT_LOW="Low glucose"
T_TOOL_ALERT_HIGH="High glucose"

# why a part of the report is missing
T_REP_CMP_NONE="No comparison with the previous period: the log has no readings for it."
T_AN_HINT_WEEKDAY="The hardest day of the week appears when at least five weekdays have three days of readings each, so a period of about three weeks or more."

T_TOOL_MEALWORDS="Count as a meal"
T_TOOL_MEALWORDS_CLEAR="Clear list"

# Getting started
T_START_TITLE="Getting started: {n} of {t}"
T_START_LOG_DONE="Logging is on"
T_START_LOG="Turn on logging (notes and reports need it)"
T_START_NOTE_DONE="You have written a note"
T_START_NOTE="Add your first note (a meal, insulin, exercise)"
T_START_REPORT_DONE="You have made a report"
T_START_REPORT="Look at a report of the last 7 days"
T_START_HIDE="Hide this list"
T_TOOL_MEALWORDS_NONE="No words yet: they come from your notes"

# Language in Settings
T_TOOL_LANGUAGE="Language"
T_TOOL_LANGAUTO="Automatic (from macOS)"

# more lists in Settings, the update check
T_TOOL_OFF="off"
T_TOOL_NIGHTLOW="Night low limit"
T_TOOL_NIGHTHIGH="Night high limit"
T_TOOL_TRAININGLIMIT="Training limit"
T_TOOL_QUIET="Quiet hours"
T_TOOL_REPEAT="Repeat alerts every"
T_TOOL_GOAL="Goal for time in range"
T_TOOL_UPDATE="Check for new versions"
T_UPDATE_AVAILABLE="Update available: v{v} (this is v{c})"

# a link to say thanks
T_TOOL_COFFEE="☕ Buy me a coffee"

# Settings: the two submenus of lists
T_TOOL_LIMITS="Unit and limits"
T_TOOL_TIMING="Hours and repeating"
T_TOOL_NIGHT="Night hours"

# --doctor: the update check
T_DR_UPD_OFF="update check: off (UPDATE_CHECK_ON=0, Settings -> Check for new versions)"
T_DR_UPD_ON="update check: on, asked {a}, the newest version known is {v}"
T_DR_UPD_NEVER="update check: on, not asked yet (it is asked once a day, after a fresh reading)"
T_DR_UPD_NEWER="a newer version exists: v{v} (this is v{c}), see Tools"
__EN_LANG__
# END EMBEDDED en.lang
# --- Data ---
# Data: the LibreLinkUp API: the client version, sign-in and its back-off, requests, the reasons of failures, the reading and the target range from a reply.

# init_api: the API host of the configured region (or the one the server redirected the account to).
init_api() {
  local rc_cfg rc_dest
  # Region => API host. An unknown value means Europe. (eu: most of Europe incl. Poland, eu2: Europe 2, de, fr,
  # us, ca, au, ap: Asia-Pacific, jp, ae: Middle East, la: Latin America)
  case ${LLU_REGION:-eu} in
    eu|eu2|de|fr|us|ca|au|ap|jp|ae|la) REGION=${LLU_REGION:-eu} ;;
    *) cfg_warn invalid LLU_REGION "$LLU_REGION" eu; REGION=eu ;;
  esac
  API="https://api-$REGION.libreview.io"
  # The server can redirect an account to another region (sign-in reply with data.redirect). The remembered
  # region applies only while the configured region is the same one it was saved for.
  REGION_CACHE="$CACHE_DIR/region"
  if [ -r "$REGION_CACHE" ]; then
    read -r rc_cfg rc_dest < "$REGION_CACHE"
    [[ $rc_cfg == "$REGION" && $rc_dest =~ ^[a-z0-9]{2,5}$ ]] && API="https://api-$rc_dest.libreview.io"
  fi
}

CACHE="$CACHE_DIR/token"

LAST="$CACHE_DIR/last"                    # last successful reading (used when there is no connection)

LASTERR="$CACHE_DIR/lasterror"            # the last failed exchange with the server (shown by clicking an error line)

LOGIN_FAIL="$CACHE_DIR/loginfail"         # "time kind code" of the last rejected sign-in (back-off)

LOGIN_BACKOFF_MIN=10                      # pause (minutes) after a rejected sign-in

# The API rejects too old app versions. The default version can be changed in the config
# (LLU_CLIENT_VERSION), and when the server demands a newer one (data.minimumVersion) the plugin adopts it
# on its own and remembers it in cache/client_version.
ver_re='^[0-9]{1,4}(\.[0-9]{1,4}){1,3}$'

ver_gt() {  # ver_gt A B: succeeds when version A is newer than B
  local IFS=. i x y
  # shellcheck disable=SC2206  # splitting the version strings on "." is the point
  local -a a=($1) b=($2)
  for i in 0 1 2 3; do
    x=$(( 10#${a[i]:-0} )); y=$(( 10#${b[i]:-0} ))
    (( x > y )) && return 0
    (( x < y )) && return 1
  done
  return 1
}

# init_client_version: the version sent to the API: the default, the configured one, or a newer one learned earlier.
init_client_version() {
  local cv
  CLIENT_VERSION=4.16.0
  if [ -n "${LLU_CLIENT_VERSION:-}" ]; then
    if [[ $LLU_CLIENT_VERSION =~ $ver_re ]]; then CLIENT_VERSION=$LLU_CLIENT_VERSION
    else cfg_warn invalid LLU_CLIENT_VERSION "$LLU_CLIENT_VERSION" "$CLIENT_VERSION"; fi
  fi
  VERSION_CACHE="$CACHE_DIR/client_version"
  if [ -r "$VERSION_CACHE" ]; then
    read -r cv < "$VERSION_CACHE"
    [[ $cv =~ $ver_re ]] && ver_gt "$cv" "$CLIENT_VERSION" && CLIENT_VERSION=$cv
  fi
}

set_headers() {
  # --connect-timeout: a hung network (e.g. a captive portal) does not block the menu for the full 15 s.
  H=(-s --connect-timeout 5 -m 15 -H "Content-Type: application/json" -H "product: llu.android" -H "version: $CLIENT_VERSION")
}

# learn_version: if the server reply contains a data.minimumVersion newer than ours, adopts it,
# remembers it and returns 0 (the caller should repeat the request). Otherwise returns 1.
learn_version() {
  local v
  [[ $HTTP_BODY == *minimumVersion* ]] || return 1
  v=$(jq -r '.data.minimumVersion // empty' <<<"$HTTP_BODY" 2>/dev/null)
  [[ $v =~ $ver_re ]] && ver_gt "$v" "$CLIENT_VERSION" || return 1
  CLIENT_VERSION=$v; set_headers
  ensure_dir "${VERSION_CACHE%/*}"; echo "$v" > "$VERSION_CACHE" 2>/dev/null
  return 0
}

# http CURL_ARGS...: performs the request and sets HTTP_BODY and HTTP_CODE ("000" = no connection).
http() {
  local out a
  HTTP_URL=""; for a in "$@"; do [[ $a == https://* ]] && HTTP_URL=$a; done
  out=$(curl "${H[@]}" -w $'\n%{http_code}' "$@"); CURL_RC=$?
  HTTP_CODE=${out##*$'\n'}
  HTTP_BODY=${out%$'\n'*}
  [[ $HTTP_CODE =~ ^[0-9]{3}$ ]] || HTTP_CODE=000
}

# save_exchange: remembers the last request that failed (cache/lasterror: time, URL, HTTP status, curl's exit status and the
# server's reply) so that clicking the error line in the menu can show it. The reply is untrusted text: control characters
# are dropped, token-like values are masked and it is cut at 1500 characters. The request itself (which holds the password
# or the token) is never stored.
save_exchange() {
  local body=$HTTP_BODY
  body=${body//[[:cntrl:]]/ }
  body=$(sed -E 's/"(token|accessToken|refreshToken|authTicket)" *: *"[^"]*"/"\1":"***"/g' <<<"$body" 2>/dev/null)
  body=${body:0:1500}
  ensure_dir "${LASTERR%/*}"
  printf '%s\n%s\n%s\n%s\n%s\n' "$NOW" "${HTTP_URL:-}" "${HTTP_CODE:-}" "${CURL_RC:-0}" "$body" > "$LASTERR" 2>/dev/null
  return 0
}

# curl_why RC: what curl's exit status usually means, in a few words.
curl_why() {
  case $1 in
    6) echo "could not resolve the host name" ;;
    7) echo "could not connect" ;;
    28) echo "timed out" ;;
    35|51|58|60) echo "TLS / certificate problem" ;;
    52) echo "the server sent an empty reply" ;;
    56) echo "the connection was reset" ;;
    *) echo "exit status $1" ;;
  esac
}

# After a rejected sign-in (wrong e-mail/password, lock, rate limit, new terms) we do not try again for
# LOGIN_BACKOFF_MIN minutes, so as not to hammer the API every minute and get the account locked.
# LOGIN_FAIL file: "time kind code". During the pause it sets reason/LOGIN_CODE/BACKOFF_LEFT.
login_allowed() {
  local last=0 kind="" code="" left
  [ -f "$LOGIN_FAIL" ] && read -r last kind code < "$LOGIN_FAIL"
  [[ $last =~ ^[0-9]+$ ]] || last=0
  left=$(( LOGIN_BACKOFF_MIN * 60 - ( NOW - last ) ))
  (( left > 0 )) || return 0
  BACKOFF_LEFT=$(( (left + 59) / 60 ))
  [[ $kind =~ ^(rejected|terms)$ ]] || kind=rejected
  [[ $code =~ ^[0-9]{3}$ ]] || code="?"
  reason=$kind; LOGIN_CODE=$code
  return 1
}

login_failed() {  # login_failed KIND CODE: records the pause and the reason
  LOGIN_ERR=$1; LOGIN_CODE=$2
  ensure_dir "${LOGIN_FAIL%/*}"; echo "$NOW $1 $2" > "$LOGIN_FAIL" 2>/dev/null
}

# login: 0 = we have a new token; 1 = error, the reason is in LOGIN_ERR (nopass|network|rejected|terms).
# Handles region redirects (data.redirect) and the requirement to accept new terms (data.step).
login() {
  local pass token uid aid step region
  LOGIN_ERR=""; LOGIN_CODE=""
  pass=$(security find-generic-password -s librelinkup -a "$EMAIL" -w 2>/dev/null) || { LOGIN_ERR=nopass; return 1; }
  local redirected=""
  for _ in 1 2 3; do
    # The password is passed through the environment and stdin so it never lands in process arguments (ps).
    http -X POST "$API/llu/auth/login" -d @- < <(LLU_PASS=$pass jq -n --arg e "$EMAIL" '{email:$e,password:env.LLU_PASS}')
    if [ "$(jq -r '.data.redirect // false' <<<"$HTTP_BODY" 2>/dev/null)" = true ]; then
      region=$(jq -r '.data.region // empty' <<<"$HTTP_BODY" 2>/dev/null)
      if [ -z "$redirected" ] && [[ $region =~ ^[a-z0-9]{2,5}$ ]]; then
        redirected=1; API="https://api-$region.libreview.io"
        ensure_dir "${REGION_CACHE%/*}"; echo "$REGION $region" > "$REGION_CACHE" 2>/dev/null
        continue   # sign in again on the server of the right region
      fi
    elif learn_version; then
      continue     # the server demanded a newer client version: retry with it
    fi
    break
  done
  step=$(jq -r '.data.step.type // empty' <<<"$HTTP_BODY" 2>/dev/null)
  if [ -n "$step" ]; then login_failed terms "$HTTP_CODE"; return 1; fi   # terms/privacy policy must be accepted in the app
  token=$(jq -r '.data.authTicket.token // empty' <<<"$HTTP_BODY" 2>/dev/null)
  uid=$(jq -r '.data.user.id // empty' <<<"$HTTP_BODY" 2>/dev/null)
  if [ -z "$token" ]; then
    # 000 = no connection: not the fault of the credentials, so no pause.
    if [ "$HTTP_CODE" = 000 ]; then LOGIN_ERR=network; else login_failed rejected "$HTTP_CODE"; fi
    return 1
  fi
  if ! [[ $token =~ ^[A-Za-z0-9._~+/=-]+$ ]]; then login_failed rejected "$HTTP_CODE"; return 1; fi   # unusual token: do not store it
  rm -f "$LOGIN_FAIL"
  # The account hash (Account-Id) is computed once, at sign-in, and stored next to the token.
  aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)
  ensure_dir "${CACHE%/*}"; printf '%s %s %s\n' "$token" "$uid" "$aid" > "$CACHE"
}

# The token must not end up in curl arguments (visible in `ps`), so the headers are given in a curl
# config (-K) from a file descriptor, like the password at sign-in. The token and the hash go inside quotes
# in that file, so they must use a safe character set (JWT: letters, digits, . _ - ~ + / =).
# api_get PATH: GET with the cached token; the result is in HTTP_CODE/HTTP_BODY.
api_get() {
  local token uid aid safe='^[A-Za-z0-9._~+/=-]+$'
  read -r token uid aid < "$CACHE"
  if [ -z "$aid" ]; then                    # a file in the old format (token and user id only): add the account hash once, so that
    aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)       # the next runs do not start shasum again
    if [[ $token =~ $safe && $uid =~ ^[A-Za-z0-9-]+$ && $aid =~ ^[0-9a-f]{64}$ ]]; then
      { printf '%s %s %s\n' "$token" "$uid" "$aid" > "$CACHE.tmp.$$" && mv "$CACHE.tmp.$$" "$CACHE"; } 2>/dev/null || rm -f "$CACHE.tmp.$$"
    fi
  fi
  if ! [[ $token =~ $safe && $aid =~ ^[0-9a-f]{64}$ ]]; then HTTP_CODE=401; HTTP_BODY=""; return 1; fi   # damaged file => sign in again
  http -K <(printf 'header = "Authorization: Bearer %s"\nheader = "Account-Id: %s"\n' "$token" "$aid") "$API$1"
}

# fetch: the connections list; if a newer client version is demanded it repeats the request with it.
fetch() {
  api_get /llu/connections
  if learn_version; then api_get /llu/connections; fi
}

# derive_reason: the reason for a missing reading, based on the last server reply.
derive_reason() {
  case $HTTP_CODE in
    000) echo network ;;
    429) echo ratelimit ;;
    5??) echo server ;;
    200) jq -e '.data | type == "array" and length == 0' >/dev/null 2>&1 <<<"$HTTP_BODY" && echo noconn || echo unknown ;;
    *)   echo unknown ;;
  esac
}

# err_line TEXT: an error line of the menu in red; when the reason comes from an exchange with the server that was recorded,
# clicking it shows the server's reply (--show-error).
err_line() {
  case $reason in
    rejected|terms|network|ratelimit|server|noconn|unknown)
      if [ -r "$LASTERR" ] && [[ $SELF == /* ]] && safe_path "$SELF"; then
        echo "$1 | color=red shell=$SELF param1=--show-error terminal=false"; return 0
      fi ;;
  esac
  echo "$1 | color=red"
}

# reason_text: a readable description of the reason (in the user's language), with the time to the next attempt.
reason_text() {
  local t=""
  case $reason in
    nopass)    t=$T_ERR_NOPASS ;;
    rejected)  t=$(tr_ "$T_ERR_REJECTED" "c=$LOGIN_CODE") ;;
    terms)     t=$T_ERR_TERMS ;;
    network)   t=$T_ERR_NETWORK ;;
    ratelimit) t=$T_ERR_RATELIMIT ;;
    server)    t=$(tr_ "$T_ERR_SERVER" "c=$HTTP_CODE") ;;
    noconn)    t=$T_ERR_NOCONN ;;
    *)         t=$(tr_ "$T_ERR_UNKNOWN" "c=$HTTP_CODE") ;;
  esac
  [ -n "${BACKOFF_LEFT:-}" ] && t="$t $(tr_ "$T_ERR_RETRY" "n=$BACKOFF_LEFT")"
  printf '%s' "$t"
}

# extract_m: takes patientId (pid), the sensor data and the newest reading (m, compact JSON) from /llu/connections.
# An account may follow several people: LLU_PATIENT (a number, or a part of "first last" name) picks one, otherwise the
# first connection is used. A selection that matches nothing (or several people) is never replaced by another person's
# data: patient_err is set and no reading is returned. patient_n / patient_i / patient_name describe the choice.
extract_m() {
  pid=""; sens_a=""; sens_w=""; acc_tlow=""; acc_thigh=""; m=""; patient_n=0; patient_i=0; patient_name=""; patient_list=""; patient_err=""
  { IFS= read -r pid; IFS= read -r sens_a; IFS= read -r sens_w; IFS= read -r acc_tlow; IFS= read -r acc_thigh
    IFS= read -r patient_n; IFS= read -r patient_i; IFS= read -r patient_name; IFS= read -r patient_list
    IFS= read -r m; } < <(sel="$LLU_PATIENT" jq -r '
      (if (.data | type) == "array" then .data else [] end) as $d | ($d | length) as $n | (env.sel // "") as $sel
      | (if $sel == "" then (if $n > 0 then [0] else [] end)
         elif ($sel | test("^[0-9]{1,3}$")) then (($sel | tonumber) - 1) as $i | (if $i >= 0 and $i < $n then [$i] else [] end)
         else [range(0; $n) | select((($d[.].firstName // "") + " " + ($d[.].lastName // "")) | ascii_downcase | contains($sel | ascii_downcase))]
         end) as $hit
      | (if ($hit | length) == 1 then $hit[0] else null end) as $i
      | ($d[$i // 0] // {}) as $c
      | (if $i == null then "" else ($c.patientId // "") end), (if $i == null then "" else ($c.sensor.a // "") end),
        (if $i == null then "" else ($c.sensor.w // "") end), (if $i == null then "" else ($c.targetLow // "") end),
        (if $i == null then "" else ($c.targetHigh // "") end), $n, (if $i == null then 0 else $i + 1 end),
        (if $i == null then "" else (($c.firstName // "") + " " + ($c.lastName // "")) end),
        ([range(0; $n) | "\(. + 1) \(($d[.].firstName // "") + " " + ($d[.].lastName // ""))"] | join("; ")),
        (if $i == null then empty else ($c.glucoseMeasurement // empty | tojson) end)' <<<"$data" 2>/dev/null)
  [[ $patient_n =~ ^[0-9]{1,4}$ ]] || patient_n=0
  [[ $patient_i =~ ^[0-9]{1,4}$ ]] || patient_i=0
  patient_name=${patient_name//|/ }; patient_name=${patient_name//[[:cntrl:]]/}; patient_name=${patient_name:0:40}   # untrusted text for the menu
  patient_name=${patient_name#"${patient_name%%[![:space:]]*}"}; patient_name=${patient_name%"${patient_name##*[![:space:]]}"}
  patient_list=${patient_list//|/ }; patient_list=${patient_list//[[:cntrl:]]/}; patient_list=${patient_list:0:200}
  if [ -n "$LLU_PATIENT" ] && (( patient_n >= 1 && patient_i == 0 )); then patient_err=1; fi
}

# save_targets: remembers the app's target range (mg/dL) for the next runs (see the threshold defaults above).
save_targets() {
  [[ $acc_tlow =~ ^[0-9]{2,3}$ && $acc_thigh =~ ^[0-9]{2,3}$ ]] || return 0
  (( acc_tlow >= 40 && acc_thigh <= 400 && acc_tlow < acc_thigh )) || return 0
  [ "$acc_tlow $acc_thigh" = "${t_lo:-} ${t_hi:-}" ] && return 0
  ensure_dir "${TARGETS_FILE%/*}"; echo "$acc_tlow $acc_thigh" > "$TARGETS_FILE" 2>/dev/null
}

# Age of the measurement in minutes (the sensor sends a reading about every minute; above the threshold the data is stale).
# FactoryTimestamp ("MM/DD/YYYY H:MM:SS AM|PM", UTC) is parsed by hand, without `date`: this does not depend on
# the macOS region settings and it saves a process. Result: epoch (or empty for a bad format).
parse_fts() {
  local re='^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4}) ([0-9]{1,2}):([0-9]{2}):([0-9]{2}) (AM|PM)$'
  local mo d y h mi sec era yoe doy doe
  [[ $1 =~ $re ]] || return 1
  mo=$((10#${BASH_REMATCH[1]})); d=$((10#${BASH_REMATCH[2]})); y=${BASH_REMATCH[3]}
  h=$((10#${BASH_REMATCH[4]})); mi=$((10#${BASH_REMATCH[5]})); sec=$((10#${BASH_REMATCH[6]}))
  (( mo >= 1 && mo <= 12 && d >= 1 && d <= 31 && h >= 1 && h <= 12 && mi < 60 && sec < 61 )) || return 1
  h=$(( h % 12 )); [ "${BASH_REMATCH[7]}" = PM ] && h=$(( h + 12 ))
  # days since 1970-01-01 (the "days from civil" algorithm)
  (( mo <= 2 )) && y=$(( y - 1 ))
  era=$(( y / 400 )); yoe=$(( y - era * 400 ))
  doy=$(( (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1 ))
  doe=$(( yoe * 365 + yoe / 4 - yoe / 100 + doy ))
  epoch=$(( (era * 146097 + doe - 719468) * 86400 + h * 3600 + mi * 60 + sec ))
}
# --- Data ---
# Data: the log of the readings (one CSV per day) and the filling of gaps from the server history.

# Default: $BASE/log (outside the plugin folder).
# init_log_dir: LOG_DIR is empty while logging is off, otherwise the configured folder or the default.
init_log_dir() {
  (( LOG_ENABLED )) || LOG_DIR=""
  [ -z "$LOG_DIR" ] && (( LOG_ENABLED )) && LOG_DIR="$BASE/log"
  return 0
}

# Appends a reading to dd-mm-yyyy.log (CSV, one file per day): date, time (local time of the measurement),
# value in mg/dL, the trend code (the API's TrendArrow: 1 = falling fast ... 3 = steady ... 5 = rising fast;
# empty when unknown, e.g. for points filled in from the server history) and the UTC epoch of the measurement.
# The local date and time are for humans; the epoch identifies the reading unambiguously, which matters when the
# clocks go back (the same local hour happens twice) or the time zone changes. The same reading is never written
# twice (the epoch of the last write is remembered). The time fields (d_iso, t_hm, d_file) are set by the main
# flow with a single `date` call.
LOG_STATE="$CACHE_DIR/logged"

LOG_HEADER="date,time,value_mg_dl,trend,epoch"

# log_prepare FILE: makes sure FILE starts with the current header. A file from before the trend column (header
# "date,time,value_mg_dl") or from before the epoch column (".../trend") is upgraded once; the old rows get empty
# fields, and every consumer falls back to date and time for rows without an epoch.
log_prepare() {
  local first="" pad=""
  if [ -s "$1" ]; then
    read -r first < "$1"
    case $first in
      "date,time,value_mg_dl")       pad=",," ;;
      "date,time,value_mg_dl,trend") pad="," ;;
    esac
    if [ -n "$pad" ]; then
      if awk -v h="$LOG_HEADER" -v pad="$pad" 'NR == 1 { print h; next } { print $0 pad }' "$1" > "$1.tmp.$$" 2>/dev/null; then
        mv "$1.tmp.$$" "$1" 2>/dev/null || rm -f "$1.tmp.$$"
      else rm -f "$1.tmp.$$"; fi
    fi
  else
    echo "$LOG_HEADER" > "$1"
  fi
}

log_reading() {
  local epoch=$1 value=$2 file="$LOG_DIR/$d_file.log" prev="" tcode=""
  [ -n "$LOG_DIR" ] && [ -n "$d_file" ] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  [ "$prev" = "$epoch" ] && return 0
  ensure_dir "$LOG_DIR" || return 0
  # Parallel runs (a manual refresh landing on the scheduled one) all see the same "not logged yet" state, so
  # the claim on a reading is an atomic file creation: the run that creates cache/logged.<epoch> writes the
  # row, the others skip it. (noclobber makes `>` fail when the file exists; no external process is needed.)
  ( set -C; : > "$CACHE_DIR/logged.$epoch" ) 2>/dev/null || return 0
  [[ $prev =~ ^[0-9]+$ ]] && rm -f "$CACHE_DIR/logged.$prev"    # claims of older readings are not needed any more
  (( trend >= 1 && trend <= 5 )) && tcode=$trend
  {
    log_prepare "$file"
    echo "$d_iso,$t_hm,$value,$tcode,$epoch" >> "$file" && echo "$epoch" > "$LOG_STATE"
  } 2>/dev/null
  return 0
}

# backfill_log CUR: fills the log with points from the server history (graph, about 12 h every 15 min) when
# at least LOG_BACKFILL_MIN minutes have passed since the last write (e.g. the Mac was off). Without a last-write marker
# it does so only when the log directory has no files yet (first run).
# Points go to the daily files in time order. jq computes local time (strflocaltime).
bf_re='^([0-9]{9,11})\|([0-9]{4}-[0-9]{2}-[0-9]{2})\|([0-9]{2}:[0-9]{2})\|([0-9]{2}-[0-9]{2}-[0-9]{4})\|([0-9]{1,4})$'

backfill_log() {
  local cur=$1 prev="" line f
  [ -n "$LOG_DIR" ] && (( LOG_BACKFILL_MIN > 0 )) && [[ ${pid:-} =~ ^[A-Za-z0-9-]{8,64}$ ]] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  if [[ $prev =~ ^[0-9]+$ ]]; then
    (( cur - prev >= LOG_BACKFILL_MIN * 60 )) || return 0
  else
    prev=0
    compgen -G "$LOG_DIR/*.log" >/dev/null && return 0
  fi
  api_get "/llu/connections/$pid/graph" && [ "$HTTP_CODE" = 200 ] || return 0
  ensure_dir "$LOG_DIR" || return 0
  while IFS= read -r line; do
    [[ $line =~ $bf_re ]] || continue
    f="$LOG_DIR/${BASH_REMATCH[4]}.log"
    {
      log_prepare "$f"
      echo "${BASH_REMATCH[2]},${BASH_REMATCH[3]},${BASH_REMATCH[5]},,${BASH_REMATCH[1]}" >> "$f"
    } 2>/dev/null
  done < <(LC_ALL=C jq -r --argjson prev "$prev" --argjson cur "$cur" '
      [ .data.graphData[]? | select(.ValueInMgPerDl | type == "number")
        | (try (.FactoryTimestamp | strptime("%m/%d/%Y %I:%M:%S %p") | mktime) catch null) as $e
        | select($e != null and $e > $prev and $e < $cur - 30)
        | {e: $e, v: (.ValueInMgPerDl | floor)} ]
      | sort_by(.e)[]
      | [.e, (.e | strflocaltime("%Y-%m-%d")), (.e | strflocaltime("%H:%M")), (.e | strflocaltime("%d-%m-%Y")), .v]
      | join("|")' <<<"$HTTP_BODY" 2>/dev/null)
}
# --- Data ---
# Data: what is computed from the readings: the change since the last one, the last 24 hours, the GMI and the numbers of the sensor.

# update_delta: change relative to the previous (different) reading. The file cache/delta holds
# "epoch value previous_epoch previous_value", so the previous value is not lost when
# the same reading is seen on several consecutive refreshes. The change is shown if the gap is 1-30 min.
DELTA_FILE="$CACHE_DIR/delta"

update_delta() {
  local ce="" cv="" pe="" pv="" dmg abs n sign dtxt t
  [ -r "$DELTA_FILE" ] && read -r ce cv pe pv < "$DELTA_FILE"
  if [ "$ce" != "$epoch" ]; then
    [ -n "$offline" ] && return 0            # offline mode: the stored state belongs to a different reading
    pe=$ce; pv=$cv
    ensure_dir "${DELTA_FILE%/*}"; echo "$epoch $val $pe $pv" > "$DELTA_FILE" 2>/dev/null
  fi
  [[ $pe =~ ^[0-9]+$ && $pv =~ ^[0-9]+$ ]] || return 0
  n=$(( (epoch - pe) / 60 ))
  (( n >= 1 && n <= 30 )) || return 0
  dmg=$(( val - pv )); abs=$dmg; (( abs < 0 )) && abs=$(( -abs ))
  sign=""; (( dmg > 0 )) && sign="+"; (( dmg < 0 )) && sign="-"
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    t=$(( (abs * 10000 + 9009) / 18018 )); dtxt="$(( t / 10 )).$(( t % 10 ))"
    (( t == 0 )) && sign=""
  else dtxt=$abs; fi
  delta_txt=$(tr_ "$T_DELTA" "d=$sign$dtxt" "u=$UNIT_TXT" "n=$n")
}

# compute_stats [today]: statistics from the log for the last 24 h (with "today": since midnight, from the file of today only) (today's and yesterday's file): count, min, max, mean,
# share of readings below/in/above the range, variability (SD and CV), the low episodes (count, total minutes,
# lowest value), the number of hours with data and an hourly text chart (fixed scale 40-300 mg/dL, "·" = no
# data in that hour). One `date` and one `awk`. A low episode is a run of readings below the lower threshold
# with gaps of at most 20 minutes.
compute_stats() {
  local y t24 f1 f2 out since=$(( NOW - 86400 )) hh mm ss
  s_n=""
  [ -n "$LOG_DIR" ] && (( STATS_ENABLED )) && [ -n "$d_file" ] || return 1
  IFS='|' read -r y t24 <<<"$(date -r $(( NOW - 86400 )) '+%d-%m-%Y|%Y-%m-%d %H:%M' 2>/dev/null)"
  [ -n "$t24" ] || return 1
  f1="$LOG_DIR/$y.log"; f2="$LOG_DIR/$d_file.log"
  if [ "${1:-}" = today ]; then                         # from midnight: only the file of today
    IFS='|' read -r t24 hh mm ss <<<"$(date -r "$NOW" '+%Y-%m-%d 00:00|%H|%M|%S' 2>/dev/null)"
    [ -n "$t24" ] || return 1
    since=$(( NOW - 10#$hh * 3600 - 10#$mm * 60 - 10#$ss )); f1=$f2; f2=/dev/null
  fi
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$y" != "$d_file" ] || f2=/dev/null
  out=$(LC_ALL=C awk -F, -v thr="$t24" -v thre="$since" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
    function dn(y, m, d,   era, yoe, doy) {
      if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400
      doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
      return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    }
    BEGIN { c[0]="▁"; c[1]="▂"; c[2]="▃"; c[3]="▄"; c[4]="▅"; c[5]="▆"; c[6]="▇"; c[7]="█" }
    $1 == "date" { next }
    { key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0       # epoch when the row has one
      id = (ep ? "e" ep : "k" key); if (id == lastkey) next; lastkey = id           # drop duplicate rows
      if (ep ? ep < thre : key < thr) next
      v = $3 + 0; if (v <= 0) next
      n++; sum += v; sumsq += v * v; if (min == "" || v < min) min = v; if (v > max) max = v
      if (v < lo) b++; else if (v > hi) a++
      split($1, D, "-"); split($2, T, ":")
      day = dn(D[1] + 0, D[2] + 0, D[3] + 0); h = day * 24 + T[1]; tm = day * 1440 + T[1] * 60 + T[2]
      bs[h] += v; bc[h]++
      if (first == "" || h < first) first = h; if (h > last) last = h
      if (v < lo) {
        if (inep && tm - eplast > 20) { epmin += eplast - epstart + 1; inep = 0 }
        if (!inep) { epn++; epstart = tm; inep = 1 }
        eplast = tm; if (eplow == "" || v < eplow) eplow = v
      } else if (inep) { epmin += eplast - epstart + 1; inep = 0 } }
    END {
      if (n < 2) exit
      if (inep) epmin += eplast - epstart + 1
      mean = sum / n; var = sumsq / n - mean * mean; if (var < 0) var = 0; sd = sqrt(var)
      for (h = first; h <= last; h++) if (bc[h] > 0) hrs++
      for (h = first; h <= last; h += 2) {                               # the chart: one character per two clock hours (half as wide as one per hour)
        cc = bc[h] + bc[h + 1]
        if (cc > 0) { l = int(((bs[h] + bs[h + 1]) / cc - 40) / 260 * 8); if (l < 0) l = 0; if (l > 7) l = 7; sp = sp c[l] }
        else sp = sp "·"
      }
      pb = int(b * 100 / n + 0.5); pa = int(a * 100 / n + 0.5); pr = 100 - pb - pa; if (pr < 0) pr = 0
      printf "%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%s\n", n, min, max, mean + 0.5, pb, pr, pa, sd + 0.5, \
             (mean > 0 ? 100 * sd / mean + 0.5 : 0), epn + 0, epmin + 0, (eplow == "" ? 0 : eplow), hrs, sp
    }' "$f1" "$f2" 2>/dev/null)
  IFS='|' read -r s_n s_min s_max s_avg s_below s_in s_above s_sd s_cv s_epn s_epmin s_eplow s_hrs s_spark <<<"$out"
  [[ $s_n$s_min$s_max$s_avg$s_below$s_in$s_above$s_sd$s_cv$s_epn$s_epmin$s_eplow$s_hrs =~ ^[0-9]+$ ]] && (( s_n >= 2 ))
}

# GMI (%) = 3.31 + 0.02392 * mean glucose (mg/dL) (Bergenstal et al., 2018). Computed from the log for the
# 14/30/90-day windows as the mean of hourly means (each hour counts once, so the density of entries, e.g.
# the 15-minute points from gap filling, does not distort the result). Coverage = hours with data / all hours of the window.
# A value is shown as reliable at coverage >= 70% (the CGM consensus recommendation). It is an estimate, not a
# lab result. The result is cached in cache/gmi and recomputed at most once an hour, in a background job so that it
# never delays a refresh (see gmi_refresh).
GMI_FILE="$CACHE_DIR/gmi"

GMI_MIN_COVERAGE=70

gmi_compute() {
  local d t files=() f ts="" tes=""
  for d in 14 30 90; do
    t=$(date -r $(( NOW - d * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || return 1
    ts="$ts${ts:+,}$t"; tes="$tes${tes:+,}$(( NOW - d * 86400 ))"
  done
  while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -92 2>/dev/null)
  {
    echo "$NOW"
    (( ${#files[@]} )) && LC_ALL=C awk -F, -v thr="$ts" -v thre="$tes" '
      function dn(y, m, d,   era, yoe, doy) {
        if (m <= 2) y--
        era = int(y / 400); yoe = y - era * 400
        doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
        return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      }
      BEGIN { split(thr, TT, ","); split(thre, TE, ","); DD[1] = 14; DD[2] = 30; DD[3] = 90 }
      $1 == "date" { next }
      { key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0; v = $3 + 0; if (v <= 0) next
        split($1, D, "-"); split($2, T, ":")
        h = dn(D[1] + 0, D[2] + 0, D[3] + 0) * 24 + T[1]
        for (w = 1; w <= 3; w++) if (ep ? ep >= TE[w] : key >= TT[w]) {
          s[w, h] += v; c[w, h]++
          if (!((w, h) in seen)) { seen[w, h] = 1; hrs[w]++ } } }
      END {
        for (k in s) { split(k, P, SUBSEP); tot[P[1]] += s[k] / c[k] }
        for (w = 1; w <= 3; w++) {
          if (hrs[w] == 0) continue
          mean = tot[w] / hrs[w]; cov = 100 * hrs[w] / (DD[w] * 24); if (cov > 100) cov = 100
          printf "%d|%d|%.1f|%d\n", DD[w], mean + 0.5, 3.31 + 0.02392 * mean, cov + 0.5
        }
      }' "${files[@]}" 2>/dev/null
  } > "$GMI_FILE.tmp.$$" 2>/dev/null
  mv "$GMI_FILE.tmp.$$" "$GMI_FILE" 2>/dev/null || rm -f "$GMI_FILE.tmp.$$"
}

# gmi_refresh: when the cached result is older than an hour, recompute it in a BACKGROUND job (with a lock, so only one
# runs), and keep showing the previous result meanwhile. With a long log history the computation takes a couple of
# seconds, which must never delay the menu bar. The very first run has nothing to show yet ("calculating...").
gmi_refresh() {
  local last lock="$GMI_FILE.lock"
  state_load "$GMI_FILE" last && (( NOW - last < 3600 )) && return 0
  ensure_dir "${GMI_FILE%/*}"
  if ! ( set -C; : > "$lock" ) 2>/dev/null; then
    [ -n "$(find "$lock" -mmin +5 2>/dev/null)" ] && rm -f "$lock"       # a job that died: forget its lock
    return 0
  fi
  ( gmi_compute; rm -f "$lock" ) </dev/null >/dev/null 2>&1 &
  return 0
}

# The API reports the sensor activation time (sensor.a, epoch seconds) and the warm-up length in minutes
# (sensor.w). The wear time is not reported, so it comes from SENSOR_DAYS (14 by default). The values are
# cached in cache/sensor so that the line is also shown while offline.
SENSOR_FILE="$CACHE_DIR/sensor"

# record_sensor_event ACTIVATION_EPOCH: a sensor was noticed; remembers it in events.csv next to the logs
# (epoch,date,time,event), so reports can show where sensor changes (and their warm-up gaps) fall. The time is the
# sensor's own activation time reported by the API, not the moment we noticed it. Succeeds when the event is in the
# file (written now or already there); fails when logging is off or the file cannot be written, so the caller tries again.
record_sensor_event() {
  local f="$LOG_DIR/events.csv" d
  [ -n "$LOG_DIR" ] || return 1
  ensure_dir "$LOG_DIR" || return 1
  [ -f "$f" ] && grep -q "^$1," "$f" 2>/dev/null && return 0              # already recorded
  d=$(date -r "$1" '+%Y-%m-%d,%H:%M' 2>/dev/null) || return 1
  { [ -s "$f" ] || echo "epoch,date,time,event" > "$f"; echo "$1,$d,sensor_start" >> "$f"; } 2>/dev/null
}

# sensor_load sets s_a / s_w (activation epoch, warm-up minutes) from the reply, or from cache/sensor when offline.
# cache/sensor holds "activation warm-up recorded": the third field is 1 once the sensor's start is in events.csv. The
# recording is retried on every refresh until it succeeds, so a sensor that was already active before events existed
# (an upgrade), or one noticed while logging was off, is still recorded as soon as it can be.
sensor_load() {
  local fa="" fw="" fr="" rec=0
  [ -r "$SENSOR_FILE" ] && read -r fa fw fr < "$SENSOR_FILE"
  if [ -z "$offline" ] && [[ $sens_a =~ ^[0-9]{9,11}$ ]]; then
    s_a=$sens_a; s_w=$sens_w
    [[ $s_w =~ ^[0-9]{1,3}$ ]] || s_w=0
    [ "$fa" = "$s_a" ] && [ "$fr" = 1 ] && rec=1
    (( rec )) || { record_sensor_event "$s_a" && rec=1; }
    if [ "$fa $fw $fr" != "$s_a $s_w $rec" ]; then
      ensure_dir "${SENSOR_FILE%/*}"; echo "$s_a $s_w $rec" > "$SENSOR_FILE" 2>/dev/null
    fi
  else s_a=$fa; s_w=$fw; fi
}

# fmt_span SECONDS: human-readable span ("3 d 4 h", "5 h 10 min", "12 min") in the user's language.
fmt_span() {
  local sec=$1 d h m
  d=$(( sec / 86400 )); h=$(( (sec % 86400) / 3600 )); m=$(( (sec % 3600) / 60 ))
  if (( d > 0 )); then tr_ "$T_SPAN_DH" "d=$d" "h=$h"
  elif (( h > 0 )); then tr_ "$T_SPAN_HM" "h=$h" "m=$m"
  else tr_ "$T_SPAN_M" "m=$m"; fi
}

# compute_sensor_stats: the readings of the log since the sensor was activated (s_a): sets ss_n ss_avg ss_cv ss_in ss_below ss_above (the shares in per
# cent, below and above the day limits). Fails when there is no log or fewer than 30 readings. Rows without an epoch are skipped.
compute_sensor_stats() {
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 1
  local days=$(( (NOW - s_a) / 86400 + 2 )) out
  (( days > 20 )) && days=20
  out=$(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -"$days" -print0 2>/dev/null | xargs -0 cat 2>/dev/null |
    LC_ALL=C awk -F, -v s="$s_a" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
      $5 ~ /^[0-9]+$/ && length($5) >= 9 && $5 + 0 >= s && !($5 in seen) { seen[$5] = 1; v = $3 + 0; if (v <= 0) next
        n++; sum += v; sq += v * v; if (v < lo) b++; else if (v > hi) a++ }
      END { if (n < 30) exit; m = sum / n; var = sq / n - m * m; if (var < 0) var = 0
        pb = int(b * 100 / n + 0.5); pa = int(a * 100 / n + 0.5); pr = 100 - pb - pa; if (pr < 0) pr = 0
        printf "%d|%d|%d|%d|%d|%d\n", n, m + 0.5, (m > 0 ? 100 * sqrt(var) / m + 0.5 : 0), pr, pb, pa }')
  IFS='|' read -r ss_n ss_avg ss_cv ss_in ss_below ss_above <<<"$out"
  [[ $ss_n$ss_avg$ss_cv$ss_in$ss_below$ss_above =~ ^[0-9]+$ ]]
}
# --- Data ---
# Shortcuts: the fresh reading as a file for other programs and, when a name is given, as the input of a macOS Shortcut
# (which can log it in Apple Health, switch a light, speak it ...).

LATEST_FILE="$BASE/latest.json"

# export_latest: with SHORTCUT_ON, once for every fresh reading: writes latest.json (the value in mg/dL and in the user's unit, the trend, the time) and,
# when SHORTCUT_NAME is set, runs that Shortcut with the file as its input (`shortcuts run NAME --input-path FILE`) in the background, so the
# refresh does not wait for it. The name is validated when the settings are read (no leading dash, no control characters) and passed as one argument.
# cache/shortcut holds the last reading handed over; the Shortcut is run once more only for a newer one.
export_latest() {
  (( SHORTCUT_ON )) && [ -n "${epoch:-}" ] || return 0
  local last iso names tn
  state_load "$CACHE_DIR/shortcut" last
  (( epoch > last )) || return 0
  names=(unknown falling_fast falling stable rising rising_fast)
  tn=${names[trend]:-unknown}
  iso=$(date -r "$epoch" '+%Y-%m-%dT%H:%M:%S%z')
  ensure_dir "$BASE" || return 0
  if ! { printf '{"mg_dl":%d,"value":"%s","unit":"%s","trend":"%s","arrow":"%s","time":"%s","epoch":%d}\n' \
           "$val" "$vtxt" "$UNIT_TXT" "$tn" "$arrow" "$iso" "$epoch" > "$LATEST_FILE.tmp.$$" \
         && mv "$LATEST_FILE.tmp.$$" "$LATEST_FILE"; } 2>/dev/null; then
    rm -f "$LATEST_FILE.tmp.$$"; return 0
  fi
  state_save "$CACHE_DIR/shortcut" "$epoch"
  if [ -n "$SHORTCUT_NAME" ] && command -v shortcuts >/dev/null 2>&1; then
    ( shortcuts run "$SHORTCUT_NAME" --input-path "$LATEST_FILE" ) </dev/null >/dev/null 2>&1 &
  fi
  return 0
}
# --- Data ---
# Update check: with UPDATE_CHECK_ON (off by default) the plugin asks GitHub once a day which release is the newest, so the menu can say that there is one. The only request
# is a plain GET of the public release page of the project: no e-mail address, no token, nothing about you.

UPDATE_URL="https://api.github.com/repos/gdanecki/cgm-librelinkup-swiftbar/releases/latest"
UPDATE_FILE="$CACHE_DIR/update"            # the newest version that was seen, e.g. 1.38.0

# update_fetch: asks GitHub and, when the answer is a version number, writes it to cache/update (in the background, see auto_update_check).
update_fetch() {
  local body tag
  body=$(curl -sS --max-time 15 -A "cgm-librelinkup-swiftbar" -H "Accept: application/vnd.github+json" "$UPDATE_URL" 2>/dev/null) || return 1
  tag=$(jq -r '.tag_name // empty' <<<"$body" 2>/dev/null)
  tag=${tag#v}
  [[ $tag =~ $ver_re ]] || return 1
  ensure_dir "${UPDATE_FILE%/*}" || return 1
  if ! { printf '%s\n' "$tag" > "$UPDATE_FILE.tmp.$$" && mv "$UPDATE_FILE.tmp.$$" "$UPDATE_FILE"; } 2>/dev/null; then rm -f "$UPDATE_FILE.tmp.$$"; return 1; fi
}

# auto_update_check: once a day (cache/update.check holds the time), a background job asks; the refresh does not wait for the answer.
auto_update_check() {
  (( UPDATE_CHECK_ON )) || return 0
  local f="$CACHE_DIR/update.check" last=0
  state_load "$f" last
  (( NOW - last >= 86400 )) || return 0
  state_save "$f" "$NOW"
  ( update_fetch ) </dev/null >/dev/null 2>&1 &
  return 0
}

# update_newer: prints the newest version when it is newer than this one (nothing otherwise, and nothing while the check is off).
update_newer() {
  local v=""
  (( UPDATE_CHECK_ON )) && [ -r "$UPDATE_FILE" ] || return 0
  read -r v < "$UPDATE_FILE"
  [[ $v =~ $ver_re ]] && ver_gt "$v" "$VERSION" && printf '%s' "$v"
  return 0
}
# --- Alerts ---
# Alerts: the state of one alert, the snooze, the quiet hours, the night limits and every kind of alert.

ALERT_STATE="$CACHE_DIR/alert"            # + suffix .low / .high / .nodata

# alert_due KIND: succeeds when ALERT_REPEAT_MIN has passed since the last alert of this kind; records the time.
# Two runs may pass the first check at the same moment, so the winner takes a short-lived lock file (atomic
# creation with noclobber) and re-reads the time under it; the other run then finds a fresh timestamp and stays
# quiet. A lock left behind by a crashed run is removed once it is older than a minute.
alert_last() { local last; state_load "$1" last; ALERT_LAST=$last; }

alert_due() {
  local f="$ALERT_STATE.$1" lock="$ALERT_STATE.$1.lock" rep=${2:-$ALERT_REPEAT_MIN}     # the repeat interval (minutes) may be given by the caller
  alert_last "$f"
  (( NOW - ALERT_LAST >= rep * 60 )) || return 1
  ensure_dir "${f%/*}"
  if ! ( set -C; : > "$lock" ) 2>/dev/null; then
    [ -n "$(find "$lock" -mmin +1 2>/dev/null)" ] && rm -f "$lock"      # stale lock from a crashed run
    return 1
  fi
  alert_last "$f"
  if (( NOW - ALERT_LAST >= rep * 60 )); then echo "$NOW" > "$f" 2>/dev/null; rm -f "$lock"; return 0; fi
  rm -f "$lock"; return 1
}

# Removes the state file only if it exists (so rm is not spawned on every refresh).
alert_clear() { local f="$ALERT_STATE.$1"; [ -e "$f" ] && rm -f "$f"; return 0; }

# alert_sound KIND: sets ALERT_SND (the sound) and ALERT_SND_TIMES for the kind of alert: a reading below URGENT_LOW has its own sound and is played three times.
alert_sound() {
  ALERT_SND_TIMES=1
  case $1 in
    low) if (( ${val:-999} < URGENT_LOW )); then ALERT_SND=$ALERT_SOUND_URGENT; ALERT_SND_TIMES=3; else ALERT_SND=$ALERT_SOUND_LOW; fi ;;
    predict|postmeal|ratefall) ALERT_SND=$ALERT_SOUND_LOW ;;
    high|predicthigh|highlong|riserate) ALERT_SND=$ALERT_SOUND_HIGH ;;
    *) ALERT_SND=$ALERT_SOUND ;;
  esac
}

# play_sound NAME [TIMES]: plays a system sound one after the other (nothing for "none"); the name was checked against ALERT_SOUNDS.
play_sound() {
  local i
  [ "$1" = none ] && return 0
  for (( i = 0; i < ${2:-1}; i++ )); do afplay "/System/Library/Sounds/$1.aiff"; done
}

# show_alert KIND TITLE MESSAGE: an alert window (osascript) or, when it cannot be shown (macOS permission
# missing, AppleScript error), a plain system notification. If neither works we delete the alert's timestamp
# so that the next refresh tries again instead of waiting ALERT_REPEAT_MIN minutes in silence.
# Texts are passed as osascript arguments (never pasted into AppleScript code). Everything runs in the background
# without inheriting the output, so SwiftBar does not wait for the window to be closed.
show_alert() {
  local kind=$1 title=$2 msg=$3
  alert_sound "$kind"
  ( play_sound "$ALERT_SND" "$ALERT_SND_TIMES" &
    osascript -e 'on run argv' \
              -e 'display alert (item 1 of argv) message (item 2 of argv) as critical giving up after 600' \
              -e 'end run' "$title" "$msg" \
    || osascript -e 'on run argv' \
                 -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name "Basso"' \
                 -e 'end run' "$title" "$msg" \
    || rm -f "$ALERT_STATE.$kind" ) </dev/null >/dev/null 2>&1 &
}

# Snooze: Tools -> "Snooze alerts" writes the end time (epoch) to cache/snooze. While it is in the future the
# low, high and no-data alerts are suppressed, EXCEPT a reading below URGENT_LOW (54 mg/dL), which always alerts:
# a snooze is meant for "I know, I am dealing with it", not for hiding an emergency. A snoozed alert is simply
# not evaluated, so it fires again right after the snooze ends if the condition still holds.
URGENT_LOW=54

SNOOZE_FILE="$CACHE_DIR/snooze"

load_snooze() { state_load "$SNOOZE_FILE" snooze_until; }

snoozed() { (( snooze_until > NOW )); }

# The plain low alert fires only after the threshold is crossed. This one looks at where the glucose is heading:
# it keeps the last ~30 minutes of fresh readings in cache/recent, fits a straight line through the last
# 10 minutes (least squares) and warns when that line reaches GLUCOSE_LOW within ALERT_PREDICT_MIN minutes.
# To avoid false alarms it needs ALL of: the sensor's own trend arrow says falling (down or down-right), at least 4
# readings spanning 4+ minutes, a fall of at least 1 mg/dL per minute (the Libre arrow boundary) and a clearly
# linear trend (r^2 >= 0.5). The cost is one `awk`, and only when the value is close enough to the threshold.
RECENT_FILE="$CACHE_DIR/recent"

# update_recent: appends the current fresh reading (epoch value) to cache/recent and drops entries older than 30 min.
update_recent() {
  local e v last_e=0 cutoff=$(( epoch - 1800 )) i start
  local -a keep=()
  if [ -r "$RECENT_FILE" ]; then
    while read -r e v; do
      [[ $e =~ ^[0-9]+$ && $v =~ ^[0-9]+$ ]] || continue
      (( e >= cutoff && e > last_e )) && { keep+=("$e $v"); last_e=$e; }
    done < "$RECENT_FILE"
  fi
  (( epoch > last_e )) || return 0                       # the same (or an older) reading again
  keep+=("$epoch $val")
  start=0; (( ${#keep[@]} > 40 )) && start=$(( ${#keep[@]} - 40 ))
  ensure_dir "${RECENT_FILE%/*}"
  { for (( i = start; i < ${#keep[@]}; i++ )); do echo "${keep[i]}"; done; } > "$RECENT_FILE" 2>/dev/null
}

# predict_eta TARGET DIR: prints the minutes until TARGET (mg/dL) is reached when the trend qualifies (see above), DIR is
# -1 for a fall towards a lower target and +1 for a rise towards a higher one; prints nothing otherwise.
predict_eta() {
  [ -r "$RECENT_FILE" ] || return 1
  LC_ALL=C awk -v now="$epoch" -v val="$val" -v target="$1" -v dir="$2" -v horizon="$ALERT_PREDICT_MIN" '
    { if ($1 + 0 >= now - 600) { n++; x[n] = ($1 - now) / 60; y[n] = $2 + 0 } }
    END {
      if (n < 4 || x[n] - x[1] < 4) exit
      for (i = 1; i <= n; i++) { sx += x[i]; sy += y[i]; sxx += x[i] * x[i]; syy += y[i] * y[i]; sxy += x[i] * y[i] }
      dx = n * sxx - sx * sx; dy = n * syy - sy * sy
      if (dx <= 0 || dy <= 0) exit
      slope = (n * sxy - sx * sy) / dx; r2 = (n * sxy - sx * sy) ^ 2 / (dx * dy)
      speed = dir * slope                                   # mg/dL per minute towards the target
      if (speed < 1.0 || r2 < 0.5) exit
      eta = (dir < 0 ? val - target : target - val) / speed
      if (eta >= horizon) exit
      printf "%d\n", (eta < 1 ? 1 : int(eta + 0.5))
    }' "$RECENT_FILE" 2>/dev/null
}

# check_predictive_alert: called for a fresh reading that is still above the low threshold.
check_predictive_alert() {
  local eta lo
  (( ALERT_LOW_ON && ALERT_PREDICT_MIN > 0 && val >= A_LOW )) || return 0
  (( trend == 1 || trend == 2 )) || return 0                           # the sensor says: falling
  (( val - A_LOW <= 5 * ALERT_PREDICT_MIN )) || return 0         # too far away even for a 5 mg/dL/min fall
  alert_quiet && return 0
  eta=$(predict_eta "$A_LOW" -1) && [ -n "$eta" ] || return 0
  alert_due predict || return 0
  fmt_into lo "$A_LOW"
  show_alert predict "$T_ALERT_PREDICT_TITLE" "$(tr_ "$T_ALERT_PREDICT_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "lo=$lo" "m=$eta")"
}

# check_predictive_high_alert: the mirror image, for a reading still below the high threshold that is rising towards it.
# Off unless the high alert is on (ALERT_HIGH_ON), like the plain high alert.
check_predictive_high_alert() {
  local eta hi
  (( ALERT_HIGH_ON && ALERT_PREDICT_MIN > 0 && val <= A_HIGH )) || return 0
  (( trend == 4 || trend == 5 )) || return 0                           # the sensor says: rising
  (( A_HIGH - val <= 5 * ALERT_PREDICT_MIN )) || return 0
  alert_quiet && return 0
  eta=$(predict_eta "$A_HIGH" 1) && [ -n "$eta" ] || return 0
  alert_due predicthigh || return 0
  fmt_into hi "$A_HIGH"
  show_alert predicthigh "$T_ALERT_PREDICT_HIGH_TITLE" "$(tr_ "$T_ALERT_PREDICT_HIGH_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "hi=$hi" "m=$eta")"
}

# A fall (or, with the high alert on, a rise) that is fast in itself, wherever the value is: ALERT_RATE mg/dL per minute or
# more (default 3; the Libre arrows start at 2). The slope is the same least-squares line as above over the last 10 minutes
# and needs the same quality (4+ readings spanning 4+ minutes, r^2 >= 0.5) plus the sensor's matching arrow. A fall is
# reported while the value is still above the low threshold (below it the low alert speaks), a rise while still below
# the high one. Follows the snooze; repeats every ALERT_REPEAT_MIN minutes while the change goes on.
# rate_slope: prints "TENTHS TEXT": the slope in tenths of mg/dL per minute (signed) and its text in the user's unit.
rate_slope() {
  [ -r "$RECENT_FILE" ] || return 1
  LC_ALL=C awk -v now="$epoch" -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" '
    { if ($1 + 0 >= now - 600) { n++; x[n] = ($1 - now) / 60; y[n] = $2 + 0 } }
    END {
      if (n < 4 || x[n] - x[1] < 4) exit
      for (i = 1; i <= n; i++) { sx += x[i]; sy += y[i]; sxx += x[i] * x[i]; syy += y[i] * y[i]; sxy += x[i] * y[i] }
      dx = n * sxx - sx * sx; dy = n * syy - sy * sy
      if (dx <= 0 || dy <= 0) exit
      slope = (n * sxy - sx * sy) / dx; r2 = (n * sxy - sx * sy) ^ 2 / (dx * dy)
      if (r2 < 0.5) exit
      a = (slope < 0 ? -slope : slope)
      printf "%d %s\n", (slope < 0 ? -1 : 1) * int(a * 10 + 0.5), (mmol ? sprintf("%.2f", a / 18.0182) : sprintf("%.1f", a))
    }' "$RECENT_FILE" 2>/dev/null
}

check_rate_alert() {
  local dir=0 tenths rtext
  (( ALERT_RATE_ON )) || return 0
  if (( ALERT_LOW_ON && val >= A_LOW && (trend == 1 || trend == 2) )); then dir=-1
  elif (( ALERT_HIGH_ON && val <= A_HIGH && (trend == 4 || trend == 5) )); then dir=1; fi
  (( dir != 0 )) || return 0
  alert_quiet && return 0
  read -r tenths rtext < <(rate_slope) || return 0
  [[ $tenths =~ ^-?[0-9]+$ ]] || return 0
  (( dir * tenths >= ALERT_RATE * 10 )) || return 0
  if (( dir < 0 )); then
    alert_due ratefall || return 0
    show_alert ratefall "$T_ALERT_RATE_FALL_TITLE" "$(tr_ "$T_ALERT_RATE_FALL_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "r=$rtext")"
  else
    alert_due riserate || return 0
    show_alert riserate "$T_ALERT_RATE_RISE_TITLE" "$(tr_ "$T_ALERT_RATE_RISE_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "r=$rtext")"
  fi
}

# "Glucose high for a long time": the glucose has been above GLUCOSE_HIGH for ALERT_HIGH_LONG_MIN minutes without a break (default 2 hours), which a
# single high reading, or the plain high alert, does not say. cache/highsince holds "since last": the time of the reading that started the streak and
# of the latest one. A streak goes on while the readings stay above the limit or within the hysteresis band below it, ends with a reading at or below
# GLUCOSE_HIGH - ALERT_HYST, and is broken by a gap of more than 30 minutes in the readings (an unknown stretch does not count as high). It does not
# need ALERT_HIGH_ON, follows the snooze, and repeats at the longer of ALERT_REPEAT_MIN and 60 minutes.
LONGHIGH_FILE="$CACHE_DIR/highsince"

check_long_high_alert() {
  local since=0 last=0 hi rep=$ALERT_REPEAT_MIN
  [ -n "${epoch:-}" ] || return 0
  if (( ALERT_HIGH_LONG_MIN <= 0 )); then [ -e "$LONGHIGH_FILE" ] && rm -f "$LONGHIGH_FILE"; return 0; fi
  state_load "$LONGHIGH_FILE" since last
  (( since > 0 && (epoch < last || epoch - last > 1800) )) && since=0                # a gap (or a clock going back) breaks the streak
  if (( val <= A_HIGH - ALERT_HYST )); then
    [ -e "$LONGHIGH_FILE" ] && rm -f "$LONGHIGH_FILE"; alert_clear highlong; return 0
  fi
  if (( val > A_HIGH )); then (( since > 0 )) || since=$epoch
  elif (( since == 0 )); then return 0                                               # inside the hysteresis band a streak can only go on
  fi
  state_save "$LONGHIGH_FILE" "$since" "$epoch"
  (( val > A_HIGH && epoch - since >= ALERT_HIGH_LONG_MIN * 60 )) || return 0
  alert_quiet && return 0
  (( rep < 60 )) && rep=60
  alert_due highlong "$rep" || return 0
  fmt_into hi "$A_HIGH"
  show_alert highlong "$T_ALERT_LONGHIGH_TITLE" "$(tr_ "$T_ALERT_LONGHIGH_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "hi=$hi" "t=$(fmt_span $(( epoch - since )))")"
}

# "The sensor does not change": the very same value in one new reading after another for ALERT_STUCK_MIN minutes (at least 20 readings), which a working
# sensor hardly ever does, and which is what a sensor that has stopped measuring (or an app that repeats its last value) looks like. cache/stuck holds
# "value since last count": the value, the time of the reading that began the run, of the latest one and the number of readings in it. A different value, a
# gap of more than 10 minutes between two readings or a clock going back begins a new run; the same reading seen again by the next refresh does not count.
# It follows the snooze and the quiet hours, and repeats every hour.
STUCK_FILE="$CACHE_DIR/stuck"

check_stuck_alert() {
  local v since last n
  [ -n "${epoch:-}" ] || return 0
  if (( ! ALERT_STUCK_ON )); then [ -e "$STUCK_FILE" ] && rm -f "$STUCK_FILE"; return 0; fi
  state_load "$STUCK_FILE" v since last n
  if [ "$v" = "$val" ] && (( epoch >= last && epoch - last <= 600 )); then
    (( epoch > last )) && n=$(( n + 1 ))
  else v=$val; since=$epoch; n=1; alert_clear stuck
  fi
  last=$epoch
  state_save "$STUCK_FILE" "$v" "$since" "$last" "$n"
  (( n >= 20 && epoch - since >= ALERT_STUCK_MIN * 60 )) || return 0
  alert_quiet && return 0
  alert_due stuck 60 || return 0
  show_alert stuck "$T_ALERT_STUCK_TITLE" "$(tr_ "$T_ALERT_STUCK_MSG" "v=$vtxt" "u=$UNIT_TXT" "t=$(fmt_span $(( epoch - since )))")"
}

# --- Fall after a meal ----------------------------------------------------------------------------------------
# "Falling fast after a meal": a note with a MEAL_WORDS word from the last 3 hours, and the glucose is ALERT_POSTMEAL_FALL or more below its highest reading of the
# last 30 minutes (cache/recent), while it is not low yet. When there are earlier meals with readings, the fall must also be at least 1.5 times the usual biggest
# 30 minute fall between 30 and 180 minutes after them (the median of up to 30 days of meals, 3 meals at least); with none it is the limit alone. It follows the
# snooze and the quiet hours and repeats at most once an hour.

# postmeal_usual_fall MEAL_EPOCH: prints the median, in mg/dL, of the biggest fall within 30 minutes that the glucose made between 30 and 180 minutes after each
# earlier meal note of the last 30 days (not this one); nothing when fewer than 3 of the meals have readings.
postmeal_usual_fall() {
  local meals="" ep txt
  while IFS=, read -r ep _ _ txt; do
    [[ $ep =~ ^[0-9]{9,11}$ ]] && (( ep < $1 - 3600 && ep > NOW - 30 * 86400 )) && is_meal_note "$txt" && meals="$meals$ep "
  done < <(tail -n 300 "$LOG_DIR/notes.csv" 2>/dev/null)
  [ -n "$meals" ] || return 0
  find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -32 -print0 2>/dev/null | xargs -0 cat 2>/dev/null | sort -t, -k5,5n |
    LC_ALL=C awk -F, -v meals="$meals" '
      $5 ~ /^[0-9]+$/ && length($5) >= 9 && $3 + 0 > 0 { n++; e[n] = $5 + 0; v[n] = $3 + 0 }
      END {
        nm = split(meals, M, " ")
        for (k = 1; k <= nm; k++) {
          lo = M[k] + 1800; hi = M[k] + 10800; best = -1; cnt = 0
          for (i = 1; i <= n; i++) if (e[i] >= lo && e[i] <= hi) {
            cnt++
            for (j = i + 1; j <= n && e[j] <= e[i] + 1800 && e[j] <= hi; j++) if (v[i] - v[j] > best) best = v[i] - v[j]
          }
          if (cnt >= 20 && best >= 0) { c++; B[c] = best }
        }
        if (c < 3) exit
        for (i = 2; i <= c; i++) { x = B[i]; for (j = i - 1; j >= 1 && B[j] > x; j--) B[j + 1] = B[j]; B[j + 1] = x }
        printf "%d\n", B[int((c + 1) / 2)]
      }'
}
check_postmeal_alert() {
  (( ALERT_POSTMEAL_ON )) && [ -n "$LOG_DIR" ] && [ -r "$LOG_DIR/notes.csv" ] && [ -r "$RECENT_FILE" ] && [ -n "${epoch:-}" ] || return 0
  (( val >= A_LOW )) || return 0                                     # already low: that is the business of the low alert
  alert_quiet && return 0
  local ep txt meal_ep=0 meal_txt hi fall usual lim msg
  while IFS=, read -r ep _ _ txt; do                               # the latest meal note of the last 3 hours
    [[ $ep =~ ^[0-9]{9,11}$ ]] && (( ep <= NOW && ep >= NOW - 10800 )) && is_meal_note "$txt" && { meal_ep=$ep; meal_txt=$txt; }
  done < <(tail -n 40 "$LOG_DIR/notes.csv" 2>/dev/null)
  (( meal_ep > 0 )) || return 0
  hi=$(LC_ALL=C awk -v now="$epoch" '$1 + 0 >= now - 1800 && $2 + 0 > m { m = $2 + 0 } END { print m + 0 }' "$RECENT_FILE" 2>/dev/null)
  fall=$(( ${hi:-0} - val ))
  (( fall >= ALERT_POSTMEAL_FALL )) || return 0
  alert_last "$ALERT_STATE.postmeal"; (( NOW - ALERT_LAST >= 3600 )) || return 0       # looked at, not claimed yet: the history below takes a moment
  usual=$(postmeal_usual_fall "$meal_ep"); lim=0
  [[ $usual =~ ^[0-9]+$ ]] && lim=$(( usual * 3 / 2 ))
  (( fall >= lim )) || return 0
  alert_due postmeal 60 || return 0
  local fd ud meal_t
  fmt_into fd "$fall"; meal_t=$(date -r "$meal_ep" +%H:%M 2>/dev/null)
  msg=$(tr_ "$T_ALERT_POSTMEAL_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "d=$fd" "t=$meal_t" "n=${meal_txt:0:25}")
  [[ $usual =~ ^[0-9]+$ ]] && { fmt_into ud "$usual"; msg="$msg $(tr_ "$T_ALERT_POSTMEAL_USUAL" "x=$ud" "u=$UNIT_TXT")"; }
  show_alert postmeal "$T_ALERT_POSTMEAL_TITLE" "$msg"
}

# in_night_hours: succeeds while the local hour is in the night (NIGHT_START to NIGHT_END, which may span midnight).
in_night_hours() {
  local h; h=$(date -r "$NOW" +%H 2>/dev/null) || return 1
  h=$(( 10#$h ))
  if (( NIGHT_START < NIGHT_END )); then (( h >= NIGHT_START && h < NIGHT_END ))
  else (( h >= NIGHT_START || h < NIGHT_END )); fi
}

# Training mode: Alerts -> Training -> 60 min (--training MINUTES|off) writes the end of it (an epoch) to cache/training. While it lasts the low alert is at
# TRAINING_LOW (when that is higher than the limit of the moment), so a fall during exercise is announced earlier; afterwards everything is as before.
TRAINING_FILE="$CACHE_DIR/training"

# set_alert_limits: A_LOW and A_HIGH are GLUCOSE_LOW and GLUCOSE_HIGH, or the night limits (ALERT_LOW_NIGHT, ALERT_HIGH_NIGHT) in the night, and A_LOW is
# TRAINING_LOW while the training mode lasts. They are what the alerts and the colour of the value use; the reports and the statistics keep the day limits.
set_alert_limits() {
  A_LOW=$GLUCOSE_LOW; A_HIGH=$GLUCOSE_HIGH
  if (( ALERT_LOW_NIGHT > 0 || ALERT_HIGH_NIGHT > 0 )) && in_night_hours; then
    (( ALERT_LOW_NIGHT > 0 )) && A_LOW=$ALERT_LOW_NIGHT
    (( ALERT_HIGH_NIGHT > 0 )) && A_HIGH=$ALERT_HIGH_NIGHT
  fi
  state_load "$TRAINING_FILE" training_until
  if (( training_until > NOW && TRAINING_LOW > A_LOW )); then A_LOW=$TRAINING_LOW; fi
  return 0
}
# training_active: succeeds while the training mode lasts (set_alert_limits has read its end into training_until).
training_active() { (( training_until > NOW )); }

# set_quiet_now: QUIET_NOW is 1 while the local time is inside one of the QUIET_HOURS ranges (QUIET_HOURS_WEEKEND on Saturdays and Sundays; they may span midnight); QUIET_END is the end of that range, HH:MM.
set_quiet_now() {
  QUIET_NOW=0; QUIET_END=""
  [ -n "$QUIET_DAY$QUIET_WEEKEND" ] || return 0
  local hm dow m r f t list=$QUIET_DAY
  read -r hm dow < <(date -r "$NOW" '+%H:%M %u' 2>/dev/null) || return 0
  m=$(( 10#${hm%:*} * 60 + 10#${hm#*:} ))
  (( dow >= 6 )) && [ -n "$QUIET_WEEKEND" ] && list=$QUIET_WEEKEND
  for r in $list; do
    f=${r%:*}; t=${r#*:}
    if { (( f < t )) && (( m >= f && m < t )); } || { (( f > t )) && (( m >= f || m < t )); }; then
      QUIET_NOW=1; printf -v QUIET_END '%02d:%02d' $(( t / 60 )) $(( t % 60 )); return 0
    fi
  done
  return 0
}

# alert_quiet: the alerts are held back: snoozed, or inside the quiet hours (a reading below URGENT_LOW still alerts).
alert_quiet() { snoozed || (( QUIET_NOW )); }

# Threshold alerts; called only for a fresh reading.
check_alert() {
  local val=$1 arrow=$2 msg quiet=0
  alert_clear nodata
  msg=$(tr_ "$T_ALERT_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow")
  alert_quiet && quiet=1
  if (( ALERT_LOW_ON )); then
    if (( val >= A_LOW + ALERT_HYST )); then alert_clear low
    elif (( val < A_LOW )) && { (( ! quiet )) || (( val < URGENT_LOW )); } && alert_due low; then
      show_alert low "$T_ALERT_LOW_TITLE" "$msg"; fi
  fi
  if (( ALERT_HIGH_ON )); then
    if (( val <= A_HIGH - ALERT_HYST )); then alert_clear high
    elif (( val > A_HIGH && ! quiet )) && alert_due high; then show_alert high "$T_ALERT_HIGH_TITLE" "$msg"; fi
  fi
}

# No-data alert: age of the last reading (min) >= ALERT_NODATA_MIN.
check_nodata_alert() {
  local age=$1
  (( ALERT_NODATA_MIN > 0 && age >= ALERT_NODATA_MIN )) || return 0
  alert_quiet && return 0
  alert_due nodata && show_alert nodata "$T_ALERT_NODATA_TITLE" "$(tr_ "$T_ALERT_NODATA_MSG" "n=$age")"
  return 0
}

# Sensor ending: one alert per sensor when ALERT_SENSOR_HOURS or less is left (also when it has run out). cache/alert.sensor
# holds the activation time of the sensor that was announced; show_alert deletes it when no window could be shown, so a
# failed alert is retried. A snoozed alert is not recorded and comes after the snooze.
check_sensor_alert() {
  local el rem seen=""
  (( ALERT_SENSOR_HOURS > 0 && SENSOR_DAYS > 0 )) || return 0
  sensor_load
  [[ $s_a =~ ^[0-9]{9,11}$ ]] || return 0
  el=$(( NOW - s_a ))
  (( el >= 0 && el < 400 * 86400 )) || return 0
  rem=$(( SENSOR_DAYS * 86400 - el ))
  (( rem <= ALERT_SENSOR_HOURS * 3600 )) || return 0
  alert_quiet && return 0
  [ -r "$ALERT_STATE.sensor" ] && read -r seen < "$ALERT_STATE.sensor"
  [ "$seen" = "$s_a" ] && return 0
  ensure_dir "${ALERT_STATE%/*}"; echo "$s_a" > "$ALERT_STATE.sensor" 2>/dev/null || return 0
  if (( rem > 0 )); then show_alert sensor "$T_ALERT_SENSOR_TITLE" "$(tr_ "$T_ALERT_SENSOR_MSG" "l=$(fmt_span "$rem")")"
  else show_alert sensor "$T_ALERT_SENSOR_TITLE" "$(tr_ "$T_ALERT_SENSOR_EXPIRED_MSG" "l=$(fmt_span $(( -rem )))")"; fi
}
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
# --- Menu ---
# Menu: the title in the menu bar, as text or as a picture with the chart (drawn by AppKit through osascript).

# The image (PNG, 2x) is drawn by AppKit through JavaScript for Automation (osascript, no dependencies) and
# kept in ONE file with a fixed name, cache/menubar.b64 (the key of the picture on the first line, the base64 PNG on the second), so drawing (about 0.1 s)
# happens only when the value, arrow, colour or age changes; the file is then rewritten, never a new one added. The normal and stale states are template images (templateImage: macOS
# tints them for a light/dark menu bar), red and orange are coloured images. The text goes to
# osascript only as an argument, never into the script code.
JXA='ObjC.import("AppKit");
function run(argv) {
  var text = argv[0], r = +argv[1], g = +argv[2], b = +argv[3], a = +argv[4], scale = 2;
  // optional chart in front of the text: argv[5] = 24 hourly means of the last 24 hours (0 = no data), argv[6], argv[7] = the low and the high limit
  var vals = (argv[5] || "").split(",").map(function (x) { return +x; }), lo = +argv[6], hi = +argv[7];
  var nb = vals.length >= 6 && vals.length <= 48 ? vals.length : 0, bw = 2, step = 3, pad = 4, fw = nb ? nb * step + 2 * pad - 1 : 0, gap = nb ? 6 : 0;
  var font = $.NSFont.monospacedDigitSystemFontOfSizeWeight(13 * scale, $.NSFontWeightMedium);
  var color = $.NSColor.colorWithSRGBRedGreenBlueAlpha(r, g, b, a);
  var attrs = $.NSMutableDictionary.alloc.init;
  attrs.setObjectForKey(font, $.NSFontAttributeName);
  attrs.setObjectForKey(color, $.NSForegroundColorAttributeName);
  var str = $.NSString.stringWithString(text);
  var size = str.sizeWithAttributes(attrs);
  var w = fw + gap + Math.ceil(size.width) + 2, h = 22 * scale;
  var rep = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(null, w, h, 8, 4, true, false, $.NSDeviceRGBColorSpace, 0, 0);
  var ctx = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep);
  $.NSGraphicsContext.saveGraphicsState; $.NSGraphicsContext.setCurrentContext(ctx);
  var pal = [[0.63, 0.08, 0.11], [0.90, 0.20, 0.18], [0.18, 0.61, 0.29], [0.94, 0.63, 0.13], [0.78, 0.42, 0.0]];   // very low, low, in range, high, very high
  if (nb) {   // a delicate frame round the chart: a thin rounded outline in a grey that shows on a light and on a dark menu bar
    var frame = $.NSBezierPath.bezierPathWithRoundedRectXRadiusYRadius($.NSMakeRect(1, 3, fw - 1, h - 6), 5, 5);
    frame.lineWidth = 1;
    $.NSColor.colorWithSRGBRedGreenBlueAlpha(0.5, 0.5, 0.5, 0.55).setStroke;
    frame.stroke;
  }
  for (var i = 0; i < nb; i++) {
    var v = vals[i], x = i * step + pad;
    if (!(v > 0)) { $.NSColor.colorWithSRGBRedGreenBlueAlpha(0.5, 0.5, 0.5, 0.45).setFill; $.NSBezierPath.fillRect($.NSMakeRect(x, h / 2 - 1, bw, 2)); continue; }
    var c = v < 54 ? pal[0] : (v < lo ? pal[1] : (v <= hi ? pal[2] : (v <= 250 ? pal[3] : pal[4])));
    var bh = 4 + Math.max(0, Math.min(260, v - 40)) / 260 * (h - 18);
    $.NSColor.colorWithSRGBRedGreenBlueAlpha(c[0], c[1], c[2], 1).setFill;
    $.NSBezierPath.fillRect($.NSMakeRect(x, 7, bw, bh));
  }
  str.drawAtPointWithAttributes($.NSMakePoint(fw + gap + 1, (h - size.height) / 2), attrs);
  $.NSGraphicsContext.restoreGraphicsState;
  rep.size = $.NSMakeSize(w / scale, h / scale);
  var png = rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $());
  return ObjC.unwrap(png.base64EncodedStringWithOptions(0));
}'

# menubar_series: the glucose of the last 24 hours for the little chart in front of the value: 24 hourly means, oldest first, comma separated, 0 for an
# hour without a reading. Prints nothing without a log or with fewer than 6 hours that have a reading.
menubar_series() {
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 0
  local f1 f2 day1 day2
  day1=$(date -r $(( NOW - 86400 )) +%d-%m-%Y 2>/dev/null); day2=${d_file:-$(date -r "$NOW" +%d-%m-%Y)}
  f1="$LOG_DIR/$day1.log"; f2="$LOG_DIR/$day2.log"
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$f1" != "$f2" ] || f2=/dev/null
  LC_ALL=C awk -F, -v t0="$(( NOW - 86400 ))" -v t1="$NOW" '
    $5 ~ /^[0-9]+$/ && length($5) >= 9 && $5 + 0 >= t0 && $5 + 0 <= t1 && $3 + 0 > 0 { b = int(($5 - t0) / 3600); if (b > 23) b = 23; s[b] += $3; c[b]++ }
    END { for (b = 0; b < 24; b++) { if (c[b] > 0) { out = out (b ? "," : "") int(s[b] / c[b] + 0.5); n++ } else out = out (b ? "," : "") "0" }
          if (n >= 6) print out }' "$f1" "$f2" 2>/dev/null
}

# menubar_image TEXT KEY R G B A [SERIES LOW HIGH]: prints a base64 PNG (from the cache file or freshly drawn), returns 1 on failure.
menubar_image() {
  local text=$1 key=$2 f="$CACHE_DIR/menubar.b64" fk="" b64=""
  [ -d "$CACHE_DIR/img" ] && rm -rf "$CACHE_DIR/img"                    # the per-value cache of the older versions
  [ -r "$f" ] && { IFS= read -r fk; IFS= read -r b64; } < "$f"
  # (the repetition limit of bash regexes on macOS is 255, so the length is checked separately)
  if [ "$fk" != "$key" ] || ! { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); }; then
    b64=$(osascript -l JavaScript -e "$JXA" "$text" "$3" "$4" "$5" "$6" "${7:-}" "${8:-0}" "${9:-0}" 2>/dev/null)
    { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); } || return 1
    ensure_dir "${f%/*}"
    if printf '%s\n%s\n' "$key" "$b64" > "$f.tmp.$$" 2>/dev/null; then mv "$f.tmp.$$" "$f" 2>/dev/null || rm -f "$f.tmp.$$"; else rm -f "$f.tmp.$$"; fi
  fi
  printf '%s' "$b64"
}

# print_menubar_title: the first menu line (text or image; falls back to text if drawing fails).
print_menubar_title() {
  local plain kind rgba key img param series=""
  if [ "$MENUBAR_STYLE" = image ]; then
    (( MENUBAR_CHART )) && series=$(menubar_series)
    plain=${stale//$'\xef\xb8\x8f'/}                 # "⚠️" -> "⚠" (text glyph, not emoji: fits the template)
    case $color in
      *red*)    kind=r; rgba="1 0.23 0.19 1"; param=image ;;
      *orange*) kind=o; rgba="1 0.58 0 1";    param=image ;;
      *gray*)   kind=g; rgba="0 0 0 0.55";    param=templateImage ;;
      *)        kind=n; rgba="0 0 0 1";       param=templateImage ;;
    esac
    key="${kind}_${trend}_${vtxt//[^0-9]/p}_${plain//[^A-Za-z0-9]/_}"
    if [ -n "$series" ]; then
      # with the chart the picture is coloured as a whole (a template image has one colour): the value takes the colour of its state, green in range
      case $kind in n) rgba="0.18 0.61 0.29 1" ;; g) rgba="0.5 0.5 0.5 0.9" ;; esac
      param=image; key="c${key}|$series|$A_LOW|$A_HIGH"
    fi
    # shellcheck disable=SC2086
    if img=$(menubar_image "$vtxt $arrow$plain" "$key" $rgba "$series" "$A_LOW" "$A_HIGH"); then
      echo "| $param=$img"
      echo "---"
      return 0
    fi
  fi
  echo "${vtxt} ${arrow}${stale}${color}"
  echo "---"
}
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

# `script --setup` (Settings -> Setup, and the first thing the "no e-mail" screen offers): asks, in two dialogs, for the e-mail address and the server region,
# writes the answers to the config file (the other lines and comments of the file stay as they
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

# SET_RULES: what the menu may write to the config file, one row for each key: KEY KIND [ARGUMENTS]. Nothing else is ever written by `--toggle` or `--set`.
#   flip    a yes/no switch: `--toggle KEY` flips it
#   unit    mgdl or mmol: the limits in the file are converted with it
#   limit   a glucose value in the unit in use; ARGUMENT: what it has to be (below: under GLUCOSE_HIGH, above: over GLUCOSE_LOW, free: any plausible value);
#           with a leading "0" 0 is allowed as well (the limit is off)
#   number  a whole number between the two ARGUMENTS
#   quiet   off, or one range HH:MM-HH:MM (the quiet hours)
#   nights  START-END in hours 0-23 (the hours of the night): written as the two settings NIGHT_START and NIGHT_END
#   sound   a system sound or none (it is played once as a sample)
#   lang    auto, or an installed translation
SET_RULES='
flip   LOG_ENABLED
flip   MENUBAR_CHART
flip   ALERT_LOW_ON
flip   ALERT_HIGH_ON
flip   ALERT_PREDICT_ON
flip   ALERT_NODATA_ON
flip   ALERT_STUCK_ON
flip   ALERT_POSTMEAL_ON
flip   REPORT_AUTO
flip   SENSOR_REPORT_ON
flip   DAILY_SUMMARY_ON
flip   SHORTCUT_ON
flip   UPDATE_CHECK_ON
unit   GLUCOSE_UNIT
limit  GLUCOSE_LOW below
limit  GLUCOSE_HIGH above
limit  ALERT_LOW_NIGHT 0below
limit  ALERT_HIGH_NIGHT 0above
limit  TRAINING_LOW 0below
number ALERT_REPEAT_MIN 1 1440
number TIR_TARGET 0 100
quiet  QUIET_HOURS
nights NIGHT_HOURS
lang   LANG_CODE
sound  ALERT_SOUND
sound  ALERT_SOUND_LOW
sound  ALERT_SOUND_HIGH
sound  ALERT_SOUND_URGENT
'

# set_rule KEY: the kind and the arguments of the rule of KEY (nothing when there is none).
set_rule() {
  local kind k args
  while read -r kind k args; do
    [ "$k" = "$1" ] && { printf '%s %s' "$kind" "$args"; return 0; }
  done <<<"$SET_RULES"
  return 1
}

# set_keys KIND: the keys of that kind, joined with "|" (for the messages about the use).
set_keys() {
  local kind k out=""
  while read -r kind k _; do
    [ "$kind" = "$1" ] && out="$out${out:+|}$k"
  done <<<"$SET_RULES"
  printf '%s' "$out"
}

# `script --toggle KEY` (the check boxes of the menu): flips a yes/no setting of the config file (only the ones that SET_RULES calls flip) and ends; the
# menu refreshes itself.
toggle_cmd() {
  local kind rest
  read -r kind rest < <(set_rule "${1:-}")
  if [ "${kind:-}" = flip ]; then
    config_set "$1" $(( 1 - ${!1} )) || { echo "cannot write $CONF" >&2; return 1; }
    return 0
  fi
  echo "usage: --toggle $(set_keys flip)" >&2; return 1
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

# `script --set KEY VALUE` (the lists of the Settings menu): writes one setting that is chosen from a list, after SET_RULES has checked the value: GLUCOSE_UNIT (the other
# limits in the file are converted), the limits (in the unit in use, the low below the high), the minutes between two alerts, the goal for the time in range, the quiet
# hours, LANG_CODE (an installed translation, or auto) and the ALERT_SOUND* (a system sound or none; it is played once as a sample).
set_cmd() {
  local key=${1:-} val=${2:-} kind="" a="" t zero=0
  read -r kind a < <(set_rule "$key")
  case ${kind:-} in
    unit)
      [[ $val == mgdl || $val == mmol ]] || { echo "usage: --set GLUCOSE_UNIT mgdl|mmol" >&2; return 1; }
      convert_thresholds "$val" || { echo "cannot write $CONF" >&2; return 1; } ;;
    limit)
      [[ $a == 0* ]] && { zero=1; a=${a#0}; }
      t=$val
      if (( zero )) && [[ $val == 0 || $val == 0.0 ]]; then val=0
      else
        thr t 0 20 600
        (( t > 0 )) || { echo "not a valid limit: $val" >&2; return 1; }
        case $a in
          below) (( t < GLUCOSE_HIGH )) || { echo "the limit must be below the high limit" >&2; return 1; } ;;
          above) (( t > GLUCOSE_LOW )) || { echo "the limit must be above the low limit" >&2; return 1; } ;;
        esac
      fi ;;
    number)
      local lo hi; read -r lo hi <<<"$a"
      if ! [[ $val =~ ^[0-9]{1,4}$ ]] || (( 10#$val < lo || 10#$val > hi )); then echo "not a number from $lo to $hi: $val" >&2; return 1; fi
      val=$(( 10#$val )) ;;
    quiet)
      if [ "$val" = off ]; then val=""
      else
        [[ $val =~ ^([01][0-9]|2[0-3]):([0-5][0-9])-([01][0-9]|2[0-3]):([0-5][0-9])$ && ${val%-*} != "${val#*-}" ]] || { echo "not a range of hours (HH:MM-HH:MM or off): $val" >&2; return 1; }
      fi ;;
    nights)
      [[ $val =~ ^([0-9]|1[0-9]|2[0-3])-([0-9]|1[0-9]|2[0-3])$ && ${val%-*} != "${val#*-}" ]] || { echo "not hours of the night (START-END, 0-23, not the same): $val" >&2; return 1; }
      if ! { config_set NIGHT_START "${val%-*}" && config_set NIGHT_END "${val#*-}"; }; then echo "cannot write $CONF" >&2; return 1; fi
      return 0 ;;
    lang)
      if [ "$val" = auto ]; then val=""
      else [[ $val =~ ^[a-z]{2,3}$ && -n "$I18N_DIR" && -f "$I18N_DIR/$val.lang" ]] || { echo "no such language installed: $val" >&2; return 1; }; fi ;;
    sound)
      [[ $val =~ ^[A-Za-z]+$ && $ALERT_SOUNDS == *" $val "* ]] || { echo "not a sound: $val" >&2; return 1; }
      config_set "$key" "$val" || { echo "cannot write $CONF" >&2; return 1; }
      play_sound "$val" 1 </dev/null >/dev/null 2>&1 &
      return 0 ;;
    *) echo "usage: --set $(set_keys unit)|$(set_keys limit)|$(set_keys number)|$(set_keys quiet)|$(set_keys nights)|$(set_keys lang)|$(set_keys sound) VALUE" >&2; return 1 ;;
  esac
  config_set "$key" "$val" || { echo "cannot write $CONF" >&2; return 1; }
}

# setup_cmd: the setup dialogs (Settings -> Setup…): the e-mail address and the server region, written to the config file, and the password (see below). The rest
# of the settings (unit, language, limits, alerts, sounds ...) is chosen in the Settings and Alerts menus, where the current values are shown.
# The steps share the variables of this function; each ends with 0 (go on), 1 (a mistake, said on stderr) or 2 (the user cancelled a dialog).
setup_cmd() {
  local email region pwd_q
  setup_ask || { [ $? -eq 2 ] && return 0; return 1; }
  setup_write || return 1
  setup_password
  return 0
}

# setup_ask: the e-mail address and the region.
setup_ask() {
  email=$(note_dialog "$T_SETUP_EMAIL" "$T_SETUP_TITLE" "$EMAIL") || return 2
  email=${email//[[:space:]]/}
  if ! [[ $email =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]]; then
    osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_SETUP_BADMAIL" >/dev/null 2>&1; echo "$T_SETUP_BADMAIL" >&2; return 1
  fi
  region=$(ask_choice "$T_SETUP_REGION" "$REGION" eu eu2 de fr us ca au ap jp ae la) || return 2
  [[ $region =~ ^(eu|eu2|de|fr|us|ca|au|ap|jp|ae|la)$ ]] || return 1
  return 0
}

# setup_write: the answers into the config file.
setup_write() {
  if ! { config_set LLU_EMAIL "$email" && config_set LLU_REGION "$region"; }; then echo "cannot write $CONF" >&2; return 1; fi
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
# --- Commands ---
# Commands: --doctor, the diagnostics of the installation and the connection.

# The helpers of the report: they add a line (or a heading) to `out` and count the warnings and failures; out, nfail and nwarn are the variables of doctor_cmd.
dr_ok()   { out="$out$(printf 'OK    %s' "$1")"$'\n'; }
dr_info() { out="$out$(printf 'INFO  %s' "$1")"$'\n'; }
dr_warn() { out="$out$(printf 'WARN  %s' "$1")"$'\n'; nwarn=$(( nwarn + 1 )); }
dr_fail() { out="$out$(printf 'FAIL  %s' "$1")"$'\n'; nfail=$(( nfail + 1 )); }
dr_head() { out="$out"$'\n'"== $1"$'\n'; }
dr_t()    { tr_ "$@"; }      # a text of the report, in the language of the menu
dr_age()  { local s=$(( NOW - $1 )); (( s < 0 )) && s=0; if (( s < 3600 )); then tr_ "$T_DR_AGO_MIN" "n=$(( s / 60 ))"; elif (( s < 172800 )); then tr_ "$T_DR_AGO_H" "n=$(( s / 3600 ))"; else tr_ "$T_DR_AGO_D" "n=$(( s / 86400 ))"; fi; }

# dr_section_system: the section "system" of the report.
dr_section_system() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_SYSTEM"
  dr_info "$(dr_t "$T_DR_SYS" "os=$(sw_vers -productVersion 2>/dev/null || echo '?')" "arch=$(uname -m 2>/dev/null)" "bash=$BASH_VERSION" "lang=${LANG_CODE:-?}")"
  if [[ $BASH_VERSION == 3.2* ]]; then dr_ok "$T_DR_BASH_OK"
  else dr_info "$T_DR_BASH_OTHER"; fi
  for p in jq curl security osascript shasum; do
    if f=$(command -v "$p" 2>/dev/null); then dr_ok "$p: $f"; else dr_fail "$(dr_t "$T_DR_TOOL_MISSING" "p=$p" "path=$PATH")"; fi
  done
  command -v jq >/dev/null 2>&1 && dr_info "$(jq --version 2>&1)"
  for p in iconv afplay open; do
    if f=$(command -v "$p" 2>/dev/null); then dr_ok "$p: $f"; else dr_warn "$(dr_t "$T_DR_TOOL_OPT" "p=$p")"; fi
  done
}

# dr_section_plugin: the section "plugin" of the report.
dr_section_plugin() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_PLUGIN"
  local me=$SELF; [[ $me == /* ]] || me="$PWD/${me#./}"
  dr_info "$(dr_t "$T_DR_SCRIPT" "p=$me")"
  if [ -x "$me" ]; then dr_ok "$T_DR_EXEC_OK"; else dr_warn "$T_DR_EXEC_NO"; fi
  if safe_path "$me"; then dr_ok "$T_DR_PATH_OK"
  else dr_warn "$T_DR_PATH_BAD"; fi
  if [ -n "$I18N_DIR" ]; then dr_ok "$(dr_t "$T_DR_I18N_OK" "d=$I18N_DIR")"; else dr_warn "$T_DR_I18N_NO"; fi
  if (( ${#WK[@]} == 0 )); then dr_ok "$T_DR_CFG_OK"
  else for i in "${!WK[@]}"; do dr_warn "$(dr_t "$T_DR_CFG_W" "t=$(cfg_warn_text "$i")")"; done; fi
}

# dr_section_settings: the section "settings" of the report.
dr_section_settings() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_SETTINGS"
  if [ -r "$CONF" ]; then dr_ok "$(dr_t "$T_DR_CONF_OK" "f=$CONF")"; else dr_warn "$(dr_t "$T_DR_CONF_NO" "f=$CONF")"; fi
  if [ -z "$EMAIL" ]; then dr_fail "$T_DR_EMAIL_NO"
  else dr_ok "$(dr_t "$T_DR_EMAIL_OK" "m=${EMAIL:0:1}***@***")"; fi
  dr_info "$(dr_t "$T_DR_REGION" "r=$REGION" "a=$API" "u=$GLUCOSE_UNIT" "lo=$GLUCOSE_LOW" "hi=$GLUCOSE_HIGH" "l=$( ((LOG_ENABLED)) && echo "$T_DR_ON" || echo "$T_DR_OFF")")"
  if [ -n "$EMAIL" ]; then
    if security find-generic-password -s librelinkup -a "$EMAIL" >/dev/null 2>&1; then dr_ok "$T_DR_PW_OK"
    else dr_fail "$T_DR_PW_NO"; fi
  fi
}

# dr_section_folders: the section "folders" of the report.
dr_section_folders() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_FOLDERS"
  for d in "$BASE" "$CACHE_DIR" ${LOG_DIR:+"$LOG_DIR"}; do
    if [ ! -d "$d" ]; then dr_warn "$(dr_t "$T_DR_DIR_NONE" "d=$d")"; continue; fi
    mode=$(stat -f %Lp "$d" 2>/dev/null)
    if ( : > "$d/.doctor.$$" ) 2>/dev/null; then rm -f "$d/.doctor.$$"; dr_ok "$(dr_t "$T_DR_DIR_OK" "d=$d" "m=${mode:-?}")"; else dr_fail "$(dr_t "$T_DR_DIR_RO" "d=$d")"; fi
    [[ ${mode:-700} =~ ..[1-7]|.[1-7]. ]] && dr_warn "$(dr_t "$T_DR_DIR_OPEN" "d=$d" "m=$mode")"
  done
}

# dr_section_server: the section "server" of the report.
dr_section_server() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_SERVER"
  if [ -z "$EMAIL" ]; then dr_info "$T_DR_SRV_NOMAIL"
  elif command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    if [ -f "$CACHE" ]; then api_get /llu/connections; else http "$API/llu/connections"; fi
    code=$HTTP_CODE; rc=${CURL_RC:-0}
    case $code in
      000) dr_fail "$(dr_t "$T_DR_SRV_DOWN" "a=$API" "w=$(curl_why "$rc")")" ;;
      200) n=$(jq -r '.data | if type == "array" then length else 0 end' <<<"$HTTP_BODY" 2>/dev/null)
           dr_ok "$(dr_t "$T_DR_SRV_OK" "a=$API")"
           if [ "${n:-0}" = 0 ]; then dr_fail "$T_DR_SRV_NOBODY"
           elif (( n > 1 )); then
             if [ -n "$LLU_PATIENT" ]; then dr_info "$(dr_t "$T_DR_SRV_MANY_SEL" "n=$n" "p=$LLU_PATIENT")"; else dr_warn "$(dr_t "$T_DR_SRV_MANY" "n=$n")"; fi
           else dr_ok "$T_DR_SRV_ONE"; fi ;;
      401|403) if [ -f "$CACHE" ]; then dr_warn "$(dr_t "$T_DR_SRV_REFUSED" "c=$code")"
               else dr_ok "$(dr_t "$T_DR_SRV_NOSESSION" "c=$code")"; fi ;;
      429) dr_warn "$T_DR_SRV_429" ;;
      *)   dr_fail "$(dr_t "$T_DR_SRV_UNEXPECTED" "c=$code")" ;;
    esac
  else dr_info "$T_DR_SRV_NOTOOLS"; fi
}

# dr_section_session: the section "session" of the report.
dr_section_session() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_SESSION"
  if [ -f "$CACHE" ]; then dr_ok "$(dr_t "$T_DR_TOKEN_OK" "a=$(dr_age "$(stat -f %m "$CACHE" 2>/dev/null || echo "$NOW")")")"; else dr_info "$T_DR_TOKEN_NO"; fi
  if [ -f "$LOGIN_FAIL" ]; then read -r t i code < "$LOGIN_FAIL"; dr_warn "$(dr_t "$T_DR_LOGINFAIL" "k=$i" "c=$code" "a=$(dr_age "${t:-$NOW}")" "m=$LOGIN_BACKOFF_MIN")"; fi
  if [ -r "$LASTERR" ]; then { IFS= read -r ep; IFS= read -r t; IFS= read -r code; } < "$LASTERR"; dr_warn "$(dr_t "$T_DR_LASTERR" "u=${t#https://}" "c=${code:-?}" "a=$(dr_age "${ep:-$NOW}")")"; fi
  if [ -r "$LAST" ]; then dr_ok "$T_DR_LAST_OK"; else dr_info "$T_DR_LAST_NO"; fi
  snoozed && dr_info "$(dr_t "$T_DR_SNOOZED" "t=$(date -r "$snooze_until" +%H:%M)")"
  [ -f "$CACHE_DIR/gmi.lock" ] && [ -n "$(find "$CACHE_DIR/gmi.lock" -mmin +10 2>/dev/null)" ] && dr_warn "$T_DR_GMILOCK"
}

# dr_section_logs: the section "logs" of the report.
dr_section_logs() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_LOGS"
  if [ -z "$LOG_DIR" ]; then dr_info "$T_DR_LOG_OFF"
  elif [ ! -d "$LOG_DIR" ]; then dr_info "$T_DR_LOG_NONE"
  else
    local -a files=(); local old=0 total=0 newest=""
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' 2>/dev/null)
    for f in "${files[@]}"; do
      sz=$(wc -c < "$f" 2>/dev/null); total=$(( total + ${sz:-0} ))
      [ "$(head -n 1 "$f" 2>/dev/null)" = "$LOG_HEADER" ] || old=$(( old + 1 ))
      [ -z "$newest" ] || [ "$f" -nt "$newest" ] && newest=$f
    done
    if (( ${#files[@]} == 0 )); then dr_info "$T_DR_LOG_EMPTY"
    else
      dr_ok "$(dr_t "$T_DR_LOG_COUNT" "n=${#files[@]}" "k=$(( total / 1024 ))")"
      (( old > 0 )) && dr_info "$(dr_t "$T_DR_LOG_OLD" "n=$old")"
      ep=$(tail -n 1 "$newest" 2>/dev/null | cut -d, -f5)
      if [[ $ep =~ ^[0-9]{9,11}$ ]]; then age=$(( (NOW - ep) / 60 ))
        if (( age > 30 )); then dr_warn "$(dr_t "$T_DR_LOG_LAST" "a=$(dr_age "$ep")")"; else dr_ok "$(dr_t "$T_DR_LOG_LAST" "a=$(dr_age "$ep")")"; fi
      fi
    fi
    [ -f "$LOG_DIR/notes.csv" ] && dr_info "$(dr_t "$T_DR_NOTES" "n=$(( $(wc -l < "$LOG_DIR/notes.csv") - 1 ))")"
    [ -f "$LOG_DIR/events.csv" ] && dr_info "$(dr_t "$T_DR_EVENTS" "n=$(( $(wc -l < "$LOG_DIR/events.csv") - 1 ))")"
  fi
}

# dr_section_features: the section "features" of the report.
dr_section_features() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_FEATURES"
  find_pdf_browser
  if [ -n "$PDF_BIN" ]; then dr_ok "$(dr_t "$T_DR_PDF_OK" "b=$PDF_BIN")"
  else dr_info "$T_DR_PDF_NO"; fi
  if (( ALERT_LOW_NIGHT > 0 || ALERT_HIGH_NIGHT > 0 )); then
    local nl nh nowtxt=""; fmt_into nl "${ALERT_LOW_NIGHT:-0}"; fmt_into nh "${ALERT_HIGH_NIGHT:-0}"
    if in_night_hours; then nowtxt=$T_DR_IN_FORCE; fi
    dr_info "$(dr_t "$T_DR_NIGHT" "a=$(printf '%02d' "$NIGHT_START")" "b=$(printf '%02d' "$NIGHT_END")" "l=$( ((ALERT_LOW_NIGHT)) && echo "$nl" || echo "$T_DR_AS_DAY")" "h=$( ((ALERT_HIGH_NIGHT)) && echo "$nh" || echo "$T_DR_AS_DAY")" "u=$UNIT_TXT" "n=$nowtxt")"
  else dr_info "$T_DR_NIGHT_NO"; fi
  if [ -n "$QUIET_DAY$QUIET_WEEKEND" ]; then
    set_quiet_now; dr_info "$(dr_t "$T_DR_QUIET" "h=${QUIET_HOURS:-$T_DR_NONE}" "w=${QUIET_HOURS_WEEKEND:+$(dr_t "$T_DR_QUIET_WE" "x=$QUIET_HOURS_WEEKEND")}" "n=$( ((QUIET_NOW)) && dr_t "$T_DR_QUIET_NOW" "t=$QUIET_END" )")"
  else dr_info "$T_DR_QUIET_NO"; fi
  set_alert_limits
  if training_active; then dr_info "$(dr_t "$T_DR_TRAINING" "t=$(date -r "$training_until" +%H:%M)" "x=$TRAINING_LOW")"
  else dr_info "$(dr_t "$T_DR_TRAINING_NO" "x=$TRAINING_LOW")"; fi
  sensor_load
  if [[ $s_a =~ ^[0-9]{9,11}$ ]] && compute_sensor_stats; then dr_ok "$(dr_t "$T_DR_SENSOR_OK" "n=$ss_n" "t=$(date -r "$s_a" '+%Y-%m-%d %H:%M')")"
  else dr_info "$T_DR_SENSOR_NO"; fi
  if (( SHORTCUT_ON )); then
    local lj="" lep
    [ -r "$LATEST_FILE" ] && lj=$(cat "$LATEST_FILE" 2>/dev/null)
    if [[ $lj =~ \"epoch\":([0-9]{9,11}) ]]; then lep=${BASH_REMATCH[1]}
      if (( (NOW - lep) / 60 > 30 )); then dr_warn "$(dr_t "$T_DR_SC_FILE" "a=$(dr_age "$lep")")"; else dr_ok "$(dr_t "$T_DR_SC_FILE" "a=$(dr_age "$lep")")"; fi
    else dr_info "$T_DR_SC_NOFILE"; fi
    if [ -z "$SHORTCUT_NAME" ]; then dr_info "$T_DR_SC_NONAME"
    elif ! command -v shortcuts >/dev/null 2>&1; then dr_warn "$T_DR_SC_NOCMD"
    elif shortcuts list 2>/dev/null | grep -qxF -- "$SHORTCUT_NAME"; then dr_ok "$(dr_t "$T_DR_SC_FOUND" "n=$SHORTCUT_NAME")"
    else dr_warn "$(dr_t "$T_DR_SC_MISSING" "n=$SHORTCUT_NAME")"; fi
  else dr_info "$T_DR_SC_OFF"; fi
  if (( UPDATE_CHECK_ON )); then
    local uc=0 uv=""
    state_load "$CACHE_DIR/update.check" uc
    [ -r "$UPDATE_FILE" ] && read -r uv < "$UPDATE_FILE"
    if (( uc > 0 )); then dr_info "$(dr_t "$T_DR_UPD_ON" "a=$(dr_age "$uc")" "v=${uv:-?}")"; else dr_info "$T_DR_UPD_NEVER"; fi
    uv=$(update_newer); [ -n "$uv" ] && dr_info "$(dr_t "$T_DR_UPD_NEWER" "v=$uv" "c=$VERSION")"
  else dr_info "$T_DR_UPD_OFF"; fi
  local tmpn; tmpn=$(find "$BASE/report" "$BASE/export" -maxdepth 2 -name '*.tmp.*' 2>/dev/null | wc -l | tr -d ' ')
  if (( tmpn > 0 )); then dr_info "$(dr_t "$T_DR_TMP" "n=$tmpn")"; fi
}

# dr_section_swiftbar: the section "swiftbar" of the report.
dr_section_swiftbar() {
  local p i f d mode sz n ep age t code rc
  dr_head "$T_DR_H_SWIFTBAR"
  # pgrep says 0 = found, 1 = nothing found, anything else = it could not look at the processes (a restricted environment, e.g. a sandboxed terminal);
  # only "nothing found" is a warning, and then a second look with ps and lsappinfo before saying so.
  pgrep -x SwiftBar >/dev/null 2>&1; local pg=$?
  # shellcheck disable=SC2009
  if (( pg == 0 )); then dr_ok "$T_DR_SB_OK"
  elif ps -axco comm 2>/dev/null | grep -qx SwiftBar || lsappinfo list 2>/dev/null | grep -q 'com.ameba.SwiftBar'; then dr_ok "$T_DR_SB_OK"
  elif (( pg == 1 )); then dr_warn "$T_DR_SB_NO"
  else dr_info "$(dr_t "$T_DR_SB_UNKNOWN" "s=$pg")"; fi
  d=$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null)
  if [ -n "$d" ] && [ -d "$d" ]; then
    dr_info "$(dr_t "$T_DR_SB_DIR" "d=$d")"
    n=0; local others=""
    while IFS= read -r f; do
      case ${f##*/} in
        cgm-librelinkup-swiftbar.*) n=$(( n + 1 )) ;;
        *.lang|config|i18n|cache|log|*.csv) others="$others ${f##*/}" ;;
      esac
    done < <(find "$d" -maxdepth 1 -mindepth 1 2>/dev/null)
    (( n > 1 )) && dr_warn "$(dr_t "$T_DR_SB_COPIES" "n=$n")"
    [ -n "$others" ] && dr_warn "$(dr_t "$T_DR_SB_STRAY" "f=$others")"
    [ -z "$others" ] && dr_ok "$T_DR_SB_CLEAN"
  else dr_info "$T_DR_SB_NODIR"; fi
}

# `script --doctor [--open]`: checks the installation and the connection and prints a report (--open writes it to
# report/doctor.txt and opens it in the default text editor: Tools -> Diagnostics). Every line starts with OK, WARN, FAIL or
# INFO; the exit status is 1 when something FAILs. The report is meant to be pasted into a bug report: the e-mail is masked
# and no secret is printed (not the password, not the token). The only request it makes is the one a refresh makes anyway.
# The words after OK / WARN / FAIL / INFO and the headings of the sections are in the language of the menu (the T_DR_* texts); the four status words at the
# start of a line are not translated, so a report can be searched and compared whatever the language is.
doctor_cmd() {
  local out="" nfail=0 nwarn=0
  out="$(dr_t "$T_DR_TITLE" "v=$VERSION" "t=$(date '+%Y-%m-%d %H:%M')")"$'\n'"$T_DR_SAFE"$'\n'
  dr_section_system
  dr_section_plugin
  dr_section_settings
  dr_section_folders
  dr_section_server
  dr_section_session
  dr_section_logs
  dr_section_features
  dr_section_swiftbar

  out="$out"$'\n'"$(dr_t "$T_DR_RESULT" "f=$nfail" "w=$nwarn")"$'\n'
  if [ "${1:-}" = --open ]; then
    ensure_dir "$BASE/report" && printf '%s' "$out" > "$BASE/report/doctor.txt" 2>/dev/null && open -t "$BASE/report/doctor.txt" 2>/dev/null
    echo "$BASE/report/doctor.txt"
  else printf '%s' "$out"; fi
  (( nfail == 0 ))                      # the status: 0 when nothing FAILs
}
# --- Report ---
# Report: the awk programs that compute the numbers and draw the charts.

# `script --report [DAYS]` (started from Tools -> Report) builds a self-contained HTML report from the CSV log
# and opens it in the browser: summary numbers, time in ranges, a daily profile (median and percentile bands for
# every hour of the day), a day-by-day table, the low episodes and the fastest changes. Everything is computed
# locally by one sort + one awk; the HTML is written to $BASE/report/ (mode 600) and nothing is sent anywhere.
html_esc() { local t=$1; t=${t//&/&amp;}; t=${t//</&lt;}; t=${t//>/&gt;}; printf '%s' "$t"; }

# SMOOTH_AWK: awk code shared by the report's charts, put in front of their programs.
SMOOTH_AWK='
# smoothpath(n, first): the curve through the n points (Mx[i], My[i]) as SVG path data: a monotone cubic (Fritsch-Carlson), so the line is
# smooth but never swings above a peak or below a trough of the data. first: "M" starts a new path, "L" continues one (for the band outlines).
function smoothpath(n, first,   i, d1, d2, h, s) {
  for (i = 1; i < n; i++) { dx[i] = Mx[i + 1] - Mx[i]; dy[i] = (My[i + 1] - My[i]) / (dx[i] == 0 ? 1 : dx[i]) }
  for (i = 2; i < n; i++) mk[i] = (dy[i - 1] * dy[i] <= 0) ? 0 : 2 * dy[i - 1] * dy[i] / (dy[i - 1] + dy[i])
  mk[1] = dy[1]; mk[n] = dy[n - 1]
  s = sprintf("%s%.1f,%.1f", first, Mx[1], My[1])
  for (i = 1; i < n; i++) {
    h = dx[i] / 3
    s = s sprintf(" C%.1f,%.1f %.1f,%.1f %.1f,%.1f", Mx[i] + h, My[i] + mk[i] * h, Mx[i + 1] - h, My[i + 1] - mk[i + 1] * h, Mx[i + 1], My[i + 1])
  }
  return s
}
'

# The awk program of the report. Input: log lines sorted by date and time. Output records, one per line:
#   S|n|mean|sd|cv|min|max|%<54|%low|%in|%high|%>250|gmi|coverage|mean-of-hourly-means
#   H|hour|n|p5|p25|p50|p75|p95      (per hour of the day with at least 3 readings)
#   D|date|n|mean|min|max|%in|%below (per day)       E|start|minutes|lowest   (low episode)
#   R|rise|when|fall|when            G|<svg element>  (the daily-profile chart)
#   N|part|n|mean|sd|cv|%in|%below|%above|%narrow   (part 1 = night, NIGHT_START to NIGHT_END, 2 = the rest of the day,
#                                     3 = Monday-Friday, 4 = Saturday and Sunday)
#   S and P end with |%narrow|GRI (GRI: the glycemia risk index, 0-100, with the consensus limits 54 / 70 / 180 / 250 mg/dL)
#   T|i|at|highest|lowest|minutes-to-highest|after-2h   (for the i-th note given in the environment variable CGM_NOTES,
#                                     one epoch per line: the reading nearest to it within 10 minutes, the extremes of the next
#                                     2 hours with the minutes until the highest, and the reading 2 hours after the note)
REPORT_AWK='
BEGIN { nn = split(ENVIRON["CGM_NOTES"], nep, "\n"); for (i = 1; i <= nn; i++) nep[i] += 0; ns = 1
  nsn = split(ENVIRON["CGM_SENSORS"], sen, "\n"); for (i = 1; i <= nsn; i++) sen[i] += 0; snp = 0     # sensor start epochs, ascending
  split("#a0151b #e5322d #8fd19e #4fb76a #2e9b4a #f0a020 #c76a00", hcol, " ")
  nwd = split(wdnames, wdn, "|")                                   # Mon|Tue|... (the rows of the weekday heat map)
  hr3 = (hi - lo) / 3
  hlab[1] = "<" fv(54); hlab[2] = "<" fv(lo); hlab[3] = fv(lo) "-" fv(lo + hr3); hlab[4] = fv(lo + hr3) "-" fv(lo + 2 * hr3)
  hlab[5] = fv(lo + 2 * hr3) "-" fv(hi); hlab[6] = ">" fv(hi); hlab[7] = ">" fv(250) }
function dn(y, m, d,   era, yoe, doy) {
  if (m <= 2) y--
  era = int(y / 400); yoe = y - era * 400
  doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
  return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
}
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
function pct(h, p,   tot, target, cum, v) {          # nearest-rank percentile from the hour-of-day histogram
  tot = hn[h]; target = int(p * tot / 100 + 0.999999); if (target < 1) target = 1
  cum = 0
  for (v = 0; v <= 600; v++) { cum += hist[h, v]; if (cum >= target) return v }
  return 600
}
function yy(v) { if (v < 40) v = 40; if (v > 300) v = 300; return top + ph * (300 - v) / 260 }
function xx(h) { return left + pw * (h + 0.5) / 24 }
function heatcolor(v) {
  if (v < 54) return hcol[1]; if (v < lo) return hcol[2]
  r3 = (hi - lo) / 3
  if (v < lo + r3) return hcol[3]; if (v < lo + 2 * r3) return hcol[4]; if (v <= hi) return hcol[5]
  if (v <= 250) return hcol[6]
  return hcol[7]
}
function closeep() { epm[epn] = eplast - epstart + 1; inep = 0 }
$1 == "date" { next }
{ key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0         # epoch when the row has one
  id = (ep ? "e" ep : "k" key); if (id == lastkey) next; lastkey = id           # input is sorted: drop duplicate rows
  if (thend > 0 && (ep ? ep >= thend : key >= thrend)) next                      # after the period (a range of dates, a month)
  if (ep ? ep < thre : key < thr) {                                 # the previous period of the same length
    if (ep ? ep < thre2 : key < thr2) next
    v = $3 + 0; if (v <= 0) next
    split($1, D, "-"); split($2, T, ":")
    day = dn(D[1] + 0, D[2] + 0, D[3] + 0); tm = day * 1440 + T[1] * 60 + T[2]; h = day * 24 + T[1]
    pn++; psum += v; psq += v * v
    if (v < 54) pvl++; else if (v < lo) plw++; else if (v <= hi) pir++; else if (v <= 250) phg++; else pvh++
    if (v >= narlo && v <= narhi) pnar++
    if (v < 54) pg1++; else if (v < 70) pg2++; else if (v > 250) pg5++; else if (v > 180) pg4++
    phs[h] += v; phc[h]++
    if (v < lo) {
      if (pin && tm - pla > 20) { pepm += pla - pst + 1; pin = 0 }
      if (!pin) { pepn++; pst = tm; pin = 1 }
      pla = tm
    } else if (pin) { pepm += pla - pst + 1; pin = 0 }
    next
  }
  v = $3 + 0; if (v <= 0) next
  split($1, D, "-"); split($2, T, ":")
  day = dn(D[1] + 0, D[2] + 0, D[3] + 0); hh = T[1] + 0; tm = day * 1440 + hh * 60 + T[2]; h = day * 24 + hh
  n++; sum += v; sumsq += v * v; if (min == "" || v < min) min = v; if (v > max) max = v
  if (v < 54) vl++; else if (v < lo) lw++; else if (v <= hi) ir++; else if (v <= 250) hg++; else vh++
  hs[h] += v; hc[h]++
  vv = (v > 600 ? 600 : v); hist[hh, vv]++; hn[hh]++
  if (v >= narlo && v <= narhi) nar++
  if (v < 54) g1++; else if (v < 70) g2++; else if (v > 250) g5++; else if (v > 180) g4++
  dow = (day + 3) % 7                                               # 0 = Sunday
  dwn[dow]++; if (v >= lo && v <= hi) dwi[dow]++; if (!($1 in dwseen)) { dwseen[$1] = 1; dwd[dow]++ }      # time in range by day of the week
  pt = ((nstart < nend ? (hh >= nstart && hh < nend) : (hh >= nstart || hh < nend)) ? 1 : 2)
  for (q = 0; q < 2; q++) {                                         # night / day, then weekdays / weekend
    if (q == 1) pt = (dow == 0 || dow == 6 ? 4 : 3)
    xn[pt]++; xs[pt] += v; xq[pt] += v * v; if (v >= narlo && v <= narhi) xr[pt]++
    if (v < lo) xl[pt]++; else if (v <= hi) xi[pt]++; else xh[pt]++
  }
  if (gtm != "" && tm - gtm > 30) { gapn++; gst[gapn] = gw; glen[gapn] = tm - gtm; gaptot += tm - gtm }   # data quality: gaps in the readings
  gtm = tm; gw = $1 " " $2
  mqb = int(tm / 15); if (mqb != mqlast) { mql[++nmq] = mqb; mqlast = mqb }; mqs[mqb] += v; mqc[mqb]++        # 15-minute means: MAGE and MODD
  wid = day - ((dow + 6) % 7)                                        # weeks, Monday to Sunday
  if (!(wid in wkn)) { wkl[++nwk] = wid; wkfirst[wid] = $1 }
  wkn[wid]++; wksum[wid] += v; wksq[wid] += v * v
  if (v < lo) wklo[wid]++; else if (v <= hi) wkin[wid]++; else wkhi[wid]++
  if (!($1 in wkseen)) { wkseen[$1] = 1; wkd[wid]++ }
  mhk = $1 SUBSEP hh; mhs[mhk] += v; mhc[mhk]++; wks[dow, hh] += v; wkc[dow, hh]++     # heat maps: date x hour, weekday x hour
  hb[hh, (v < 54 ? 0 : (v < lo ? 1 : (v <= hi ? 2 : (v <= 250 ? 3 : 4))))]++                  # time in ranges by hour of the day
  if (!(mhk in dhseen)) { dhseen[mhk] = 1; dhrs[$1]++ }                                       # hours of the day with any reading, per date
  if (ep && nsn > 0) {                                              # sensor by sensor: the sensor that was active at this reading
    while (snp < nsn && sen[snp + 1] <= ep) snp++
    if (snp >= 1) {
      szn[snp]++; szs[snp] += v; szq[snp] += v * v; if (v >= lo && v <= hi) szi[snp]++; else if (v < lo) szl[snp]++
      if (ep < sen[snp] + 86400) { szfn[snp]++; szfs[snp] += v; fbn = int((ep - sen[snp]) / 1800); fbs[snp, fbn] += v; fbc[snp, fbn]++; fbt[snp]++ }     # its first 24 hours, in bins of 30 minutes
    }
  }
  if (ep) {                                                         # notes: the readings around each of them
    while (ns <= nn && nep[ns] + 11400 < ep) ns++
    for (i = ns; i <= nn && nep[i] - 2250 <= ep; i++) {
      for (k = 0; k <= 14; k++) {                                   # the curve around the note: every 15 minutes from -30 to +180
        e3 = ep - nep[i] - (k - 2) * 900; if (e3 < 0) e3 = -e3
        if (e3 <= 450 && (!((i, k) in nc) || e3 < ncd[i, k])) { nc[i, k] = v; ncd[i, k] = e3 }
      }
      if (ep < nep[i] - 600) continue
      d = ep - nep[i]; ad = (d < 0 ? -d : d)
      if (ad <= 600 && (!(i in nat) || ad < nad[i])) { nat[i] = v; nad[i] = ad }
      if (d >= 0 && d <= 7200) {
        if (!(i in nhi) || v > nhi[i]) { nhi[i] = v; nht[i] = int(d / 60 + 0.5) }
        if (!(i in nlo) || v < nlo[i]) nlo[i] = v
      }
      e2 = ep - nep[i] - 7200; if (e2 < 0) e2 = -e2
      if (e2 <= 600 && (!(i in n2) || e2 < n2d[i])) { n2[i] = v; n2d[i] = e2 }
    }
  }
  if (!($1 in dseen)) { dseen[$1] = 1; dord[++nd] = $1 }
  dsum[$1] += v; dcnt[$1]++; if (dmin[$1] == "" || v < dmin[$1]) dmin[$1] = v; if (v > dmax[$1]) dmax[$1] = v
  if (v < lo) dlow[$1]++; else if (v <= hi) dir[$1]++
  if (v < lo) {
    if (inep && tm - eplast > 20) closeep()
    if (!inep) {
      epn++; epstart = tm; epwhen[epn] = $1 " " $2; eplo[epn] = v; inep = 1; epse[epn] = ep; epf[epn] = ""
      for (q2 = np; q2 >= 1; q2--) if (Ptm[q2] <= tm - 30) { if (tm - Ptm[q2] <= 40) epf[epn] = Pv[q2] - v; break }   # the fall in the 30 minutes before
    }
    eplast = tm; if (v < eplo[epn]) eplo[epn] = v
  } else if (inep) closeep()
  np++; Ptm[np] = tm; Pv[np] = v; Pw[np] = $1 " " $2
  while (j + 1 < np && Ptm[j + 1] <= tm - 15) j++
  if (j >= 1 && tm - Ptm[j] <= 20 && Ptm[j] <= tm - 15) {
    d = v - Pv[j]
    if (d > rise) { rise = d; risew = Pw[np] }
    if (d < fall) { fall = d; fallw = Pw[np] }
    rt = d / (tm - Ptm[j]); rcn++                                   # rate of change over the ~15 minutes: falling fast / falling / steady / rising / rising fast
    rcb[(rt < -2 ? 0 : (rt < -1 ? 1 : (rt <= 1 ? 2 : (rt <= 2 ? 3 : 4))))]++
  }
}
END {
  if (pin) pepm += pla - pst + 1
  if (pn > 0) {                                                   # P|n|mean|sd|cv|%<54|%low|%in|%high|%>250|gmi|coverage|episodes|minutes
    pmean = psum / pn; pv = psq / pn - pmean * pmean; if (pv < 0) pv = 0; psd = sqrt(pv)
    for (k in phc) { ptot += phs[k] / phc[k]; pnh++ }
    pgm = ptot / pnh; pcov = 100 * pnh / phrs; if (pcov > 100) pcov = 100
    pgri = (3 * pg1 + 2.4 * pg2 + 1.6 * pg5 + 0.8 * pg4) * 100 / pn; if (pgri > 100) pgri = 100
    printf "P|%d|%.9f|%.9f|%d|%d|%d|%d|%d|%d|%.1f|%d|%d|%d|%d|%.1f\n", pn, pmean, psd, (pmean > 0 ? 100 * psd / pmean + 0.5 : 0), \
           pvl * 100 / pn + 0.5, plw * 100 / pn + 0.5, pir * 100 / pn + 0.5, phg * 100 / pn + 0.5, pvh * 100 / pn + 0.5, \
           3.31 + 0.02392 * pgm, pcov + 0.5, pepn + 0, pepm + 0, pnar * 100 / pn + 0.5, pgri
  }
  if (n < 1) exit
  if (inep) closeep()
  mean = sum / n; var = sumsq / n - mean * mean; if (var < 0) var = 0; sd = sqrt(var)
  for (k in hc) { tot += hs[k] / hc[k]; nh++ }
  gm = tot / nh; cov = 100 * nh / hrs; if (cov > 100) cov = 100
  gri = (3 * g1 + 2.4 * g2 + 1.6 * g5 + 0.8 * g4) * 100 / n; if (gri > 100) gri = 100
  printf "S|%d|%.9f|%.9f|%d|%d|%d|%d|%d|%d|%d|%d|%.1f|%d|%.1f|%d|%.1f\n", n, mean, sd, (mean > 0 ? 100 * sd / mean + 0.5 : 0), min, max, \
         vl * 100 / n + 0.5, lw * 100 / n + 0.5, ir * 100 / n + 0.5, hg * 100 / n + 0.5, vh * 100 / n + 0.5, \
         3.31 + 0.02392 * gm, cov + 0.5, gm, nar * 100 / n + 0.5, gri
  for (hh = 0; hh < 24; hh++) if (hn[hh] >= 3) {
    P5[hh] = pct(hh, 5); P25[hh] = pct(hh, 25); P50[hh] = pct(hh, 50); P75[hh] = pct(hh, 75); P95[hh] = pct(hh, 95)
    printf "H|%d|%d|%d|%d|%d|%d|%d\n", hh, hn[hh], P5[hh], P25[hh], P50[hh], P75[hh], P95[hh]
  }
  for (i = 1; i <= nd; i++) { k = dord[i]
    printf "D|%s|%d|%.9f|%d|%d|%d|%d|%d\n", k, dcnt[k], dsum[k] / dcnt[k], dmin[k], dmax[k], dir[k] * 100 / dcnt[k] + 0.5, dlow[k] * 100 / dcnt[k] + 0.5, dhrs[k] }
  for (i = 1; i <= epn; i++) printf "E|%s|%d|%d|%s|%s\n", epwhen[i], epm[i], eplo[i], epf[i], epse[i] + 0
  # time in ranges against the consensus targets (fixed limits 54 / 70 / 180 / 250), how fast the glucose changes, the excursions
  printf "TG|%.1f|%.1f|%.1f|%.1f|%.1f\n", 100 - (g1 + g2 + g4 + g5) * 100 / n, (g1 + g2) * 100 / n, g1 * 100 / n, (g4 + g5) * 100 / n, g5 * 100 / n
  if (rcn > 0) printf "RC|%d|%.1f|%.1f|%.1f|%.1f|%.1f\n", rcn, rcb[0] * 100 / rcn, rcb[1] * 100 / rcn, rcb[2] * 100 / rcn, rcb[3] * 100 / rcn, rcb[4] * 100 / rcn
  # MAGE: the mean of the swings (peak to nadir) that exceed the SD of the 15-minute means, found with a zigzag filter; MODD: the mean
  # absolute difference between the 15-minute means of consecutive days (the same time of day)
  qsum = 0; qsq = 0
  for (i = 1; i <= nmq; i++) { b = mql[i]; qm[i] = mqs[b] / mqc[b]; qsum += qm[i]; qsq += qm[i] * qm[i] }
  if (nmq >= 4) {
    qmean = qsum / nmq; qsd = qsq / nmq - qmean * qmean; if (qsd < 0) qsd = 0; qsd = sqrt(qsd)
    stt = 0; nex = 0; exsum = 0; prevtp = ""; hiv = loval = qm[1]
    for (i = 1; i <= nmq; i++) {
      x = qm[i]
      if (stt == 0) { if (x > hiv) hiv = x; if (x < loval) loval = x
        if (x >= loval + qsd && qsd > 0) { stt = 1; tp = loval; hiv = x }
        else if (x <= hiv - qsd && qsd > 0) { stt = -1; tp = hiv; loval = x }
        else continue
        prevtp = tp }
      else if (stt == 1) { if (x > hiv) hiv = x; else if (x <= hiv - qsd) { stt = -1; nex++; exsum += hiv - prevtp; prevtp = hiv; loval = x } }
      else { if (x < loval) loval = x; else if (x >= loval + qsd) { stt = 1; nex++; exsum += prevtp - loval; prevtp = loval; hiv = x } }
    }
    mdsum = 0; mdn = 0
    for (i = 1; i <= nmq; i++) if (mqc[mql[i] - 96] > 0) { dd = qm[i] - mqs[mql[i] - 96] / mqc[mql[i] - 96]; mdsum += (dd < 0 ? -dd : dd); mdn++ }
    printf "V|%.9f|%d|%.9f|%d\n", (nex > 0 ? exsum / nex : -1), nex, (mdn > 0 ? mdsum / mdn : -1), mdn
  }
  # --- the first 24 hours of the sensors side by side (sensors that started inside the period, with enough readings; the latest six)
  nfc = 0
  nlab = split(ENVIRON["CGM_SENSOR_LABELS"], slab, "\n")
  for (i = nsn; i >= 1 && nfc < 6; i--) if (sen[i] >= thre && fbt[i] >= 12) fsel[++nfc] = i
  printf "SCN|%d\n", nfc
  if (nfc >= 2) {
    fl = 46; ft = 8; fpw = 720 - fl - 12; fph = 190; fy0 = 40; fy1 = 300
    split("#0b6fa4 #c76a00 #2e9b4a #8e44ad #16a085 #d35400", fpal, " ")
    printf "SC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", fl, ft, fpw, fph
    yl = ft + fph * (fy1 - (lo < fy0 ? fy0 : lo)) / (fy1 - fy0); yh = ft + fph * (fy1 - (hi > fy1 ? fy1 : hi)) / (fy1 - fy0)
    printf "SC|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", fl, yh, fpw, yl - yh
    for (g = 0; g <= 24; g += 4) {
      gx = fl + fpw * g / 24
      printf "SC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"#ddd\"/>\n", gx, ft, gx, ft + fph
      printf "SC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%d h</text>\n", gx, ft + fph + 15, g
    }
    for (g = 50; g <= 300; g += 50) {
      gy = ft + fph * (fy1 - g) / (fy1 - fy0)
      printf "SC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", fl, gy, fl + fpw, gy
      printf "SC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", fl - 5, gy + 4, fv(g)
    }
    for (k = 1; k <= nfc; k++) {
      si = fsel[k]; np = 0
      for (b = 0; b < 48; b++) if (fbc[si, b] > 0) {
        m = fbs[si, b] / fbc[si, b]; if (m < fy0) m = fy0; if (m > fy1) m = fy1
        np++; Mx[np] = fl + fpw * (b + 0.5) / 48; My[np] = ft + fph * (fy1 - m) / (fy1 - fy0)
      }
      if (np >= 2) printf "SC|<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"2\"><title>%s</title></path>\n", smoothpath(np, "M"), fpal[k], slab[si]
      lx = fl + (k - 1) * 110
      printf "SC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"%s\" stroke-width=\"2\"/>\n", lx, ft + fph + 30, lx + 18, ft + fph + 30, fpal[k]
      printf "SC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s</text>\n", lx + 22, ft + fph + 34, slab[si]
    }
  }
  for (i = 1; i <= nsn; i++) if (szn[i] > 0) {
    sm = szs[i] / szn[i]; sv = szq[i] / szn[i] - sm * sm; if (sv < 0) sv = 0; sdd = sqrt(sv)
    printf "Z|%d|%d|%d|%.9f|%d|%d|%d|%d|%s\n", i, sen[i], szn[i], sm, (sm > 0 ? 100 * sdd / sm + 0.5 : 0), szi[i] * 100 / szn[i] + 0.5, szl[i] * 100 / szn[i] + 0.5, szfn[i] + 0, (szfn[i] > 0 ? sprintf("%.9f", szfs[i] / szfn[i]) : "")
  }
  for (i = 1; i <= nwk; i++) { w = wkl[i]; wm = wksum[w] / wkn[w]; wv = wksq[w] / wkn[w] - wm * wm; if (wv < 0) wv = 0
    printf "K|%s|%d|%d|%.9f|%d|%d|%d|%d\n", wkfirst[w], wkd[w], wkn[w], wm, wkin[w] * 100 / wkn[w] + 0.5, wklo[w] * 100 / wkn[w] + 0.5, wkhi[w] * 100 / wkn[w] + 0.5, (wm > 0 ? 100 * sqrt(wv) / wm + 0.5 : 0) }
  for (w = 0; w <= 6; w++) if (dwn[w] > 0) printf "WD|%d|%d|%d|%d\n", w, dwd[w], dwn[w], dwi[w]
  printf "YS|%d|%d\n", gapn + 0, gaptot + 0
  for (t5 = 1; t5 <= 5 && t5 <= gapn; t5++) {                              # the five longest gaps
    bi = 0; for (i = 1; i <= gapn; i++) if (!(i in gused) && (bi == 0 || glen[i] > glen[bi])) bi = i
    gused[bi] = 1; printf "Y|%s|%d\n", gst[bi], glen[bi]
  }
  for (pt = 1; pt <= 4; pt++) if (xn[pt] > 0) {
    xm = xs[pt] / xn[pt]; xv = xq[pt] / xn[pt] - xm * xm; if (xv < 0) xv = 0; xd = sqrt(xv)
    printf "N|%d|%d|%.9f|%.9f|%d|%d|%d|%d|%d\n", pt, xn[pt], xm, xd, (xm > 0 ? 100 * xd / xm + 0.5 : 0), \
           xi[pt] * 100 / xn[pt] + 0.5, xl[pt] * 100 / xn[pt] + 0.5, xh[pt] * 100 / xn[pt] + 0.5, xr[pt] * 100 / xn[pt] + 0.5
  }
  for (i = 1; i <= nn; i++) {
    printf "T|%d|%s|%s|%s|%s|%s", i, (i in nat ? nat[i] : ""), (i in nhi ? nhi[i] : ""), (i in nlo ? nlo[i] : ""), (i in nht ? nht[i] : ""), (i in n2 ? n2[i] : "")
    for (k = 0; k <= 14; k++) printf "|%s", ((i, k) in nc ? nc[i, k] : "")
    printf "\n"
  }
  # --- patterns: the hour of the day at which the hourly mean of a date was above the high limit (PH) or below the low one (PL) on most dates
  if (nd >= 5) {
    for (hh = 0; hh < 24; hh++) {
      pn = 0; pk = 0; pq = 0
      for (i = 1; i <= nd; i++) { k = dord[i] SUBSEP hh
        if (mhc[k] >= 3) { pn++; m = mhs[k] / mhc[k]; if (m > hi) pk++; if (m < lo) pq++ } }
      if (pn >= 5) {
        if (pk > phk[0] || (pk == phk[0] && pk > 0 && pk * pn > phk[0] * phn[0])) { phk[0] = pk; phn[0] = pn; phh[0] = hh }
        if (pq > plk[0] || (pq == plk[0] && pq > 0 && pq * pn > plk[0] * pln[0])) { plk[0] = pq; pln[0] = pn; plh[0] = hh }
      }
    }
    if (phk[0] > 0) printf "PH|%d|%d|%d\n", phh[0], phn[0], phk[0]
    if (plk[0] > 0) printf "PL|%d|%d|%d\n", plh[0], pln[0], plk[0]
  }
  # --- heat map (SVG): every date x hour for a period of up to 31 days, otherwise weekday x hour; time in ranges by hour
  Wd = 720; hl = 62; hcw = (Wd - hl - 8) / 24; hch = 14; htop = 16
  nrow = (days <= 31 ? nd : 7)
  printf "HM|%d\n", htop + nrow * hch + 34
  for (hh = 0; hh <= 21; hh += 3) printf "HM|<text x=\"%.1f\" y=\"11\" font-size=\"10\" fill=\"#666\">%02d</text>\n", hl + hh * hcw, hh
  # Sharp cells, drawn without gaps. The numbers of every hour are in tooltips of transparent cells drawn on top.
  for (r = 1; r <= nrow; r++) {
    if (days <= 31) rk = dord[r]; else rk = (r % 7)                    # Monday .. Sunday = weekday 1 .. 6, 0
    for (hh = 0; hh < 24; hh++) {
      if (days <= 31) { c = mhc[rk, hh]; s = mhs[rk, hh] } else { c = wkc[rk, hh]; s = wks[rk, hh] }
      printf "HM|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"%s\"/>\n", hl + hh * hcw, htop + (r - 1) * hch, hcw, hch, (c > 0 ? heatcolor(s / c) : "#eee")
    }
  }
  for (r = 1; r <= nrow; r++) {
    if (days <= 31) { rk = dord[r]; lab = substr(rk, 9, 2) "-" substr(rk, 6, 2) }
    else { rk = (r % 7); lab = wdn[r] }
    printf "HM|<text x=\"%d\" y=\"%.1f\" font-size=\"10\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", hl - 4, htop + (r - 1) * hch + 11, lab
    for (hh = 0; hh < 24; hh++) {
      if (days <= 31) { c = mhc[rk, hh]; s = mhs[rk, hh]; tl = rk " " sprintf("%02d", hh) ":00" }
      else { c = wkc[rk, hh]; s = wks[rk, hh]; tl = lab " " sprintf("%02d", hh) ":00" }
      if (c > 0) printf "HM|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%s: %s %s, %d</title></rect>\n", hl + hh * hcw, htop + (r - 1) * hch, hcw, hch, tl, fv(s / c), unit, c
    }
  }
  lx = hl; ly = htop + nrow * hch + 8
  for (b = 1; b <= 7; b++) {
    printf "HM|<rect x=\"%d\" y=\"%d\" width=\"14\" height=\"10\" fill=\"%s\"/>\n", lx, ly, hcol[b]
    printf "HM|<text x=\"%d\" y=\"%d\" font-size=\"10\" fill=\"#444\">%s</text>\n", lx + 18, ly + 9, hlab[b]
    lx += 88
  }
  qh = 130; qt = 8; ql = 40; qbw = (720 - ql - 8) / 24
  for (g = 0; g <= 100; g += 25) {
    printf "HQ|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", ql, qt + qh * (100 - g) / 100, 712, qt + qh * (100 - g) / 100
    printf "HQ|<text x=\"%d\" y=\"%.1f\" font-size=\"10\" text-anchor=\"end\" fill=\"#666\">%d%%</text>\n", ql - 4, qt + qh * (100 - g) / 100 + 3, g
  }
  # The time in ranges by hour as a smooth stacked area: for every run of hours the five boundaries between the ranges are smooth curves through the
  # hourly shares (the ends of a run repeat its first and last hour), so the colours follow each other along the day; the edges are sharp (no blur).
  split("#a0151b #e5322d #2e9b4a #f0a020 #c76a00", qcol, " ")          # bottom to top: very low, low, in range, high, very high
  hh = 0
  while (hh < 24) {
    if (hn[hh] <= 0) { hh++; continue }
    s0 = hh; while (hh < 24 && hn[hh] > 0) hh++
    e0 = hh - 1; nkn = 0
    for (qk = s0 - 1; qk <= e0 + 1; qk++) {
      qh2 = (qk < s0 ? s0 : (qk > e0 ? e0 : qk)); nkn++
      KX[nkn] = (qk < s0 ? ql + s0 * qbw : (qk > e0 ? ql + (e0 + 1) * qbw : ql + qk * qbw + qbw / 2))
      qcum = 0
      for (qi = 0; qi <= 5; qi++) {
        if (qi > 0) qcum += hb[qh2, qi - 1] * 100 / hn[qh2]
        KC[nkn, qi] = qcum
        KY[nkn, qi] = qt + qh * (100 - qcum) / 100
      }
    }
    for (qi = 0; qi < 5; qi++) {                                           # one area per range, between two boundaries
      thick = 0; for (qk = 1; qk <= nkn; qk++) thick += KC[qk, qi + 1] - KC[qk, qi]
      if (thick < 0.05) continue
      for (qk = 1; qk <= nkn; qk++) { Mx[qk] = KX[qk]; My[qk] = KY[qk, qi + 1] }
      pts = smoothpath(nkn, "M")
      for (qk = 1; qk <= nkn; qk++) { Mx[qk] = KX[nkn + 1 - qk]; My[qk] = KY[nkn + 1 - qk, qi] }
      printf "HQ|<path d=\"%s %s Z\" fill=\"%s\"/>\n", pts, smoothpath(nkn, "L"), qcol[qi + 1]
    }
  }
  for (hh = 0; hh < 24; hh++) if (hn[hh] > 0)
    printf "HQ|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%02d:00: %d%% %s, %d%% %s, %d%% %s (%d)</title></rect>\n", ql + hh * qbw, qt, qbw - 1, qh, hh, \
           (hb[hh, 0] + hb[hh, 1]) * 100 / hn[hh] + 0.5, tbelow, hb[hh, 2] * 100 / hn[hh] + 0.5, tin, (hb[hh, 3] + hb[hh, 4]) * 100 / hn[hh] + 0.5, tabove, hn[hh]
  for (hh = 0; hh <= 21; hh += 3) printf "HQ|<text x=\"%.1f\" y=\"%d\" font-size=\"10\" text-anchor=\"middle\" fill=\"#666\">%02d:00</text>\n", ql + hh * qbw + qbw / 2, qt + qh + 14, hh
  printf "R|%d|%s|%d|%s\n", rise, risew, fall, fallw
  # --- daily-profile chart (SVG), y axis fixed to 40-300 mg/dL
  W = 720; Hh = 300; left = 46; top = 10; pw = W - left - 12; ph = Hh - top - 30
  printf "G|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  printf "G|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", left, yy(hi), pw, yy(lo) - yy(hi)
  for (g = 50; g <= 300; g += 50) {
    printf "G|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, yy(g), left + pw, yy(g)
    printf "G|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yy(g) + 4, fv(g)
  }
  for (hh = 0; hh <= 21; hh += 3)
    printf "G|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%02d:00</text>\n", xx(hh), Hh - 10, hh
  # The shading is a stack of 18 nested bands, from the 5-95% range in to the 47.5-52.5% one, every layer faintly transparent: where more of the
  # readings lie the layers add up, so the colour fades smoothly from the median outwards. Every band is a smooth curve through its hourly values.
  for (layer = 0; layer < 18; layer++) {
    lp = 5 + layer * 2.5
    for (hh = 0; hh < 24; hh++) if (hn[hh] >= 3) { LOW[hh] = pct(hh, lp); UP[hh] = pct(hh, 100 - lp) }
    hh = 0
    while (hh < 24) {
      if (hn[hh] < 3) { hh++; continue }
      s0 = hh; while (hh < 24 && hn[hh] >= 3) hh++
      e0 = hh - 1; if (e0 == s0) continue
      nm = 0; for (k = s0; k <= e0; k++) { nm++; Mx[nm] = xx(k); My[nm] = yy(UP[k]) }
      pts = smoothpath(nm, "M")                                              # along the upper edge, then back along the lower one
      nm = 0; for (k = e0; k >= s0; k--) { nm++; Mx[nm] = xx(k); My[nm] = yy(LOW[k]) }
      pts = pts " " smoothpath(nm, "L") " Z"
      printf "G|<path d=\"%s\" fill=\"#7fa9e6\" fill-opacity=\"0.12\"/>\n", pts
    }
  }
  # the numbers of every hour as a tooltip
  for (hh = 0; hh < 24; hh++) if (hn[hh] >= 3)
    printf "G|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%02d:00: %s %s, 25-75%%: %s-%s, 5-95%%: %s-%s (%d %s)</title></rect>\n", xx(hh) - pw / 48, top, pw / 24, ph, hh, tipmedian, fv(P50[hh]), fv(P25[hh]), fv(P75[hh]), fv(P5[hh]), fv(P95[hh]), hn[hh], tipreadings
  hh = 0
  while (hh < 24) {
    if (hn[hh] < 3) { hh++; continue }
    s0 = hh; while (hh < 24 && hn[hh] >= 3) hh++
    e0 = hh - 1
    nm = 0; for (k = s0; k <= e0; k++) { nm++; Mx[nm] = xx(k); My[nm] = yy(P50[k]) }
    if (e0 == s0) printf "G|<circle cx=\"%.1f\" cy=\"%.1f\" r=\"2.5\" fill=\"#1b4f9c\"/>\n", xx(s0), yy(P50[s0])
    else printf "G|<path d=\"%s\" fill=\"none\" stroke=\"#1b4f9c\" stroke-width=\"2\" stroke-linecap=\"round\"/>\n", smoothpath(nm, "M")
  }
}'

# WEEK_AWK: the weekly trend of the report (SVG elements, prefixed WK|): one stacked bar per week (Monday to Sunday) with the share of
# time below, in and above the range. Input: the K records "K|first date|days|readings|mean|%in|%below|%above|cv", -F'|'; -v mmol.
WEEK_AWK='
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
BEGIN { W = 720; H = 190; left = 40; top = 8; ph = 130 }
$1 == "K" { n++; fd[n] = $2; dd[n] = $3; nn[n] = $4; mean[n] = $5; pin[n] = $6; plo[n] = $7; phi[n] = $8; cv[n] = $9 }
END {
  if (n < 1) exit
  bw = (W - left - 8) / n
  for (g = 0; g <= 100; g += 25) {
    y = top + ph * (100 - g) / 100
    printf "WK|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, y, W - 8, y
    printf "WK|<text x=\"%d\" y=\"%.1f\" font-size=\"10\" text-anchor=\"end\" fill=\"#666\">%d%%</text>\n", left - 4, y + 3, g
  }
  for (i = 1; i <= n; i++) {
    x = left + (i - 1) * bw; y = top
    tot = plo[i] + pin[i] + phi[i]; if (tot <= 0) tot = 1
    hh = ph * phi[i] / tot; if (hh > 0) printf "WK|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"#f0a020\"/>\n", x, y, bw - 2, hh; y += hh
    hh = ph * pin[i] / tot; if (hh > 0) printf "WK|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"#2e9b4a\"/>\n", x, y, bw - 2, hh; y += hh
    hh = ph * plo[i] / tot; if (hh > 0) printf "WK|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"#e5322d\"/>\n", x, y, bw - 2, hh
    printf "WK|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%s (%d): %d%% %s, %d%% %s, %d%% %s; %s %s; CV %d%%; %d</title></rect>\n", x, top, bw - 2, ph, fd[i], dd[i], plo[i], tbelow, pin[i], tin, phi[i], tabove, fv(mean[i]), unit, cv[i], nn[i]
    printf "WK|<text x=\"%.1f\" y=\"%d\" font-size=\"10\" text-anchor=\"middle\" fill=\"#666\">%s-%s</text>\n", x + (bw - 2) / 2, top + ph + 14, substr(fd[i], 9, 2), substr(fd[i], 6, 2)
  }
}'
# --- Report ---
# Report: the chart of a day, the chart of the meals and the highlighting of the notes.

# DAY_AWK: the 24-hour chart of one day for the report (SVG elements, one per line, prefixed DC|). Input: the day's CSV log file;
# -v d=DATE; the marks (notes and sensor starts) come in the environment variable CGM_DAYMARK, one per line: "N|index|HH:MM|text"
# or "S|HH:MM". The readings are averaged in 5-minute buckets and the line breaks where there is a gap of over 30 minutes.
DAY_AWK='
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
function yy(v) { if (v < 40) v = 40; if (v > 300) v = 300; return top + ph * (300 - v) / 260 }
function xm(m) { return left + pw * m / 1440 }
function flush() {                           # one run of readings (no gap of more than 30 minutes): the area under it and the curve, both coloured by the glucose
  if (np > 1) {
    pth = smoothpath(np, "M")
    printf "DC|<path d=\"%s L%.1f,%.1f L%.1f,%.1f Z\" fill=\"url(#%s)\" fill-opacity=\"0.2\"/>\n", pth, Mx[np], yy(40), Mx[1], yy(40), gid
    printf "DC|<path d=\"%s\" fill=\"none\" stroke=\"url(#%s)\" stroke-width=\"2.2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>\n", pth, gid
  } else if (np == 1) printf "DC|<circle cx=\"%.1f\" cy=\"%.1f\" r=\"2.2\" fill=\"url(#%s)\"/>\n", Mx[1], My[1], gid
  np = 0 }
# gradstop(v, colour): a stop of the colour gradient at the glucose value v (the gradient runs from 300 mg/dL at the top to 40 at the bottom)
function gradstop(v, col) { return sprintf("<stop offset=\"%.4f\" stop-color=\"%s\"/>", (300 - v) / 260, col) }
BEGIN { W = 720; H = 256; left = 46; top = 24; pw = W - left - 12; ph = H - top - 30; FS = "," }
$1 == d { split($2, T, ":"); m = T[1] * 60 + T[2]; v = $3 + 0; if (v <= 0) next
  b = int(m / 5); bs[b] += v; bc[b]++ }
END {
  printf "DC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  printf "DC|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", left, yy(hi), pw, yy(lo) - yy(hi)
  for (g = 50; g <= 300; g += 50) {
    printf "DC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, yy(g), left + pw, yy(g)
    printf "DC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yy(g) + 4, fv(g)
  }
  for (hh = 0; hh <= 24; hh += 3) printf "DC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%02d:00</text>\n", xm(hh * 60), H - 10, hh
  # The colour of the curve follows the glucose: very high, high, in range, low and very low, melting into each other around the limits (a gradient
  # in the coordinates of the chart, so the line changes colour at the right height whatever the shape of the curve).
  tz = 6                                        # half the width, in mg/dL, of the blend around a limit
  printf "DC|<defs><linearGradient id=\"%s\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" y1=\"%.1f\" x2=\"0\" y2=\"%.1f\">", gid, yy(300), yy(40)
  printf "%s%s%s%s", gradstop(300, "#c76a00"), gradstop(250 + tz, "#c76a00"), gradstop(250 - tz, "#f0a020"), gradstop(hi + tz, "#f0a020")
  printf "%s%s%s%s", gradstop(hi - tz, "#2e9b4a"), gradstop(lo + tz, "#2e9b4a"), gradstop(lo - tz, "#e5322d"), gradstop(54 + tz, "#e5322d")
  printf "%s%s</linearGradient></defs>\n", gradstop(54 - tz, "#a0151b"), gradstop(40, "#a0151b")
  lastb = -99; np = 0
  for (b = 0; b < 288; b++) if (bc[b] > 0) {
    v = bs[b] / bc[b]
    if (b - lastb > 6) flush()
    np++; Mx[np] = xm(b * 5 + 2.5); My[np] = yy(v); lastb = b
  }
  flush()
  nmk = split(ENVIRON["CGM_DAYMARK"], mk, "\n")
  for (i = 1; i <= nmk; i++) if (mk[i] != "") {
    kind = substr(mk[i], 1, 1)
    if (kind == "N") { rest = substr(mk[i], 3); idx = substr(rest, 1, index(rest, "|") - 1); rest = substr(rest, index(rest, "|") + 1)
                       tm = substr(rest, 1, index(rest, "|") - 1); txt = substr(rest, index(rest, "|") + 1); col = "#666" }
    else { idx = "S"; tm = substr(mk[i], 3); txt = sensor; col = "#c76a00" }
    split(tm, T, ":"); x = xm(T[1] * 60 + T[2])
    if (kind == "N") printf "DC|<g class=\"nm\" data-k=\"%s-%s\">\n", gid, idx
    printf "DC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"%s\" stroke-dasharray=\"3 3\"/>\n", x, top, x, top + ph, col
    printf "DC|<circle cx=\"%.1f\" cy=\"%d\" r=\"7\" fill=\"%s\"><title>%s %s</title></circle>\n", x, top + 8, col, tm, txt
    printf "DC|<text x=\"%.1f\" y=\"%d\" font-size=\"9\" text-anchor=\"middle\" fill=\"#fff\">%s</text>\n", x, top + 11, idx
    if (kind == "N") printf "DC|</g>\n"
  }
}'

# render_day_chart DATE ID: the chart of one day (the log file of that date, its notes and the sensor starts) and the numbered notes.
# A few lines of script: hovering over a note number in a day chart highlights its text under the chart, and the other way round.
NOTE_HL_JS='<script>(function(){if(window.nhl)return;window.nhl=1;function m(e,on){var t=e.target.closest&&e.target.closest("[data-k]");if(!t)return;var k=t.getAttribute("data-k"),a=document.querySelectorAll("[data-k]");for(var i=0;i<a.length;i++)if(a[i].getAttribute("data-k")===k)a[i].classList[on?"add":"remove"]("hl")}document.addEventListener("mouseover",function(e){m(e,1)});document.addEventListener("mouseout",function(e){m(e,0)})})()</script>'

render_day_chart() {
  local date=$1 gid=$2 f marks="" i=0 nd nt nx list="" ln
  f="$LOG_DIR/${date:8:2}-${date:5:2}-${date:0:4}.log"
  [ -r "$f" ] || return 0
  while IFS=, read -r _ nd nt nx; do
    [ "$nd" = "$date" ] || continue
    i=$(( i + 1 )); marks="${marks}N|$i|$nt|$(html_esc "$nx")"$'\n'; list="$list<span class=\"ni\" data-k=\"$gid-$i\">$i $nt $(html_esc "$nx")</span>; "
  done <<<"$nrows"
  if [ -r "$LOG_DIR/events.csv" ]; then
    while IFS= read -r ln; do marks="${marks}S|$ln"$'\n'; done < <(awk -F, -v d="$date" '$4 == "sensor_start" && $2 == d { print $3 }' "$LOG_DIR/events.csv" 2>/dev/null)
  fi
  echo "<svg viewBox=\"0 0 720 256\" xmlns=\"http://www.w3.org/2000/svg\">"
  CGM_DAYMARK="$marks" LC_ALL=C awk -v d="$date" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" \
    -v sensor="$(html_esc "$T_REP_SENSOR_START")" -v gid="$gid" "$SMOOTH_AWK"$'\n'"$DAY_AWK" "$f" 2>/dev/null | sed 's/^DC|//'
  echo "<text x=\"41\" y=\"16\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">$UNIT_TXT</text></svg>"
  if [ -n "$list" ]; then
    echo "<p class=\"muted\">${list%; }</p>"
    if [ -z "${NOTE_HL_DONE:-}" ]; then echo "$NOTE_HL_JS"; NOTE_HL_DONE=1; fi       # the script once for the whole page, not once per chart
  fi
  return 0
}

# MEAL_AWK: the "change after a meal" chart of the report (SVG elements, prefixed MC|). Input: one line per meal note,
# "at|highest|minutes|after2h|word|c0|...|c14" (the readings every 15 minutes from 30 minutes before to 180 after the note), -F'|'.
# Every curve is the mean CHANGE from the glucose at the meal, so meals that started at different levels can be compared; there is
# one curve per meal word with at least two meals (up to six) and a thick black one for all meals.
MEAL_AWK='
function fdv(v,   t) { t = mmol ? sprintf("%+.1f", v / 18.0182) : sprintf("%+d", (v < 0 ? v - 0.5 : v + 0.5)); return (t == "+0" || t == "-0" || t == "+0.0" || t == "-0.0") ? "0" : t }
function xk(k) { return left + pw * k / 14 }
function yv(v) { return top + ph * (ymax - v) / (ymax - ymin) }
BEGIN { W = 720; H = 300; left = 46; top = 10; pw = W - left - 14; ph = 210
  split("#0b6fa4 #c76a00 #2e9b4a #8e44ad #16a085 #d35400", pal, " ") }
NF >= 20 && $1 != "" {
  w = tolower($5); if (!(w in seen)) { seen[w] = ++ng; gname[ng] = $5 }
  g = seen[w]; gn[g]++; an++
  for (k = 0; k <= 14; k++) { c = $(6 + k); if (c != "") { dl = c - $1; gs[g, k] += dl; gc[g, k]++; as[k] += dl; ac[k]++ } }
}
END {
  if (an < 3) exit
  ymin = 0; ymax = 0; nshow = 0
  for (g = 1; g <= ng; g++) if (gn[g] >= 2 && nshow < 6) { show[++nshow] = g }
  for (k = 0; k <= 14; k++) {
    if (ac[k] >= 2) { m = as[k] / ac[k]; if (m < ymin) ymin = m; if (m > ymax) ymax = m }
    for (i = 1; i <= nshow; i++) { g = show[i]; if (gc[g, k] >= 2) { m = gs[g, k] / gc[g, k]; if (m < ymin) ymin = m; if (m > ymax) ymax = m } }
  }
  ymin = (int(ymin / 20) - (ymin < 0 ? 1 : 0)) * 20 - 10; ymax = (int(ymax / 20) + 1) * 20 + 10
  if (ymax - ymin < 80) ymax = ymin + 80
  printf "MC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  step = ((ymax - ymin) > 200 ? 50 : ((ymax - ymin) > 100 ? 20 : 10))
  for (v = int(ymin / step) * step; v <= ymax; v += step) if (v >= ymin) {
    printf "MC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"%s\"/>\n", left, yv(v), left + pw, yv(v), (v == 0 ? "#888" : "#ddd")
    printf "MC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yv(v) + 4, fdv(v)
  }
  for (k = 0; k <= 14; k += 2) printf "MC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%d</text>\n", xk(k), top + ph + 16, (k - 2) * 15
  printf "MC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"#888\" stroke-dasharray=\"3 3\"/>\n", xk(2), top, xk(2), top + ph
  for (i = 1; i <= nshow; i++) {
    g = show[i]; pts = ""; tl = ""
    for (k = 0; k <= 14; k++) if (gc[g, k] >= 2) { m = gs[g, k] / gc[g, k]; pts = pts sprintf("%.1f,%.1f ", xk(k), yv(m)); tl = tl (tl == "" ? "" : ", ") fdv(m) }
    printf "MC|<polyline points=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.8\"><title>%s (%d): %s</title></polyline>\n", pts, pal[i], gname[g], gn[g], tl
    lx = left + (i - 1) * 118
    printf "MC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"%s\" stroke-width=\"2\"/>\n", lx, top + ph + 36, lx + 18, top + ph + 36, pal[i]
    printf "MC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s (%d)</text>\n", lx + 22, top + ph + 40, gname[g], gn[g]
  }
  pts = ""; tl = ""
  for (k = 0; k <= 14; k++) if (ac[k] >= 2) { m = as[k] / ac[k]; pts = pts sprintf("%.1f,%.1f ", xk(k), yv(m)); tl = tl (tl == "" ? "" : ", ") fdv(m) }
  printf "MC|<polyline points=\"%s\" fill=\"none\" stroke=\"#000\" stroke-width=\"3\"><title>%s (%d): %s</title></polyline>\n", pts, allname, an, tl
  lx = left + nshow * 118
  printf "MC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"#000\" stroke-width=\"3\"/>\n", lx, top + ph + 36, lx + 18, top + ph + 36
  printf "MC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s (%d)</text>\n", lx + 22, top + ph + 40, allname, an
}'
# --- Report ---
# Report: the notes (meals, patterns), the automatic reports and their notifications.

# auto_reports: with REPORT_AUTO on, saves a report of the week on Sunday evening (from 18:00) and, in the first days of a month, a report of the
# month that has just ended, into report/archive (named after the week or the month), and says so in a notification. It checks at
# most once an hour (cache/report.check) and writes a marker before it starts, so nothing is made twice; the report is built by a
# background job, so the refresh is not slowed down.
auto_reports() {
  (( REPORT_AUTO )) && [ -n "$LOG_DIR" ] || return 0
  local f="$CACHE_DIR/report.check" last dow hr week month pm py pmm
  state_load "$f" last
  (( NOW - last >= 3600 )) || return 0
  state_save "$f" "$NOW"
  read -r dow hr week month < <(date -r "$NOW" '+%u %H %G-W%V %Y-%m')
  if (( dow == 7 && 10#$hr >= 18 )) && [ "$(cat "$CACHE_DIR/report.week" 2>/dev/null)" != "$week" ]; then
    echo "$week" > "$CACHE_DIR/report.week" 2>/dev/null
    ( ( CGM_REPORT_SUMMARY="$CACHE_DIR/report.summary" CGM_REPORT_OUT="$BASE/report/archive/report-$week.html" CGM_REPORT_NO_OPEN=1 generate_report 7 ) >/dev/null 2>&1
      [ -s "$BASE/report/archive/report-$week.html" ] && show_note "$T_REP_AUTO_TITLE" "$(week_summary_text "$week")" ) </dev/null >/dev/null 2>&1 &
  fi
  py=${month%-*}; pmm=$(( 10#${month#*-} - 1 )); (( pmm == 0 )) && { pmm=12; py=$(( py - 1 )); }
  pm=$(printf '%04d-%02d' "$py" "$pmm")
  if [ "$(cat "$CACHE_DIR/report.month" 2>/dev/null)" != "$pm" ] && compgen -G "$LOG_DIR/??-${pm#*-}-${pm%-*}.log" >/dev/null; then
    echo "$pm" > "$CACHE_DIR/report.month" 2>/dev/null
    ( ( CGM_REPORT_OUT="$BASE/report/archive/report-$pm.html" CGM_REPORT_NO_OPEN=1 generate_report "$pm" ) >/dev/null 2>&1
      [ -s "$BASE/report/archive/report-$pm.html" ] && show_note "$T_REP_AUTO_TITLE" "$(tr_ "$T_REP_AUTO_MONTH" "m=$pm")" ) </dev/null >/dev/null 2>&1 &
  fi
  return 0
}

# auto_daily_summary: with DAILY_SUMMARY_ON (and logging), from DAILY_SUMMARY_HOUR on, once a day, a notification about the day so far from the log of the day:
# the time in range (GLUCOSE_LOW to GLUCOSE_HIGH), the lowest and the highest reading and the number of lows. Called for a fresh reading, so the day and the hour are
# those of that reading (d_iso, t_hm); cache/daily.summary holds the day (YYYYMMDD) it was made for. A day with fewer than 60 readings gets none.
auto_daily_summary() {
  (( DAILY_SUMMARY_ON )) && [ -n "$LOG_DIR" ] && [ -n "${d_iso:-}" ] && [ -n "${d_file:-}" ] || return 0
  local day=${d_iso//-/} done_day=0 n tir mn mx lows a b
  (( 10#${t_hm%%:*} >= DAILY_SUMMARY_HOUR )) || return 0
  state_load "$CACHE_DIR/daily.summary" done_day
  (( done_day == day )) && return 0
  state_save "$CACHE_DIR/daily.summary" "$day"
  read -r n tir mn mx lows < <(LC_ALL=C awk -F, -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
    $3 ~ /^[0-9]+$/ { v = $3 + 0; n++; if (v >= lo && v <= hi) ok++
      if (n == 1 || v < mn) mn = v; if (n == 1 || v > mx) mx = v
      if (v < lo) { if (!low) lows++; low = 1 } else low = 0 }
    END { printf "%d %d %d %d %d\n", n, (n ? 100 * ok / n + 0.5 : 0), mn, mx, lows }' "$LOG_DIR/$d_file.log" 2>/dev/null)
  [[ ${n:-} =~ ^[0-9]+$ ]] && (( n >= 60 )) || return 0
  fmt_into a "$mn"; fmt_into b "$mx"
  ( show_note "$T_DAILY_TITLE" "$(tr_ "$T_DAILY_MSG" "t=$tir" "a=$a" "b=$b" "u=$UNIT_TXT" "n=${lows:-0}")" ) </dev/null >/dev/null 2>&1 &
  return 0
}

# week_summary_text WEEK: the text of the notification about the weekly report: the time in range and its change from the week before, the low episodes
# and the mean, from the numbers the report left in cache/report.summary (just the plain message when there are none or the week had little data).
week_summary_text() {
  local f="$CACHE_DIR/report.summary" tir qir lows mean cov chg="" m
  if [ -r "$f" ]; then IFS='|' read -r tir qir lows mean cov < "$f"; rm -f "$f"; fi
  if [[ ${tir:-} =~ ^[0-9]+$ && ${lows:-} =~ ^[0-9]+$ && ${mean:-} =~ ^[0-9]+$ && ${cov:-} =~ ^[0-9]+$ ]] && (( cov >= 50 )); then
    if [[ $qir =~ ^[0-9]+$ ]]; then
      m=$(( tir - qir )); (( m > 0 )) && m="+$m"
      chg=$(tr_ "$T_REP_AUTO_CHANGE" "d=$m")
    fi
    fmt_into mean "$mean"
    tr_ "$T_REP_AUTO_WEEK_SUM" "w=$1" "t=$tir" "c=$chg" "n=$lows" "m=$mean" "u=$UNIT_TXT"
  else tr_ "$T_REP_AUTO_WEEK" "w=$1"; fi
}

# note_in_list TEXT LIST: succeeds when the note contains one of the words of LIST (";"-separated), ignoring case.
note_in_list() {
  local -a words=(); local w r=1 IFS=';'
  read -ra words <<<"$2"
  shopt -s nocasematch
  for w in "${words[@]}"; do
    w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && { r=0; break; }
  done
  shopt -u nocasematch
  return $r
}

# profile_marks NOTES: SVG ticks for the notes of the period under the daily profile, by time of day: one row for meals (MEAL_WORDS) and one for activity
# (ACTIVITY_WORDS); the legend names the rows that have a tick. Prints nothing when no note belongs to a row. The notes are only shown, never evaluated.
profile_marks() {
  local nd nt nx hh mm x10 xs t row_meal="" row_act="" leg="" lx=46 aw=${ACTIVITY_WORDS-$T_ACTIVITY_WORDS}
  [ -n "$1" ] || return 0
  while IFS=, read -r _ nd nt nx; do
    [[ $nt =~ ^([0-9]{2}):([0-9]{2})$ ]] || continue
    hh=$(( 10#${BASH_REMATCH[1]} )); mm=$(( 10#${BASH_REMATCH[2]} ))
    (( hh < 24 && mm < 60 )) || continue
    x10=$(( 460 + 6620 * (hh * 60 + mm) / 1440 )); xs="${x10%?}.${x10: -1}"
    t=$(html_esc "$nd $nt $nx")
    if is_meal_note "$nx"; then row_meal="$row_meal<line x1=\"$xs\" y1=\"298\" x2=\"$xs\" y2=\"304\" stroke=\"#d35400\" stroke-width=\"3\" stroke-opacity=\"0.6\"><title>$t</title></line>"$'\n'; fi
    if note_in_list "$nx" "$aw"; then row_act="$row_act<line x1=\"$xs\" y1=\"306\" x2=\"$xs\" y2=\"312\" stroke=\"#0b6fa4\" stroke-width=\"3\" stroke-opacity=\"0.6\"><title>$t</title></line>"$'\n'; fi
  done <<<"$1"
  [ -n "$row_meal$row_act" ] || return 0
  printf '%s%s' "$row_meal" "$row_act"
  if [ -n "$row_meal" ]; then leg="$leg<line x1=\"$lx\" y1=\"324\" x2=\"$((lx + 14))\" y2=\"324\" stroke=\"#d35400\" stroke-width=\"3\"/><text x=\"$((lx + 19))\" y=\"328\" font-size=\"11\" fill=\"#444\">$(html_esc "$T_REP_MARK_MEAL")</text>"$'\n'; lx=$(( lx + 120 )); fi
  if [ -n "$row_act" ]; then leg="$leg<line x1=\"$lx\" y1=\"324\" x2=\"$((lx + 14))\" y2=\"324\" stroke=\"#0b6fa4\" stroke-width=\"3\"/><text x=\"$((lx + 19))\" y=\"328\" font-size=\"11\" fill=\"#444\">$(html_esc "$T_REP_MARK_ACTIVITY")</text>"$'\n'; fi
  printf '%s' "$leg"
  return 0
}

# meal_words: the words that make a note a meal: MEAL_WORDS (the list of the language unless it is set) and the words added from the menu (MEAL_WORDS_EXTRA).
meal_words() {
  local base=${MEAL_WORDS-$T_MEAL_WORDS}
  if [ -z "$base" ]; then printf '%s' "${MEAL_WORDS_EXTRA:-}"
  else printf '%s' "$base${MEAL_WORDS_EXTRA:+;$MEAL_WORDS_EXTRA}"; fi
}

# is_meal_note TEXT: succeeds when the note contains one of the MEAL_WORDS (";"-separated, default from the translation),
# ignoring case (letters outside ASCII only where the system locale knows their case, so list both spellings if in doubt).
is_meal_note() {
  local -a words=(); local w r=1 IFS=';'
  read -ra words <<<"$(meal_words)"
  shopt -s nocasematch
  for w in "${words[@]}"; do
    w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && { r=0; MEAL_HIT=$w; break; }
  done
  shopt -u nocasematch
  return $r
}

# note_words NOTES: "N|epoch|word" for every note (the first word of its text, lower case; notes without a usable word are skipped).
# The rows are "epoch,date,time,text".
note_words() {
  awk -F, '$1 ~ /^[0-9]+$/ { split($4, tk, /[ \t]+/); w = tolower(tk[1]); sub(/[.,;:!?]+$/, "", w)
           if (length(w) >= 3 && length(w) <= 20 && w !~ /[|]/) print "N|" $1 "|" w "|" NR }' <<<"$1"
}

# pattern_note_lows NOTES OUT: "episodes word count": the word that starts the most notes written within 3 hours before a low episode
pattern_note_lows() {
  { note_words "$1"; grep '^E|' <<<"$2" | awk -F'|' '$6 ~ /^[0-9]+$/ && $6 > 0 { print "E|" $6 }'; } |
    awk -F'|' '$1 == "N" { nn++; ne[nn] = $2; nwd[nn] = $3 }
               $1 == "E" { te++; for (i = 1; i <= nn; i++) if (ne[i] <= $2 && $2 - ne[i] <= 10800 && !((nwd[i], te) in sn)) { sn[nwd[i], te] = 1; cnt[nwd[i]]++ } }
               END { for (w in cnt) if (cnt[w] > m || (cnt[w] == m && w < bw)) { m = cnt[w]; bw = w } print te + 0, (m > 0 ? bw : "-"), m + 0 }'
}

# pattern_note_rise NOTES OUT: "notes word rise": the word whose notes (at least 3) were followed by the biggest mean rise (the highest reading within
# 3 hours minus the reading at the note, in mg/dL)
pattern_note_rise() {
  { note_words "$1" | awk -F'|' '{ print "W|" $4 "|" $3 }'; grep '^T|' <<<"$2" | awk -F'|' '{ print "T|" $2 "|" $3 "|" $4 }'; } |
    awk -F'|' '$1 == "W" { wd[$2] = $3 }
               $1 == "T" && $3 ~ /^[0-9.]+$/ && $4 ~ /^[0-9.]+$/ && ($2 in wd) { c[wd[$2]]++; r[wd[$2]] += $4 - $3 }
               END { for (w in c) if (c[w] >= 3 && r[w] / c[w] > m) { m = r[w] / c[w]; bw = w; bc = c[w] } printf "%d %s %d\n", bc + 0, (bc > 0 ? bw : "-"), m + 0.5 }'
}
# --- Report ---
# Report: the rule-based analysis, the colours of the bars and the style sheet.

# report_analysis: the "Analysis and gentle suggestions" section at the bottom of the report: plain observations made by fixed
# rules from the numbers computed above (consensus targets: CV up to 36%, time in range 70% or more, below range under 4% and very
# low under 1%, above range under 25%), each with a general, non-binding idea. It reads the report's variables (it is called from
# generate_report) and prints HTML. Nothing here is advice about treatment, and none of it mentions doses: for those, the text
# sends the reader to the care team.
# an_add TEXT [VAR=VALUE...]: one observation of the report, a list item (items is the variable of report_analysis).
an_add() { items="$items<li>$(html_esc "$(tr_ "$@")")</li>"$'\n'; }

# an_basic: the variability, the time in range against 70% and the goal, the time below and above the range.
an_basic() {
  local d
  tbr=$(( pvl + plw )); tar=$(( phg + pvh ))
  if (( cv <= 36 )); then an_add "$T_AN_CV_OK" "cv=$cv"; else an_add "$T_AN_CV_HIGH" "cv=$cv"; fi
  if (( pir >= 70 )); then an_add "$T_AN_TIR_OK" "tir=$pir"; else an_add "$T_AN_TIR_LOW" "tir=$pir"; fi
  if (( TIR_TARGET > 0 && TIR_TARGET != 70 )); then
    if (( pir >= TIR_TARGET )); then an_add "$T_AN_GOAL_MET" "g=$TIR_TARGET" "tir=$pir"; else an_add "$T_AN_GOAL_MISS" "g=$TIR_TARGET" "tir=$pir" "d=$(( TIR_TARGET - pir ))"; fi
  fi
  (( tbr >= 4 || pvl >= 1 )) && an_add "$T_AN_TBR_HIGH" "tbr=$tbr" "vl=$pvl"
  (( tar >= 25 )) && an_add "$T_AN_TAR_HIGH" "tar=$tar"
}

# an_hours: when in the day it is highest, lowest and least predictable (hour-of-day medians and 5-95% spreads).
an_hours() {
  local c d
  # when in the day it is highest, lowest and least predictable (hour-of-day medians and 5-95% spreads)
  if (( $(grep -c '^H|' <<<"$out") >= 12 )); then
    local hi_h hi_v lo_h lo_v sp_h sp_lo sp_hi
    read -r hi_h hi_v lo_h lo_v sp_h sp_lo sp_hi < <(awk -F'|' '$1 == "H" {
        if (hi == "" || $6 > hv) { hi = $2; hv = $6 }
        if (lo == "" || $6 < lv) { lo = $2; lv = $6 }
        s = $8 - $4; if (sp == "" || s > sw) { sp = $2; sw = s; sl = $4; sh = $8 } }
      END { print hi, hv, lo, lv, sp, sl, sh }' <<<"$out")
    if (( hi_v - lo_v >= 15 )); then
      fmt_into hi_v "$hi_v"; fmt_into lo_v "$lo_v"; fmt_into sp_lo "$sp_lo"; fmt_into sp_hi "$sp_hi"
      printf -v hi_h '%02d' "$((10#$hi_h))"; printf -v lo_h '%02d' "$((10#$lo_h))"; printf -v sp_h '%02d' "$((10#$sp_h))"
      an_add "$T_AN_HOURS" "hh=$hi_h" "hv=$hi_v" "lh=$lo_h" "lv=$lo_v" "sh=$sp_h" "sl=$sp_lo" "sx=$sp_hi" "u=$u"
    fi
  fi
}

# an_weekday: the hardest day of the week (time in range by weekday, needs at least three of each).
an_weekday() {
  local a b d
  # the hardest day of the week (time in range by weekday, needs at least three of each)
  local wk_w wk_t wk_b wk_bt wk_d
  read -r wk_w wk_t wk_b wk_bt wk_d <<<"$(grep '^WD|' <<<"$out" | awk -F'|' '$3 >= 3 && $4 > 0 { v = 100 * $5 / $4; m++
        if (m == 1 || v < lo) { lo = v; lw = $2 } if (m == 1 || v > hi) { hi = v; hw = $2 } if (m == 1 || $3 < md) md = $3 }
      END { if (m < 5) print "-1 0 0 0 0"; else if (hi - lo >= 15) printf "%d %d %d %d %d\n", lw, lo + 0.5, hw, hi + 0.5, md }')"
  if [ "$wk_w" = -1 ]; then an_wd_short=1          # fewer than five weekdays have three days of readings: too short a period to say
  elif [ -n "$wk_d" ]; then
    local -a wdn; IFS=';' read -ra wdn <<<"$T_REP_WD_SHORT"
    an_add "$T_AN_WEEKDAY" "w=${wdn[$(( (wk_w + 6) % 7 ))]}" "a=$wk_t" "x=${wdn[$(( (wk_b + 6) % 7 ))]}" "b=$wk_bt" "n=$wk_d"
  fi
}

# an_night: night against day.
an_night() {
  # night against day
  local nm dm nt dt
  IFS='|' read -r _ _ _ nm _ _ nt _ <<<"$(grep -m1 '^N|1|' <<<"$out")"
  IFS='|' read -r _ _ _ dm _ _ dt _ <<<"$(grep -m1 '^N|2|' <<<"$out")"
  if [ -n "$nm" ] && [ -n "$dm" ]; then
    printf -v nm '%.0f' "$nm"; printf -v dm '%.0f' "$dm"
    if (( nm - dm >= 15 || dm - nm >= 15 )); then
      local nm_t dm_t; fmt_into nm_t "$nm"; fmt_into dm_t "$dm"
      if (( nm > dm )); then an_add "$T_AN_NIGHT_HIGHER" "nm=$nm_t" "dm=$dm_t" "u=$u" "nt=$nt" "dt=$dt"
      else an_add "$T_AN_NIGHT_LOWER" "nm=$nm_t" "dm=$dm_t" "u=$u" "nt=$nt" "dt=$dt"; fi
    fi
  fi
}

# an_weekend: weekends against weekdays.
an_weekend() {
  local d e
  # weekends against weekdays
  local wdc wdt wec wet
  IFS='|' read -r _ _ _ _ _ wdc wdt _ <<<"$(grep -m1 '^N|3|' <<<"$out")"
  IFS='|' read -r _ _ _ _ _ wec wet _ <<<"$(grep -m1 '^N|4|' <<<"$out")"
  if [ -n "$wdt" ] && [ -n "$wet" ]; then
    d=$(( wet - wdt )); e=$(( wec - wdc ))
    if (( d >= 10 || d <= -10 || e >= 5 || e <= -5 )); then an_add "$T_AN_WEEKEND" "wdt=$wdt" "wet=$wet" "wdc=$wdc" "wec=$wec"; fi
  fi
}

# an_lowtime: whether the low episodes cluster at one time of the day.
an_lowtime() {
  local a b c d
  # do the low episodes cluster at one time of the day?
  read -r a b c < <(awk -F'|' '$1 == "E" { h = substr($2, 12, 2) + 0; k[h]++; t++ } END { for (h in k) if (k[h] > m || (k[h] == m && h < bh)) { m = k[h]; bh = h } print t + 0, m + 0, bh + 0 }' <<<"$out")
  if (( a >= 3 && b >= 2 && b * 100 / a >= 40 )); then printf -v c '%02d' "$c"; an_add "$T_AN_LOWS_TIME" "k=$b" "c=$a" "h=$c"; fi
}

# an_patterns: repeating highs and lows at one time of the day.
an_patterns() {
  local d
  # repeating highs and lows at one time of the day
  local pl pn pk
  IFS='|' read -r _ pl pn pk <<<"$(grep -m1 '^PH|' <<<"$out")"
  if [[ $pk =~ ^[0-9]+$ ]] && (( pn >= 5 && pk * 100 / pn >= 60 )); then printf -v pl '%02d' "$pl"; an_add "$T_AN_PAT_HIGH" "h=$pl" "k=$pk" "n=$pn"; fi
  pk=""; IFS='|' read -r _ pl pn pk <<<"$(grep -m1 '^PL|' <<<"$out")"
  if [[ $pk =~ ^[0-9]+$ ]] && (( pn >= 5 && pk * 100 / pn >= 40 )); then printf -v pl '%02d' "$pl"; an_add "$T_AN_PAT_LOW" "h=$pl" "k=$pk" "n=$pn"; fi
}

# an_notes: what the notes have in common with the lows (a note within 3 hours before a low episode) and with the rises (the first word of the note).
an_notes() {
  local a c
  # what the notes have in common with the lows (a note within 3 hours before a low episode) and with the rises (the first word of the note)
  if [ -n "$nrows" ]; then
    local nw nk nc nr nn2
    read -r nc nw nk <<<"$(pattern_note_lows "$nrows" "$out")"
    if (( nc >= 3 && nk >= 2 && nk * 100 / nc >= 50 )) && [ "$nw" != - ]; then an_add "$T_AN_PAT_NOTE_LOWS" "k=$nk" "c=$nc" "w=$nw"; fi
    read -r nn2 nw nr <<<"$(pattern_note_rise "$nrows" "$out")"
    if (( nn2 >= 3 && nr >= 50 )) && [ "$nw" != - ]; then fmt_into nr "$nr"; an_add "$T_AN_PAT_NOTE_RISE" "w=$nw" "n=$nn2" "r=$nr" "u=$u"; fi
  fi
}

# an_meals: the meals, when the notes allow an "After meals" section.
an_meals() {
  # meals (when the notes allow an "After meals" section)
  if [ -n "${meal_n:-}" ]; then
    local mr=${meal_rise_mg:-0}; (( mr < 0 )) && mr=$(( -mr )); fmt_into mr "$mr"
    if (( ${meal_rise_mg:-0} >= 50 )); then an_add "$T_AN_MEALS_HIGH" "r=$mr" "u=$u" "t=$m_hit" "m=$meal_n"
    else an_add "$T_AN_MEALS_OK" "r=$mr" "u=$u" "t=$m_hit" "m=$meal_n"; fi
  fi
}

# an_trend: the change against the previous period.
an_trend() {
  local d e
  # against the previous period
  if [ -n "${pline:-}" ] && (( ${qcov:-0} >= 50 )); then
    d=$(( pir - qir )); e=$(( cv - qcv ))
    (( d >= 3 )) && an_add "$T_AN_TREND_TIR_UP" "d=$d"
    (( d <= -3 )) && an_add "$T_AN_TREND_TIR_DOWN" "d=$(( -d ))"
    (( e <= -3 )) && an_add "$T_AN_TREND_CV_DOWN" "d=$(( -e ))"
    (( e >= 3 )) && an_add "$T_AN_TREND_CV_UP" "d=$e"
  fi
}

report_analysis() {
  local items="" tbr tar an_wd_short=0
  echo "<h2>$(html_esc "$T_REP_AN")</h2>"
  if (( cov < 30 )); then echo "<p>$(html_esc "$(tr_ "$T_AN_FEWDATA" "c=$cov")")</p>"; return 0; fi
  echo "<p class=\"muted\">$(html_esc "$T_REP_AN_INTRO")</p>"
  an_basic
  an_hours
  an_weekday
  an_night
  an_weekend
  an_lowtime
  an_patterns
  an_notes
  an_meals
  an_trend
  echo "<ul>"; printf '%s' "$items"; echo "</ul>"
  (( an_wd_short )) && echo "<p class=\"muted\">$(html_esc "$T_AN_HINT_WEEKDAY")</p>"
  return 0
}

# fade_bg "COLOUR ..." VALUE...: the CSS gradient of a segmented bar whose neighbouring colours melt into each other. Each segment keeps its own
# colour over most of its width and blends into the next one over at most 3% of the bar (1.5% on each side of the boundary); a segment with
# a value of 0 is skipped, so the colours that meet are the ones that really are next to each other. The colours are CSS variables, so the
# theme still applies.
fade_bg() {
  local cols=$1; shift
  awk -v cols="$cols" -v vals="$*" 'BEGIN {
    n = split(cols, c, " "); split(vals, p, " "); S = 0; for (i = 1; i <= n; i++) S += p[i]
    if (S <= 0) { print "none"; exit }
    pos = 0; out = ""; lastend = 0
    for (i = 1; i <= n; i++) if (p[i] > 0) {
      w = p[i] * 100 / S; mid = pos + w / 2; t = (w / 2 < 1.5 ? w / 2 : 1.5); pl = w / 2 - t
      if (out == "" && mid - pl > 0.05) out = c[i] " 0%"
      out = out (out == "" ? "" : ", ") sprintf("%s %.2f%%", c[i], mid - pl)
      if (pl > 0.01) out = out sprintf(", %s %.2f%%", c[i], mid + pl)
      last = c[i]; lastend = mid + pl; pos += w
    }
    if (lastend < 99.95) out = out ", " last " 100%"
    printf "linear-gradient(to right, %s)", out }'
}

# report_css: the style sheet of the report. Every colour is a CSS variable: the light palette is the default, the dark one is set on
# <html data-theme="dark"> (REPORT_THEME=dark) or, for data-theme="auto", when the browser asks for a dark page (the system's
# appearance); printing is always light. The charts keep their fixed colours in the markup (fill="#2e9b4a" ...), and the rules at the end
# map each of them to a variable, so a theme only has to change variables. A test checks that every colour of the markup has a rule.
report_css() {
  local light='--bg:#f7f0e6;--fg:#3a2a1e;--fg2:#58422f;--muted:#7a6350;--border:#d8c6ae;--rowline:#e8dccb;--th:#ebdfcd;--cardb:#d8c6ae;--plot:#fbf6ee;--grid:#dccdb8;--axis:#7a6350;--zero:#9b856d;--band:#e5ebd5;--nodata:#e9dfd0;--line:#6f4220;--line2:#8a5528;--b2575:#c79a6b;--vlow:#a0151b;--low:#e5322d;--in:#2e9b4a;--high:#f0a020;--vhigh:#c76a00;--heat3:#8fd19e;--heat4:#4fb76a;--rff:#3b6fb6;--rf:#9db9e0;--rs:#d6cbbd;--rr:#f2c28b;--rrf:#d9822b;--m1:#0b6fa4;--m4:#8e44ad;--m5:#16a085;--m6:#d35400;--onmark:#fff;--bartext:#fff;--seg1:#3a2a1e;--seg2:#1b1f27;--bad:#c0392b'
  local dark='--bg:#1e1610;--fg:#eadccb;--fg2:#cdb9a2;--muted:#a8917a;--border:#3d2e22;--rowline:#2c2118;--th:#2a1f16;--cardb:#3d2e22;--plot:#261c14;--grid:#352a1f;--axis:#a8917a;--zero:#7d6852;--band:#2b3322;--nodata:#2b2218;--line:#e0a96d;--line2:#e8b985;--b2575:#b07a45;--vlow:#b3263a;--low:#ee6a6a;--in:#3fbf75;--high:#f0b24a;--vhigh:#e0823a;--heat3:#2d5f47;--heat4:#3a8a62;--rff:#4f84e8;--rf:#86a9ee;--rs:#4a3d31;--rr:#f2b987;--rrf:#e8873b;--m1:#5aa9e6;--m4:#b48ae8;--m5:#4fd1c5;--m6:#f27c5a;--onmark:#1e1610;--bartext:#14100b;--seg1:#eadccb;--seg2:#1b1f27;--bad:#ff8080'
  cat <<EOF
:root{$light}
html[data-theme=dark]{color-scheme:dark;$dark}
@media (prefers-color-scheme: dark){html[data-theme=auto]{color-scheme:dark;$dark}}
body{font:14px -apple-system,Helvetica,Arial,sans-serif;margin:24px auto;max-width:780px;color:var(--fg);background:var(--bg);padding:0 12px}
h1{font-size:22px;margin-bottom:2px}h2{font-size:16px;margin:26px 0 8px;border-bottom:1px solid var(--border);padding-bottom:3px}h3{font-size:14px;margin:14px 0 4px}h3 small{font-weight:normal;color:var(--muted)}
.muted{color:var(--muted);font-size:12px}table{border-collapse:collapse;width:100%}td,th{padding:3px 8px;text-align:right;border-bottom:1px solid var(--rowline)}
th{background:var(--th)}td:first-child,th:first-child{text-align:left}.cards{display:flex;flex-wrap:wrap;gap:10px}
.card{border:1px solid var(--cardb);border-radius:6px;padding:8px 12px;min-width:120px}.card b{display:block;font-size:20px}
.bar{display:flex;height:26px;border-radius:4px;overflow:hidden;margin:6px 0}.bar div{color:var(--bartext);font-size:11px;text-align:center;line-height:26px}
.bar.fade div{background:transparent!important}.bar,.legend i{-webkit-print-color-adjust:exact;print-color-adjust:exact}
.legend span{display:inline-block;margin-right:12px;font-size:12px}.legend i{display:inline-block;width:10px;height:10px;margin-right:4px}
.goal{display:flex;align-items:center;gap:10px;margin:4px 0}.goalbar{width:160px;height:8px;border-radius:4px;background:var(--rowline);overflow:hidden;flex:none}.goalbar i{display:block;height:100%}.goalbar i.met{background:var(--in)}.goalbar i.todo{background:var(--high)}
svg{width:100%;height:auto}
.footer{margin-top:18px;border-top:1px solid var(--border);padding-top:6px}.footer a{color:var(--muted)}
.nm{cursor:pointer}.nm.hl circle{stroke:var(--fg);stroke-width:2.5}.nm.hl line{stroke-width:2}.ni{cursor:default;border-radius:3px}.ni.hl{background:var(--th);color:var(--fg);outline:1px solid var(--border)}
svg [fill="#fafafa"]{fill:var(--plot)}svg [fill="#dff3e1"]{fill:var(--band)}svg [fill="#eee"]{fill:var(--nodata)}svg [fill="#666"]{fill:var(--axis)}svg [fill="#444"]{fill:var(--fg2)}svg [fill="#fff"]{fill:var(--onmark)}
svg [fill="#000"]{fill:var(--fg)}svg [stroke="#000"]{stroke:var(--fg)}svg [stroke="#ddd"]{stroke:var(--grid)}svg [stroke="#666"]{stroke:var(--axis)}svg [stroke="#888"]{stroke:var(--zero)}
svg [fill="#7fa9e6"]{fill:var(--b2575)}svg [stroke="#1b4f9c"]{stroke:var(--line)}svg [stroke="#2563b0"]{stroke:var(--line2)}
svg [fill="#a0151b"],.bar [style*="background:#a0151b"],.legend [style*="background:#a0151b"]{fill:var(--vlow);background:var(--vlow)!important}
svg [fill="#e5322d"],[style*="background:#e5322d"]{fill:var(--low);background:var(--low)!important}
svg [fill="#2e9b4a"],[style*="background:#2e9b4a"]{fill:var(--in);background:var(--in)!important}
svg [stroke="#2e9b4a"]{stroke:var(--in)}
svg [fill="#f0a020"],[style*="background:#f0a020"]{fill:var(--high);background:var(--high)!important}
svg [fill="#c76a00"],[style*="background:#c76a00"]{fill:var(--vhigh);background:var(--vhigh)!important}
svg [stroke="#c76a00"]{stroke:var(--vhigh)}
svg [fill="#8fd19e"]{fill:var(--heat3)}svg [fill="#4fb76a"]{fill:var(--heat4)}
svg [stop-color="#a0151b"]{stop-color:var(--vlow)}svg [stop-color="#e5322d"]{stop-color:var(--low)}svg [stop-color="#2e9b4a"]{stop-color:var(--in)}svg [stop-color="#f0a020"]{stop-color:var(--high)}svg [stop-color="#c76a00"]{stop-color:var(--vhigh)}
[style*="background:#3b6fb6"]{background:var(--rff)!important}[style*="background:#9db9e0"]{background:var(--rf)!important}[style*="background:#cfcfcf"]{background:var(--rs)!important}
[style*="background:#f2c28b"]{background:var(--rr)!important}[style*="background:#d9822b"]{background:var(--rrf)!important}
svg [stroke="#0b6fa4"]{stroke:var(--m1)}svg [stroke="#8e44ad"]{stroke:var(--m4)}svg [stroke="#16a085"]{stroke:var(--m5)}svg [stroke="#d35400"]{stroke:var(--m6)}
[style*="background:#cfcfcf"]{color:var(--seg1)!important}[style*="background:#9db9e0"],[style*="background:#f2c28b"]{color:var(--seg2)!important}
[style*="color:#2e9b4a"]{color:var(--in)!important}[style*="color:#c0392b"]{color:var(--bad)!important}
@media print{html[data-theme]{color-scheme:light;$light}body{margin:0;max-width:none;font-size:12px}h2{break-after:avoid}table,svg,.cards,.bar{break-inside:avoid}.card{border-color:#999}}
EOF
}
# --- Report ---
# Report: the period, the metadata for the footer, the clean-up and the browser for the PDF.

# report_head TITLE: the start of a page of the reports: the document type, the style sheet (light, dark or both, as REPORT_THEME says) and the heading.
report_head() {
  local cs="light dark"; [ "$REPORT_THEME" = light ] && cs=light; [ "$REPORT_THEME" = dark ] && cs=dark
  echo "<!DOCTYPE html><html data-theme=\"$REPORT_THEME\"><head><meta charset=\"utf-8\"><meta name=\"color-scheme\" content=\"$cs\">"
  echo "<title>$(html_esc "$1")</title>"
  echo "<style>"; report_css; echo "</style></head><body>"
  echo "<h1>$(html_esc "$1")</h1>"
}

# report_period ARG: sets the period of a report from its argument (globals, read by generate_report):
#   N                         the last N days (1-365); the previous period is the N days before them
#   YYYY-MM-DD..YYYY-MM-DD    from the first date to the last one, both included
#   YYYY-MM, month, last-month   a calendar month (month = this one so far); compared with the month before it
# P_S, P_E: the period as [start, end) epochs (P_E = 0: open ended); P_PS: start of the previous period (it ends at P_S);
# P_DAYS: its length in days; P_HRS / P_PHRS: hours a full coverage would have (the current period only up to now);
# P_TAG: the file name part; P_A / P_B: the dates to show (empty for "the last N days"). Fails for an invalid argument.
report_period() {
  local arg=$1 a b y m
  P_A=""; P_B=""; P_E=0
  if [[ $arg =~ ^[0-9]{1,3}$ ]] && (( 10#$arg >= 1 && 10#$arg <= 365 )); then
    P_DAYS=$(( 10#$arg )); P_S=$(( NOW - P_DAYS * 86400 )); P_PS=$(( NOW - 2 * P_DAYS * 86400 )); P_TAG="${P_DAYS}d"
    P_HRS=$(( P_DAYS * 24 )); P_PHRS=$P_HRS; return 0
  fi
  case $arg in
    month) arg=$(date -r "$NOW" +%Y-%m) ;;
    last-month) y=$(date -r "$NOW" +%Y); m=$(date -r "$NOW" +%m); m=$(( 10#$m - 1 )); (( m == 0 )) && { m=12; y=$(( y - 1 )); }; arg=$(printf '%04d-%02d' "$y" "$m") ;;
  esac
  if [[ $arg =~ ^([0-9]{4})-(0[1-9]|1[0-2])$ ]]; then
    y=${BASH_REMATCH[1]}; m=${BASH_REMATCH[2]}
    a="$y-$m-01"; P_TAG="$y-$m"
    if (( 10#$m == 12 )); then b="$(( y + 1 ))-01-01"; else b=$(printf '%04d-%02d-01' "$y" $(( 10#$m + 1 ))); fi
    P_S=$(date -j -f '%Y-%m-%d %H:%M:%S' "$a 00:00:00" +%s 2>/dev/null) || return 1
    P_E=$(date -j -f '%Y-%m-%d %H:%M:%S' "$b 00:00:00" +%s 2>/dev/null) || return 1
    if (( 10#$m == 1 )); then y=$(( y - 1 )); m=12; else m=$(printf '%02d' $(( 10#$m - 1 ))); fi
    P_PS=$(date -j -f '%Y-%m-%d %H:%M:%S' "$y-$m-01 00:00:00" +%s 2>/dev/null) || return 1
    P_A=$a; P_B=$(date -r $(( P_E - 86400 )) +%Y-%m-%d)
  elif [[ $arg =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2})\.\.([0-9]{4}-[0-9]{2}-[0-9]{2})$ ]]; then
    P_A=${BASH_REMATCH[1]}; P_B=${BASH_REMATCH[2]}; P_TAG="${P_A}_${P_B}"
    P_S=$(date -j -f '%Y-%m-%d %H:%M:%S' "$P_A 00:00:00" +%s 2>/dev/null) || return 1
    P_E=$(date -j -f '%Y-%m-%d %H:%M:%S' "$P_B 00:00:00" +%s 2>/dev/null) || return 1
    [ "$(date -r "$P_S" +%Y-%m-%d 2>/dev/null)" = "$P_A" ] && [ "$(date -r "$P_E" +%Y-%m-%d 2>/dev/null)" = "$P_B" ] || return 1   # no 2026-02-31
    P_E=$(( P_E + 86400 ))                                                  # the last date is included
    (( P_E > P_S && P_E - P_S <= 366 * 86400 )) || return 1
    P_PS=$(( P_S - (P_E - P_S) ))
  else return 1; fi
  P_DAYS=$(( (P_E - P_S + 43200) / 86400 )); (( P_DAYS >= 1 )) || P_DAYS=1
  local eff=$P_E; (( eff > NOW )) && eff=$NOW; (( eff > P_S )) || eff=$(( P_S + 3600 ))
  P_HRS=$(( (eff - P_S) / 3600 )); (( P_HRS >= 1 )) || P_HRS=1
  P_PHRS=$(( (P_S - P_PS) / 3600 ))
  return 0
}

# plugin_meta TAG: the value of "# <xbar.TAG>value</xbar.TAG>" in the header of this script (empty when the script cannot be read).
plugin_meta() {
  local l v
  [ -r "$SELF" ] || return 0
  while IFS= read -r l; do
    case $l in "# <xbar.$1>"*"</xbar.$1>") v=${l#"# <xbar.$1>"}; printf '%s' "${v%"</xbar.$1>"}"; return 0 ;; esac
  done < <(head -n 20 "$SELF" 2>/dev/null)
}

# report_footer: the last line of a report, from the metadata in the header: the name, version and codename of the plugin, its author and the
# address of the project.
report_footer() {
  local name ver code author url what
  name=$(plugin_meta title); ver=$(plugin_meta version); code=$(plugin_meta codename); author=$(plugin_meta author); url=$(plugin_meta abouturl)
  ver=${ver#v}; : "${name:=cgm-librelinkup-swiftbar}" "${ver:=$VERSION}"
  what="$name v$ver"; [ -n "$code" ] && what="$what "'“'"$code"'”'
  printf '<p class="muted footer">%s' "$(html_esc "$(tr_ "$T_REP_FOOTER" "p=$what" "a=${author:-?}")")"
  if [[ $url =~ ^https://[A-Za-z0-9./_-]+$ ]]; then printf ' &middot; <a href="%s">%s</a>' "$url" "$url"; fi
  echo "</p>"
}

# clean_report_tmp: removes what an interrupted report, export or PDF left behind (temporary files and profile folders older than an hour).
clean_report_tmp() {
  find "$BASE/report" "$BASE/export" -maxdepth 2 -name '*.tmp.*' -mmin +60 -delete 2>/dev/null
  find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'cgmpdf.*' -mmin +60 -exec rm -rf {} + 2>/dev/null
  return 0
}

# find_pdf_browser: sets PDF_BIN to the browser that makes the PDFs (PDF_BROWSER, or the first Chromium-based one in /Applications); empty when none.
find_pdf_browser() {
  local c; PDF_BIN=""
  if [ -n "$PDF_BROWSER" ] && [[ $PDF_BROWSER == /* ]] && [ -x "$PDF_BROWSER" ]; then PDF_BIN=$PDF_BROWSER; return 0; fi
  for c in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" \
           "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" "/Applications/Chromium.app/Contents/MacOS/Chromium"; do
    [ -x "$c" ] && { PDF_BIN=$c; return 0; }
  done
  return 0
}
# --- Report ---
# Report: the page, section after section (generate_report, report_prepare, report_html and the report_sec_* functions).

# report_prepare ARG: the period, the files, the numbers from the log (one awk) and the file name, into the variables of generate_report: one function for each step.
# Status: 0 = ready, 1 = a mistake (said on stderr), 2 = the dialog for a custom range was cancelled.
report_prepare() {
  report_choose_period "${1:-}" || return $?
  report_find_files || return 1
  report_read_notes
  report_run_awk
  report_parse_records
  report_destination || return 1
}

# report_choose_period ARG: the period of the report (ARG, or the dates asked for in a dialog) into days, custom and the P_* variables.
report_choose_period() {
  if [ "${1:-}" = ask ]; then          # Reports -> Custom range: a dialog asks for the dates
    local first; first=$(date -r "$NOW" +%Y-%m-01)
    set -- "$(note_dialog "$T_REP_ASK_PROMPT" "$T_REP_ASK_TITLE" "$first..$(date -r "$NOW" +%Y-%m-%d)" | tr -d '[:space:]')" || return 2
    [ -n "$1" ] || return 2
    report_period "$1" || { echo "$T_REP_ASK_BAD" >&2; osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_REP_ASK_BAD" >/dev/null 2>&1; return 1; }
  fi
  meal_rise_mg=0 meal_n="" custom=0
  files=()
  if ! report_period "$1"; then
    [ -n "$1" ] && echo "unknown period '$1' (use DAYS, YYYY-MM-DD..YYYY-MM-DD, YYYY-MM, month or last-month): using 14 days" >&2
    report_period 14
  fi
  days=$P_DAYS; [ -n "$P_A" ] && custom=1
  return 0
}

# report_find_files: the log files of the period and of the one before it, and the times that bound them.
report_find_files() {
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_REP_NOLOG" >&2; return 1; fi
  t0=$(date -r "$P_S" '+%Y-%m-%d %H:%M' 2>/dev/null) || return 1
  t1=$(date -r "$P_PS" '+%Y-%m-%d %H:%M' 2>/dev/null) || return 1     # start of the previous period
  tend=""; (( P_E > 0 )) && tend=$(date -r "$P_E" '+%Y-%m-%d %H:%M' 2>/dev/null)
  if (( custom )); then
    # the log files are named dd-mm-yyyy.log: take those of the two periods (and a day on each side for the time zone)
    lo_key=$(date -r $(( P_PS - 86400 )) +%Y%m%d); hi_key=$(date -r $(( P_E + 86400 )) +%Y%m%d)
    for f in "$LOG_DIR"/*.log; do
      [ -e "$f" ] || continue; key=${f##*/}; key="${key:6:4}${key:3:2}${key:0:2}"
      [[ $key =~ ^[0-9]{8}$ ]] && [[ $key > $lo_key || $key == "$lo_key" ]] && [[ $key < $hi_key || $key == "$hi_key" ]] && files+=("$f")
    done
  else
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -$(( 2 * days + 2 )) 2>/dev/null)
  fi
  return 0
}

# report_read_notes: the notes of the period (oldest first, at most the last 100) and the sensor starts, and the texts the charts need.
report_read_notes() {
  mm=0; [ "$GLUCOSE_UNIT" = mmol ] && mm=1
  # The texts that go into the charts through awk are escaped first: a translation file is untrusted, and so is any text that ends up in an
  # SVG title (the weekday names are joined with "|", which load_lang_text removes from every text, so it cannot occur inside a name).
  e_below=$(html_esc "$T_REP_HQ_BELOW"); e_in=$(html_esc "$T_REP_HQ_IN"); e_above=$(html_esc "$T_REP_HQ_ABOVE")
  e_tipm=$(html_esc "$T_REP_TIP_MEDIAN"); e_tipr=$(html_esc "$T_REP_TIP_READINGS"); e_wd=$(html_esc "${T_REP_WD_SHORT//;/|}")
  # notes of the period (notes.csv: epoch,date,time,text), oldest first, at most the last 100; awk gets their epochs
  nf="$LOG_DIR/notes.csv" nrows="" nepochs="" nend_ep=$NOW; (( P_E > 0 && P_E < NOW )) && nend_ep=$(( P_E - 1 ))
  [ -r "$nf" ] && nrows=$(awk -F, -v t="$P_S" -v n="$nend_ep" \
    'length($1) >= 9 && $1 ~ /^[0-9]+$/ && $1 + 0 >= t && $1 + 0 <= n { print }' "$nf" 2>/dev/null | sort -t, -k1,1n | tail -n 100)
  [ -n "$nrows" ] && nepochs=$(cut -d, -f1 <<<"$nrows")
  # sensor starts (events.csv), oldest first, for the "sensor by sensor" table
  sensors=""
  [ -r "$LOG_DIR/events.csv" ] && sensors=$(awk -F, '$4 == "sensor_start" && length($1) >= 9 && $1 ~ /^[0-9]+$/ { print $1 }' "$LOG_DIR/events.csv" 2>/dev/null | sort -n | uniq)
  sensor_labels=""
  while IFS= read -r se; do [ -n "$se" ] && sensor_labels="$sensor_labels$(date -r "$se" +%Y-%m-%d 2>/dev/null)"$'\n'; done <<<"$sensors"
  return 0
}

# report_run_awk: the numbers of the period, from the log, with one awk (out holds its records).
report_run_awk() {
  if (( ${#files[@]} )); then
    out=$(cat "${files[@]}" 2>/dev/null | sort -t, -k1,1 -k2,2 -k5,5n | CGM_NOTES="$nepochs" CGM_SENSORS="$sensors" CGM_SENSOR_LABELS="$sensor_labels" LC_ALL=C awk -F, -v thr="$t0" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" \
          -v mmol="$mm" -v unit="$UNIT_TXT" -v tbelow="$e_below" -v tin="$e_in" -v tabove="$e_above" -v tipmedian="$e_tipm" -v tipreadings="$e_tipr" -v wdnames="$e_wd" -v nstart="$NIGHT_START" -v nend="$NIGHT_END" -v narlo="$NARROW_LOW" -v narhi="$NARROW_HIGH" -v days="$days" -v hrs="$P_HRS" -v phrs="$P_PHRS" -v thr2="$t1" -v thre="$P_S" -v thre2="$P_PS" -v thend="$P_E" -v thrend="$tend" \
          "$SMOOTH_AWK"$'\n'"$REPORT_AWK" 2>/dev/null)
  else out=""; fi

  return 0
}

# report_parse_records: the summary and the rates records of out.
report_parse_records() {
  # --- parse the summary and the rates records
  have=0 rise="" risew="" fall="" fallw=""
  sline=$(grep -m1 '^S|' <<<"$out"); [ -n "$sline" ] && have=1
  IFS='|' read -r k n mean sd cv mn mx pvl plw pir phg pvh gmi cov _ nar gri <<<"$sline"
  rline=$(grep -m1 '^R|' <<<"$out"); IFS='|' read -r k rise risew fall fallw <<<"$rline"

  return 0
}

# report_destination: where the page goes, and the limits and the time for its text.
report_destination() {
  ensure_dir "$BASE/report" || return 1
  clean_report_tmp
  dest="${CGM_REPORT_OUT:-$BASE/report/report-${P_TAG}.html}" u=$UNIT_TXT
  [ -n "${CGM_REPORT_BRIEF:-}" ] && [ -z "${CGM_REPORT_OUT:-}" ] && dest="$BASE/report/visit-${P_TAG}.html"
  ensure_dir "${dest%/*}" || return 1
  fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"; fmt_into vlo 54; fmt_into vhi 250
  today_s=$(date '+%d-%m-%Y %H:%M' 2>/dev/null)
}

# report_sec_summary: the period and the summary cards.
report_sec_summary() {
  if (( custom )); then ptxt=$(tr_ "$T_REP_RANGE" "a=$P_A" "b=$P_B"); else ptxt=$(tr_ "$T_REP_PERIOD" "n=$days"); fi
  echo "<p class=\"muted\">$(html_esc "$ptxt") &middot; $(html_esc "$(tr_ "$T_REP_GENERATED" "t=$today_s")")</p>"
  echo "<h2>$(html_esc "$T_REP_SUMMARY")</h2><div class=\"cards\">"
  printf -v v1 '%.0f' "$mean"; fmt_into v1 "$v1"; printf -v v2 '%.0f' "$sd"; fmt_into v2 "$v2"
  fmt_into v3 "$mn"; fmt_into v4 "$mx"
  card() { echo "<div class=\"card\"><span class=\"muted\">$(html_esc "$1")</span><b>$2</b></div>"; }
  card "$T_REP_READINGS" "$n"
  card "$T_REP_COVERAGE" "${cov}%"
  card "$T_REP_MEAN" "$v1 <small>$u</small>"
  if (( cov >= 70 )); then card "$T_REP_GMI" "${gmi}%"; else card "$T_REP_GMI" "<small>$(html_esc "$T_REP_NA")</small>"; fi
  card "$T_REP_SD" "$v2 <small>$u</small>"
  card "$T_REP_CV" "${cv}%"
  card "$T_REP_MINMAX" "$v3 / $v4 <small>$u</small>"
  gi=${gri%.*}
  fmt_into nlo_t "$NARROW_LOW"; fmt_into nhi_t "$NARROW_HIGH"
  if (( gi < 20 )); then gzone=A; elif (( gi < 40 )); then gzone=B; elif (( gi < 60 )); then gzone=C; elif (( gi < 80 )); then gzone=D; else gzone=E; fi
  card "$(tr_ "$T_REP_NARROW" "lo=$nlo_t" "hi=$nhi_t" "u=$u")" "${nar}%"
  card "$T_REP_GRI" "$gri <small>($gzone)</small>"
  vline=$(grep -m1 '^V|' <<<"$out"); IFS='|' read -r _ vmage _ vmodd _ <<<"$vline"
  if [ -n "$vmage" ] && [ "${vmage%%.*}" != -1 ] && [ "${vmage:0:1}" != - ]; then printf -v vtxt2 '%.0f' "$vmage"; fmt_into vtxt2 "$vtxt2"; card "$T_REP_MAGE" "$vtxt2 <small>$u</small>"; fi
  if [ -n "$vmodd" ] && [ "${vmodd:0:1}" != - ]; then printf -v vtxt2 '%.0f' "$vmodd"; fmt_into vtxt2 "$vtxt2"; card "$T_REP_MODD" "$vtxt2 <small>$u</small>"; fi
  echo "</div><p class=\"muted\">$(html_esc "$T_REP_GRI_NOTE")</p>"
  [ -n "$vline" ] && echo "<p class=\"muted\">$(html_esc "$T_REP_VAR_NOTE")</p>"
}

# report_sec_tir: the time in ranges bar with the legend and the goal.
report_sec_tir() {
  echo "<h2>$(html_esc "$T_REP_TIR")</h2>"
  # one coloured segment per range; labels only on segments wide enough to hold them
  seg() { local lab=""; (( $1 >= 5 )) && lab="$1%"; echo -n "<div style=\"flex:$1;background:$2\">$lab</div>"; }
  echo "<div class=\"bar fade\" style=\"background:$(fade_bg "var(--vlow) var(--low) var(--in) var(--high) var(--vhigh)" "$pvl" "$plw" "$pir" "$phg" "$pvh")\">$(seg "$pvl" '#a0151b')$(seg "$plw" '#e5322d')$(seg "$pir" '#2e9b4a')$(seg "$phg" '#f0a020')$(seg "$pvh" '#c76a00')</div>"
  echo "<div class=\"legend\"><span><i style=\"background:#a0151b\"></i>$(html_esc "$(tr_ "$T_REP_R_VLOW" "x=$vlo" "u=$u")")</span><span><i style=\"background:#e5322d\"></i>$(html_esc "$(tr_ "$T_REP_R_LOW" "x=$vlo" "lo=$lo" "u=$u")")</span><span><i style=\"background:#2e9b4a\"></i>$(html_esc "$(tr_ "$T_REP_R_IN" "lo=$lo" "hi=$hi" "u=$u")")</span><span><i style=\"background:#f0a020\"></i>$(html_esc "$(tr_ "$T_REP_R_HIGH" "hi=$hi" "x=$vhi" "u=$u")")</span><span><i style=\"background:#c76a00\"></i>$(html_esc "$(tr_ "$T_REP_R_VHIGH" "x=$vhi" "u=$u")")</span></div>"
  if (( TIR_TARGET > 0 )); then
    gw=$(( pir * 100 / TIR_TARGET )); (( gw > 100 )) && gw=100
    if (( pir >= TIR_TARGET )); then gt=$(tr_ "$T_REP_GOAL_MET" "g=$TIR_TARGET" "r=$pir"); else gt=$(tr_ "$T_REP_GOAL_TODO" "g=$TIR_TARGET" "r=$pir" "d=$(( TIR_TARGET - pir ))"); fi
    echo "<div class=\"goal\"><div class=\"goalbar\"><i class=\"$( (( pir >= TIR_TARGET )) && echo met || echo todo )\" style=\"width:${gw}%\"></i></div><span class=\"muted\">$(html_esc "$gt")</span></div>"
  fi
}

# report_sec_targets: the time in ranges against the consensus targets.
report_sec_targets() {
  # --- the time in ranges against the consensus targets (fixed limits 54 / 70 / 180 / 250 mg/dL)
  tgl=$(grep -m1 '^TG|' <<<"$out"); IFS='|' read -r _ tg_tir tg_b70 tg_b54 tg_a180 tg_a250 <<<"$tgl"
  if [ -n "$tg_tir" ]; then
    fmt_into l70 70; fmt_into l180 180; fmt_into l54 54; fmt_into l250 250
    tg_row() {   # tg_row LABEL VALUE(one decimal) TARGET_TEXT MET(0|1)
      local st="$T_REP_TG_NOT" col='#c0392b'; (( $4 )) && { st=$T_REP_TG_MET; col='#2e9b4a'; }
      echo "<tr><td>$(html_esc "$1")</td><td>$2%</td><td>$(html_esc "$3")</td><td style=\"color:$col;font-weight:bold\">$(html_esc "$st")</td></tr>"
    }
    echo "<h2>$(html_esc "$T_REP_TG")</h2><table><tr><th></th><th>$(html_esc "$T_REP_TG_YOURS")</th><th>$(html_esc "$T_REP_TG_TARGET")</th><th></th></tr>"
    tg_row "$(tr_ "$T_REP_TG_TIR" "lo=$l70" "hi=$l180" "u=$u")" "$tg_tir" ">= 70%" $(( 10#${tg_tir/./} >= 700 ))
    tg_row "$(tr_ "$T_REP_TG_BELOW" "x=$l70" "u=$u")" "$tg_b70" "< 4%" $(( 10#${tg_b70/./} < 40 ))
    tg_row "$(tr_ "$T_REP_TG_BELOW" "x=$l54" "u=$u")" "$tg_b54" "< 1%" $(( 10#${tg_b54/./} < 10 ))
    tg_row "$(tr_ "$T_REP_TG_ABOVE" "x=$l180" "u=$u")" "$tg_a180" "< 25%" $(( 10#${tg_a180/./} < 250 ))
    tg_row "$(tr_ "$T_REP_TG_ABOVE" "x=$l250" "u=$u")" "$tg_a250" "< 5%" $(( 10#${tg_a250/./} < 50 ))
    echo "<tr><td>$(html_esc "$T_REP_CV")</td><td>${cv}%</td><td>&lt;= 36%</td><td style=\"color:$( (( cv <= 36 )) && echo '#2e9b4a' || echo '#c0392b' );font-weight:bold\">$(html_esc "$( (( cv <= 36 )) && echo "$T_REP_TG_MET" || echo "$T_REP_TG_NOT" )")</td></tr></table>"
    echo "<p class=\"muted\">$(html_esc "$T_REP_TG_NOTE")</p>"
  fi
}

# report_sec_change: how fast the glucose changes.
report_sec_change() {
  # --- how fast the glucose changes (the share of readings by the rate over the previous ~15 minutes)
  rcl=$(grep -m1 '^RC|' <<<"$out"); IFS='|' read -r _ rc_n rc0 rc1 rc2 rc3 rc4 <<<"$rcl"
  if [ -n "$rc_n" ]; then
    if [ "$GLUCOSE_UNIT" = mmol ]; then r1t="0.06 mmol/L"; r2t="0.11 mmol/L"; else r1t="1 mg/dL"; r2t="2 mg/dL"; fi
    rcseg() { local lab=""; (( ${1%.*} >= 6 )) && lab="${1%.*}%"; echo -n "<div style=\"flex:$1;background:$2\" title=\"$(html_esc "$3"): $1%\">$lab</div>"; }
    echo "<h2>$(html_esc "$T_REP_RC")</h2>"
    echo "<div class=\"bar fade\" style=\"background:$(fade_bg "var(--rff) var(--rf) var(--rs) var(--rr) var(--rrf)" "$rc0" "$rc1" "$rc2" "$rc3" "$rc4")\">$(rcseg "$rc0" '#3b6fb6' "$(tr_ "$T_REP_RC_FF" "t=$r2t")")$(rcseg "$rc1" '#9db9e0' "$(tr_ "$T_REP_RC_F" "t=$r1t")")$(rcseg "$rc2" '#cfcfcf' "$(tr_ "$T_REP_RC_S" "t=$r1t")")$(rcseg "$rc3" '#f2c28b' "$(tr_ "$T_REP_RC_R" "t=$r1t")")$(rcseg "$rc4" '#d9822b' "$(tr_ "$T_REP_RC_RF" "t=$r2t")")</div>"
    echo "<div class=\"legend\"><span><i style=\"background:#3b6fb6\"></i>$(html_esc "$(tr_ "$T_REP_RC_FF" "t=$r2t")") ${rc0}%</span><span><i style=\"background:#9db9e0\"></i>$(html_esc "$(tr_ "$T_REP_RC_F" "t=$r1t")") ${rc1}%</span><span><i style=\"background:#cfcfcf\"></i>$(html_esc "$(tr_ "$T_REP_RC_S" "t=$r1t")") ${rc2}%</span><span><i style=\"background:#f2c28b\"></i>$(html_esc "$(tr_ "$T_REP_RC_R" "t=$r1t")") ${rc3}%</span><span><i style=\"background:#d9822b\"></i>$(html_esc "$(tr_ "$T_REP_RC_RF" "t=$r2t")") ${rc4}%</span></div>"
    echo "<p class=\"muted\">$(html_esc "$T_REP_RC_NOTE")</p>"
  fi
}

# report_sec_compare: the comparison with the previous period (when it has data).
report_sec_compare() {
  # --- comparison with the previous period of the same length (only when it has data)
  pline=$(grep -m1 '^P|' <<<"$out")
  if [ -n "$pline" ]; then
    IFS='|' read -r k qn qmean _ qcv qvl qlw qir qhg qvh qgmi qcov qepn qepm qnar qgri <<<"$pline"
    cepn=$(grep -c '^E|' <<<"$out"); cepm=$(grep '^E|' <<<"$out" | awk -F'|' '{ s += $3 } END { print s + 0 }')
    cmp_row() {   # label previous current change
      echo "<tr><td>$(html_esc "$1")</td><td>$(html_esc "$2")</td><td>$(html_esc "$3")</td><td>$(html_esc "$4")</td></tr>"
    }
    sgn() { local d=$1; if (( d > 0 )); then printf '+%d' "$d"; else printf '%d' "$d"; fi; }   # 0 and negatives as they are
    if (( custom )); then
      pa=$(date -r "$P_PS" +%Y-%m-%d); pb=$(date -r $(( P_S - 86400 )) +%Y-%m-%d)
      cmp_h=$T_REP_CMP_R; cmp_p=$(tr_ "$T_REP_CMP_PREV_R" "a=$pa" "b=$pb"); cmp_c=$(tr_ "$T_REP_CMP_CUR_R" "a=$P_A" "b=$P_B")
    else cmp_h=$(tr_ "$T_REP_CMP" "n=$days"); cmp_p=$(tr_ "$T_REP_CMP_PREV" "n=$days"); cmp_c=$(tr_ "$T_REP_CMP_CUR" "n=$days"); fi
    echo "<h2>$(html_esc "$cmp_h")</h2>"
    echo "<table><tr><th></th><th>$(html_esc "$cmp_p")</th><th>$(html_esc "$cmp_c")</th><th>$(html_esc "$T_REP_CMP_DELTA")</th></tr>"
    cmp_row "$T_REP_READINGS" "$qn" "$n" "$(sgn $(( n - qn )))"
    cmp_row "$T_REP_COVERAGE" "${qcov}%" "${cov}%" "$(sgn $(( cov - qcov )))"
    printf -v m_p '%.0f' "$qmean"; printf -v m_c '%.0f' "$mean"
    md=$(( m_c - m_p ))
    if [ "$GLUCOSE_UNIT" = mmol ]; then
      ad=$md; (( ad < 0 )) && ad=$(( -ad )); t=$(( (ad * 10000 + 9009) / 18018 ))
      mdt="$(( t / 10 )).$(( t % 10 ))"; (( md > 0 && t > 0 )) && mdt="+$mdt"; (( md < 0 && t > 0 )) && mdt="-$mdt"
    else mdt=$(sgn "$md"); fi
    fmt_into m_p "$m_p"; fmt_into m_c "$m_c"
    cmp_row "$T_REP_MEAN ($u)" "$m_p" "$m_c" "$mdt"
    if (( cov >= 70 && qcov >= 70 )); then
      dd=$(awk -v a="$gmi" -v b="$qgmi" 'BEGIN { printf "%+.1f", a - b }')
      cmp_row "$T_REP_GMI" "${qgmi}%" "${gmi}%" "$dd"
    else cmp_row "$T_REP_GMI" "$T_REP_NA_SHORT" "$T_REP_NA_SHORT" ""; fi
    cmp_row "$T_REP_CV" "${qcv}%" "${cv}%" "$(sgn $(( cv - qcv )))"
    cmp_row "$T_REP_CMP_TIR" "${qir}%" "${pir}%" "$(sgn $(( pir - qir )))"
    cmp_row "$T_REP_CMP_BELOW" "$(( qvl + qlw ))%" "$(( pvl + plw ))%" "$(sgn $(( pvl + plw - qvl - qlw )))"
    cmp_row "$T_REP_CMP_ABOVE" "$(( qhg + qvh ))%" "$(( phg + pvh ))%" "$(sgn $(( phg + pvh - qhg - qvh )))"
    cmp_row "$(tr_ "$T_REP_NARROW" "lo=$nlo_t" "hi=$nhi_t" "u=$u")" "${qnar}%" "${nar}%" "$(sgn $(( nar - qnar )))"
    cmp_row "$T_REP_GRI" "$qgri" "$gri" "$(awk -v a="$gri" -v b="$qgri" 'BEGIN { printf "%+.1f", a - b }')"
    cmp_row "$T_REP_CMP_LOWS" "$qepn" "$cepn" "$(sgn $(( cepn - qepn )))"
    cmp_row "$T_REP_CMP_LOWMIN" "$qepm" "$cepm" "$(sgn $(( cepm - qepm )))"
    echo "</table>"
    (( qcov < 70 )) && echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_REP_CMP_LOWDATA" "c=$qcov")")</p>"
  else
    echo "<p class=\"muted\">$(html_esc "$T_REP_CMP_NONE")</p>"       # why there is no comparison table
  fi
}

# report_sec_parts: night against day, weekdays against weekends.
report_sec_parts() {
  # --- night / day and weekdays / weekends, as the numbers differ a lot between them
  part_table() {   # part_table TITLE PART1 PART2: a table of two of the N records
    local pa pb
    echo "<h2>$(html_esc "$1")</h2><table><tr><th></th><th>$(html_esc "$T_REP_COL_N")</th><th>$(html_esc "$T_REP_COL_MEAN") ($u)</th><th>$(html_esc "$T_REP_CV")</th><th>$(html_esc "$T_REP_COL_TIR")</th><th>$(html_esc "$T_REP_COL_LOW")</th><th>$(html_esc "$T_REP_COL_HIGH")</th><th>$(html_esc "$(tr_ "$T_REP_COL_NARROW" "lo=$nlo_t" "hi=$nhi_t")")</th></tr>"
    grep -E "^N\|($2|$3)\|" <<<"$out" | while IFS='|' read -r k a b c d e f2 g mm nr; do
      local pm pn
      case $a in
        1) printf -v pa '%02d:00' "$NIGHT_START"; printf -v pb '%02d:00' "$NIGHT_END"; pn=$(tr_ "$T_REP_PART_NIGHT" "a=$pa" "b=$pb") ;;
        2) printf -v pa '%02d:00' "$NIGHT_END"; printf -v pb '%02d:00' "$NIGHT_START"; pn=$(tr_ "$T_REP_PART_DAY" "a=$pa" "b=$pb") ;;
        3) pn=$T_REP_PART_WEEKDAYS ;;
        *) pn=$T_REP_PART_WEEKEND ;;
      esac
      printf -v pm '%.0f' "$c"; fmt_into pm "$pm"
      echo "<tr><td>$(html_esc "$pn")</td><td>$b</td><td>$pm</td><td>${e}%</td><td>${f2}%</td><td>${g}%</td><td>${mm}%</td><td>${nr}%</td></tr>"
    done
    echo "</table>"
  }
  grep -q '^N|[12]|' <<<"$out" && part_table "$T_REP_PARTS" 1 2
  grep -q '^N|[34]|' <<<"$out" && part_table "$T_REP_WEEK" 3 4
}

# report_sec_profile: the daily profile (with the ticks of the notes).
report_sec_profile() {
  echo "<h2>$(html_esc "$T_REP_PROFILE")</h2>"
  pmarks=$(profile_marks "$nrows")
  echo "<svg viewBox=\"0 0 720 $([ -n "$pmarks" ] && echo 336 || echo 300)\" xmlns=\"http://www.w3.org/2000/svg\">"
  grep '^G|' <<<"$out" | sed 's/^G|//'
  echo "<text x=\"6\" y=\"290\" font-size=\"11\" fill=\"#666\">$u</text>"
  [ -n "$pmarks" ] && echo "$pmarks"
  echo "</svg>"
  echo "<p class=\"muted\">$(html_esc "$T_REP_PROFILE_NOTE")$( [ -n "$pmarks" ] && echo " $(html_esc "$T_REP_MARKS_NOTE")" )</p>"
}

# report_sec_heatmap: the heat map of every hour, the time in ranges by hour and the weeks.
report_sec_heatmap() {
  # --- the heat map of every hour (or weekday x hour for a long period) and the time in ranges by hour
  hmh=$(grep -m1 '^HM|[0-9]' <<<"$out"); hmh=${hmh#HM|}
  if [ -n "$hmh" ]; then
    if (( days <= 31 )); then echo "<h2>$(html_esc "$T_REP_HEATMAP")</h2>"; else echo "<h2>$(html_esc "$T_REP_HEATMAP_WEEK")</h2>"; fi
    echo "<svg viewBox=\"0 0 720 $hmh\" xmlns=\"http://www.w3.org/2000/svg\">"
    grep '^HM|<' <<<"$out" | sed 's/^HM|//'
    echo "</svg><p class=\"muted\">$(html_esc "$T_REP_HEATMAP_NOTE")</p>"
    echo "<h2>$(html_esc "$T_REP_HOURLY")</h2><svg viewBox=\"0 0 720 170\" xmlns=\"http://www.w3.org/2000/svg\">"
    grep '^HQ|<' <<<"$out" | sed 's/^HQ|//'
    echo "</svg><p class=\"muted\">$(html_esc "$(tr_ "$T_REP_HOURLY_NOTE" "vlo=$vlo" "lo=$lo" "hi=$hi" "vhi=$vhi" "u=$u")")</p>"
  fi
  # --- week by week, for a period of three weeks or more
  if (( days >= 21 )) && [ "$(grep -c '^K|' <<<"$out")" -ge 3 ]; then
    echo "<h2>$(html_esc "$T_REP_WEEKS")</h2><svg viewBox=\"0 0 720 170\" xmlns=\"http://www.w3.org/2000/svg\">"
    grep '^K|' <<<"$out" | LC_ALL=C awk -F'|' -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" -v unit="$UNIT_TXT" -v tbelow="$e_below" -v tin="$e_in" -v tabove="$e_above" "$WEEK_AWK" | sed 's/^WK|//'
    echo "</svg><p class=\"muted\">$(html_esc "$T_REP_WEEKS_NOTE")</p>"
  fi
}

# report_sec_days: the day by day table.
report_sec_days() {
  echo "<h2>$(html_esc "$T_REP_DAYS")</h2><table><tr><th>$(html_esc "$T_REP_COL_DATE")</th><th>$(html_esc "$T_REP_COL_N")</th><th>$(html_esc "$T_REP_COL_MEAN") ($u)</th><th>$(html_esc "$T_REP_COL_RANGE") ($u)</th><th>$(html_esc "$T_REP_COL_TIR")</th><th>$(html_esc "$T_REP_COL_LOW")</th></tr>"
  grep '^D|' <<<"$out" | while IFS='|' read -r k a b c d e f2 g _; do
    printf -v m1 '%.0f' "$c"; fmt_into m1 "$m1"; fmt_into a1 "$d"; fmt_into b1 "$e"
    echo "<tr><td>$a</td><td>$b</td><td>$m1</td><td>$a1 &ndash; $b1</td><td>${f2}%</td><td>${g}%</td></tr>"
  done
  echo "</table>"
}

# report_sec_bestworst: the best and the hardest day.
report_sec_bestworst() {
  # --- the best and the hardest day: the chart of each, with its notes and sensor starts
  bwd=$(grep '^D|' <<<"$out" | awk -F'|' '$9 + 0 >= 12 { if (bi == "" || $7 > bi_v || ($7 == bi_v && $8 < bi_b)) { bi = $2; bi_v = $7; bi_b = $8; bi_m = $4 }
                             if (wi == "" || $7 < wi_v || ($7 == wi_v && $8 >= wi_b)) { wi = $2; wi_v = $7; wi_b = $8; wi_m = $4 } }
                           END { if (bi != "") printf "%s|%d|%d|%.0f|%s|%d|%d|%.0f\n", bi, bi_v, bi_b, bi_m, wi, wi_v, wi_b, wi_m }')
  if [ -n "$bwd" ]; then
    IFS='|' read -r bd bv bb bm wd wv wb wm <<<"$bwd"
    fmt_into bmt "$bm"; fmt_into wmt "$wm"
    echo "<h2>$(html_esc "$T_REP_BESTWORST")</h2><p class=\"muted\">$(html_esc "$T_REP_BESTWORST_NOTE")</p>"
    echo "<h3>$(html_esc "$(tr_ "$T_REP_BEST_DAY" "d=$bd")") <small>&middot; $(html_esc "$(tr_ "$T_REP_DAY_STATS" "t=$bv" "b=$bb" "m=$bmt" "u=$u")")</small></h3>"
    render_day_chart "$bd" dcbest
    if [ "$wd" != "$bd" ]; then
      echo "<h3>$(html_esc "$(tr_ "$T_REP_HARD_DAY" "d=$wd")") <small>&middot; $(html_esc "$(tr_ "$T_REP_DAY_STATS" "t=$wv" "b=$wb" "m=$wmt" "u=$u")")</small></h3>"
      render_day_chart "$wd" dchard
    fi
  fi
}

# report_sec_lows: the low episodes.
report_sec_lows() {
  echo "<h2>$(html_esc "$(tr_ "$T_REP_LOWS" "lo=$lo" "u=$u")")</h2>"
  if grep -q '^E|' <<<"$out"; then
    # at night or by day, by the hour of the start
    en=0 ec=0
    while IFS='|' read -r k a b c; do
      ec=$(( ec + 1 )); eh=$(( 10#${a:11:2} ))
      if (( NIGHT_START < NIGHT_END )); then (( eh >= NIGHT_START && eh < NIGHT_END )) && en=$(( en + 1 ))
      else (( eh >= NIGHT_START || eh < NIGHT_END )) && en=$(( en + 1 )); fi
    done < <(grep '^E|' <<<"$out")
    printf -v es_a '%02d:00' "$NIGHT_START"; printf -v es_b '%02d:00' "$NIGHT_END"
    echo "<p>$(html_esc "$(tr_ "$T_REP_LOWS_SPLIT" "k=$en" "c=$ec" "a=$es_a" "b=$es_b" "d=$(( ec - en ))")")</p>"
    echo "<table><tr><th>$(html_esc "$T_REP_COL_START")</th><th>$(html_esc "$T_REP_COL_DUR")</th><th>$(html_esc "$T_REP_COL_LOWEST") ($u)</th><th>$(html_esc "$T_REP_COL_FALL30") ($u)</th><th style=\"text-align:left\">$(html_esc "$T_REP_COL_NOTES3")</th></tr>"
    grep '^E|' <<<"$out" | tail -n 25 | while IFS='|' read -r k a b c f2 g; do
      fs=- nb=""
      fmt_into lv "$c"
      if [[ $f2 =~ ^-?[0-9]+$ ]]; then
        (( f2 > 0 )) && fs=- || fs=+; fl=${f2#-}; fmt_into fl "$fl"; fl="$fs$fl"; [ "$f2" = 0 ] && fl=0
      else fl="&ndash;"; fi
      if [[ $g =~ ^[0-9]{9,11}$ ]] && (( g > 0 )); then
        while IFS=, read -r nep2 _ nt2 nx2; do
          [[ $nep2 =~ ^[0-9]+$ ]] || continue
          (( nep2 >= g - 10800 && nep2 <= g )) && nb="${nb:+$nb; }$nt2 ${nx2:0:25}"
        done <<<"$nrows"
      fi
      echo "<tr><td>$a</td><td>$b</td><td>$lv</td><td>$fl</td><td style=\"text-align:left\">$(html_esc "${nb:-}")</td></tr>"
    done
    echo "</table><p class=\"muted\">$(html_esc "$T_REP_LOWS_NOTE")</p>"
  else
    echo "<p>$(html_esc "$T_REP_LOWS_NONE")</p>"
  fi
}

# report_sec_sensors: the sensors: the table, the first 24 hours side by side, or the list of the starts.
report_sec_sensors() {
  evf="$LOG_DIR/events.csv" evrows=""
  [ -r "$evf" ] && evrows=$(awk -F, -v t="$P_S" -v e="$P_E" '$4 == "sensor_start" && $1 + 0 >= t && (e == 0 || $1 + 0 < e) { print $2 " " $3 }' "$evf" 2>/dev/null)
  if [ "$(grep '^Z|' <<<"$out" | awk -F'|' '$4 + 0 >= 12' | wc -l | tr -d ' ')" -ge 2 ]; then
    echo "<h2>$(html_esc "$T_REP_SENSOR_TABLE")</h2><table><tr><th>$(html_esc "$T_REP_COL_START")</th><th>$(html_esc "$T_REP_COL_N")</th><th>$(html_esc "$T_REP_COL_MEAN") ($u)</th><th>$(html_esc "$T_REP_CV")</th><th>$(html_esc "$T_REP_COL_TIR")</th><th>$(html_esc "$T_REP_COL_LOW")</th><th>$(html_esc "$T_REP_COL_FIRST24") ($u)</th></tr>"
    grep '^Z|' <<<"$out" | while IFS='|' read -r k a b c d e f2 g mm nr; do
      (( c >= 12 )) || continue                                          # a sensor with a handful of readings says nothing
      zf=-; printf -v zm '%.0f' "$d"; fmt_into zm "$zm"
      if [ -n "$nr" ]; then printf -v zf '%.0f' "$nr"; fmt_into zf "$zf"; else zf="&ndash;"; fi
      echo "<tr><td>$(html_esc "$(date -r "$b" '+%Y-%m-%d %H:%M' 2>/dev/null)")</td><td>$c</td><td>$zm</td><td>${e}%</td><td>${f2}%</td><td>${g}%</td><td>$zf</td></tr>"
    done
    echo "</table><p class=\"muted\">$(html_esc "$T_REP_SENSOR_NOTE")</p>"
    scn=$(grep -m1 '^SCN|' <<<"$out"); scn=${scn#SCN|}
    if [[ $scn =~ ^[0-9]+$ ]] && (( scn >= 2 )); then
      echo "<h3>$(html_esc "$(tr_ "$T_REP_SENSOR_FIRST" "u=$u")")</h3><svg viewBox=\"0 0 720 236\" xmlns=\"http://www.w3.org/2000/svg\">"
      grep '^SC|<' <<<"$out" | sed 's/^SC|//'
      echo "<text x=\"41\" y=\"16\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">$UNIT_TXT</text></svg>"
      echo "<p class=\"muted\">$(html_esc "$T_REP_SENSOR_FIRST_NOTE")</p>"
    fi
  elif [ -n "$evrows" ]; then
    echo "<h2>$(html_esc "$T_REP_SENSORS")</h2><ul>"
    while IFS= read -r line; do echo "<li>$(html_esc "$line")</li>"; done <<<"$evrows"
    echo "</ul>"
  fi
}

# report_sec_notes: the notes and what the glucose did after the meals.
report_sec_notes() {
  if [ -n "$nrows" ]; then
    echo "<h2>$(html_esc "$T_REP_NOTES")</h2><table><tr><th>$(html_esc "$T_REP_COL_TIME")</th><th>$(html_esc "$T_REP_COL_NOTE")</th><th>$(html_esc "$T_REP_COL_ATNOTE") ($u)</th><th>$(html_esc "$T_REP_COL_HIGHEST2") ($u)</th><th>$(html_esc "$T_REP_COL_LOWEST2") ($u)</th></tr>"
    ni=0 meals=""
    while IFS=, read -r _ nd nt nx; do
      ni=$(( ni + 1 )); 
      IFS='|' read -r _ _ nat nhi nlo nht n2h ncur <<<"$(grep -m1 "^T|$ni|" <<<"$out")"
      if [ -n "$nat" ] && [ -n "$nhi" ] && is_meal_note "$nx"; then meals="$meals$nat|$nhi|$nht|$n2h|$(html_esc "$MEAL_HIT")|$ncur"$'\n'; fi
      [ -n "$nat" ] && fmt_into nat "$nat" || nat="&ndash;"
      [ -n "$nhi" ] && fmt_into nhi "$nhi" || nhi="&ndash;"
      [ -n "$nlo" ] && fmt_into nlo "$nlo" || nlo="&ndash;"
      echo "<tr><td>$(html_esc "$nd $nt")</td><td style=\"text-align:left\">$(html_esc "$nx")</td><td>$nat</td><td>$nhi</td><td>$nlo</td></tr>"
    done <<<"$nrows"
    echo "</table>"
    # --- what the glucose did after the meals (notes holding a MEAL_WORDS word), when there are at least three of them
    mw=$(meal_words)
    mline=$(printf '%s' "$meals" | awk -F'|' 'NF >= 3 { n++; a += $1; h += $2; if ($3 != "") { t += $3; nt++ } if ($4 != "") { v += $4; n2++ } }
      END { if (n >= 3) printf "%d|%.0f|%.0f|%.0f|%.0f|%d|%.0f\n", n, a / n, h / n, (h - a) / n, (nt ? t / nt : 0), n2, (n2 ? v / n2 : 0) }' 2>/dev/null)
    if [ -n "$mline" ]; then
      IFS='|' read -r meal_n m_at m_hi m_rise m_hit m_n2 m_v2 <<<"$mline"
      m_rise=$(( m_rise + 0 )); meal_rise_mg=$m_rise; m_sgn=+; (( m_rise < 0 )) && { m_sgn=-; m_rise=$(( -m_rise )); }
      fmt_into m_at "$m_at"; fmt_into m_hi "$m_hi"; fmt_into m_rise "$m_rise"
      echo "<h2>$(html_esc "$T_REP_MEALS")</h2><table><tr><th></th><th>$(html_esc "$T_REP_MEALS_AVG") ($(html_esc "$(tr_ "$T_REP_MEALS_N" "n=$meal_n")"))</th></tr>"
      echo "<tr><td>$(html_esc "$T_REP_MEALS_AT") ($u)</td><td>$m_at</td></tr>"
      echo "<tr><td>$(html_esc "$T_REP_MEALS_PEAK") ($u)</td><td>$m_hi</td></tr>"
      echo "<tr><td>$(html_esc "$T_REP_MEALS_RISE") ($u)</td><td>$m_sgn$m_rise</td></tr>"
      echo "<tr><td>$(html_esc "$T_REP_MEALS_TIME")</td><td>$m_hit</td></tr>"
      if (( m_n2 > 0 )); then fmt_into m_v2 "$m_v2"; echo "<tr><td>$(html_esc "$T_REP_MEALS_2H") ($u)</td><td>$m_v2</td></tr>"; fi
      echo "</table>"
      mcurve=$(printf '%s' "$meals" | LC_ALL=C awk -F'|' -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" -v allname="$(html_esc "$T_REP_ALLMEALS")" "$MEAL_AWK" 2>/dev/null)
      if [ -n "$mcurve" ]; then
        echo "<h3>$(html_esc "$(tr_ "$T_REP_MEALS_CURVE" "u=$u")")</h3><svg viewBox=\"0 0 720 300\" xmlns=\"http://www.w3.org/2000/svg\">"
        printf '%s\n' "${mcurve//MC|/}"
        echo "</svg><p class=\"muted\">$(html_esc "$T_REP_MEALS_CURVE_NOTE")</p>"
      fi
      echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_REP_MEALS_NOTE" "w=$mw")")</p>"
    elif [ -z "${CGM_REPORT_BRIEF:-}" ]; then      # why there is no "After meals" section (and no chart of it): it needs three meal notes with readings around them
      echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_REP_MEALS_HINT" "n=$(printf '%s' "$meals" | grep -c .)" "w=$mw")")</p>"
    fi
  fi
}

# report_sec_rates: the fastest rise and fall.
report_sec_rates() {
  if [ -n "$risew" ]; then
    fmt_into rr "${rise:-0}"; fmt_into ff "${fall#-}"
    echo "<h2>$(html_esc "$T_REP_RATES")</h2><p>$(html_esc "$(tr_ "$T_REP_RISE" "d=$rr" "u=$u" "t=$risew")")<br>$(html_esc "$(tr_ "$T_REP_FALL" "d=$ff" "u=$u" "t=$fallw")")</p>"
  fi
}

# report_sec_quality: data quality: the longest gaps.
report_sec_quality() {
  # --- data quality: the longest gaps in the readings
  ysl=$(grep -m1 '^YS|' <<<"$out"); IFS='|' read -r _ yn ytot <<<"$ysl"
  echo "<h2>$(html_esc "$T_REP_QUALITY")</h2>"
  if [ "${yn:-0}" -gt 0 ]; then
    echo "<p>$(html_esc "$(tr_ "$T_REP_GAPS" "c=$yn" "t=$(fmt_span $(( ytot * 60 )))" "p=$(( ytot * 100 / (P_HRS * 60) ))")")</p>"
    echo "<table><tr><th>$(html_esc "$T_REP_COL_START")</th><th>$(html_esc "$T_REP_COL_LEN")</th></tr>"
    grep '^Y|' <<<"$out" | while IFS='|' read -r k a b; do echo "<tr><td>$a</td><td>$(html_esc "$(fmt_span $(( b * 60 )))")</td></tr>"; done
    echo "</table>"
  else echo "<p>$(html_esc "$T_REP_GAPS_NONE")</p>"; fi
}

# report_summary_file: a few numbers for the notification of an automatic report: time in range, the one before, low episodes, mean, coverage.
report_summary_file() {
  if [ -n "${CGM_REPORT_SUMMARY:-}" ]; then   # a few numbers for the notification of an automatic report: time in range, the one before, low episodes, mean, coverage
    printf '%s|%s|%s|%s|%s\n' "$pir" "$( [ -n "${pline:-}" ] && (( ${qcov:-0} >= 50 )) && echo "$qir" )" "$(grep -c '^E|' <<<"$out")" "${mean%.*}" "$cov" > "$CGM_REPORT_SUMMARY" 2>/dev/null
  fi
}

# report_html: the whole page, section after section.
report_html() {
  NOTE_HL_DONE=
  report_head "$T_REP_TITLE"
  if (( ! have )); then
    if (( custom )); then echo "<p>$(html_esc "$(tr_ "$T_REP_NODATA_R" "a=$P_A" "b=$P_B")")</p></body></html>"
    else echo "<p>$(html_esc "$(tr_ "$T_REP_NODATA" "n=$days")")</p></body></html>"; fi
  else
    report_sec_summary
    report_sec_tir
    report_sec_targets
    report_sec_change
    report_sec_compare
    report_sec_parts
    report_sec_profile
    report_sec_heatmap
    report_sec_days
    report_sec_bestworst
    report_sec_lows
    report_sec_sensors
    report_sec_notes
    report_sec_rates
    report_sec_quality
    report_summary_file
    report_analysis
    echo "<p class=\"muted disc\">$(html_esc "$T_REP_DISCLAIMER")</p>"
    report_footer
    echo "</body></html>"
  fi
}

# generate_report ARG: writes and opens the HTML report for the period ARG (see report_period); exit status 0 on success.
# (the sections are the report_sec_* functions above: see report_html)
generate_report() {
  local days t0 t1 f out k a b c d e f2 g mm meal_rise_mg meal_n custom P_S P_E P_PS P_DAYS P_HRS P_PHRS P_TAG P_A P_B tend lo_key hi_key key e_below
  local e_in e_above e_tipm e_tipr e_wd nf nrows nepochs nend_ep sensors sensor_labels se n mean sd cv mn mx pvl plw pir phg pvh gmi cov sline rline
  local have rise risew fall fallw dest lo hi vlo vhi u today_s ptxt v1 v2 v3 v4 nlo_t nhi_t gzone gi vline vmage vmodd vtxt2 gt gw tgl tg_tir tg_b70
  local tg_b54 tg_a180 tg_a250 l70 l180 l54 l250 rcl rc_n rc0 rc1 rc2 rc3 rc4 r1t r2t pline qn qmean qcv qvl qlw qir qhg qvh qgmi qcov qepn qepm cepn
  local cepm m_p m_c dd cmp_h cmp_p cmp_c pa pb md mdt ad t pmarks hmh m1 a1 b1 bwd bd bv bb bm wd wv wb wm bmt wmt en ec eh es_a es_b lv fl fs nb
  local nep2 nt2 nx2 evf evrows zm zf scn ni nd nt nx meals nat nhi nlo nht n2h ncur mline m_at m_hi m_rise m_hit m_n2 m_v2 mw m_sgn mcurve rr ff ysl
  local yn ytot
  local -a files
  report_prepare "$@"
  case $? in 0) ;; 2) return 0 ;; *) return 1 ;; esac            # 2: the dialog was cancelled, nothing to do
  report_html > "$dest.tmp.$$" 2>/dev/null
  [ -n "${CGM_REPORT_BRIEF:-}" ] && brief_page "$dest.tmp.$$" "$(html_esc "$T_REP_SUMMARY")"$'\n'"$(html_esc "$T_REP_TIR")"$'\n'"$(html_esc "$T_REP_TG")"$'\n'"$(html_esc "$T_REP_PROFILE")"$'\n'"$(html_esc "$(tr_ "$T_REP_LOWS" "lo=$lo" "u=$u")")"
  if ! mv "$dest.tmp.$$" "$dest" 2>/dev/null; then rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; return 1; fi
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open "$dest" 2>/dev/null
  return 0
}

# brief_page FILE HEADINGS: cuts a finished report down to a one-page summary for a visit: the part before the first section, the sections whose
# heading is one of HEADINGS (one per line, already escaped) and the closing line with the disclaimer; the print style gets a tight A4 layout.
brief_page() {
  local f=$1 kept=$2
  CGM_KEEP="$kept" LC_ALL=C awk 'BEGIN { n = split(ENVIRON["CGM_KEEP"], k, "\n"); for (i = 1; i <= n; i++) ok[k[i]] = 1; on = 1 }
    /^<h2>/ { h = $0; sub(/^<h2>/, "", h); sub(/<\/h2>.*$/, "", h); on = (h in ok) }
    /<\/body><\/html>$/ || /^<p class="muted (disc|footer)">/ { print; next }
    /^<\/style>/ { print "@media print{@page{size:A4;margin:10mm}body{font-size:11px}svg{max-height:210px}h2{margin:12px 0 4px}}" }
    on { print }' "$f" > "$f.brief" 2>/dev/null && mv "$f.brief" "$f" 2>/dev/null
  return 0
}
# --- Report ---
# Report: the other outputs of a report (the PDF) and the CSV export.

# `script --pdf [PERIOD]` (Reports -> Save as PDF): makes the report (without opening it) and turns it into a PDF with a Chromium-based
# browser (PDF_BROWSER, or Chrome, Edge, Brave or Chromium from /Applications) running without a window; the print style of the report
# is light and compact. Without such a browser the report is opened and a notification explains how to print it to a PDF.
pdf_cmd() {
  local per=${1:-14} html out b="" prof pid i
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_REP_NOLOG" >&2; show_note "$T_REP_AUTO_TITLE" "$T_REP_NOLOG"; return 1; fi
  clean_report_tmp
  html=$( CGM_REPORT_NO_OPEN=1 generate_report "$per" ) || return 1
  html=${html##*$'\n'}
  [ -s "$html" ] || return 1
  if ! grep -q '<h2>' "$html" 2>/dev/null; then echo "$T_PDF_NODATA" >&2; show_note "$T_REP_AUTO_TITLE" "$T_PDF_NODATA"; return 1; fi    # the report says "no readings"
  find_pdf_browser; b=$PDF_BIN
  if [ -z "$b" ]; then open "$html" 2>/dev/null; show_note "$T_REP_AUTO_TITLE" "$T_PDF_NOBROWSER"; return 0; fi
  out="${html%.html}.pdf"; rm -f "$out"
  prof=$(mktemp -d "${TMPDIR:-/tmp}/cgmpdf.XXXXXX") || return 1
  "$b" --headless=new --disable-gpu --no-first-run --no-pdf-header-footer --user-data-dir="$prof" --print-to-pdf="$out" "file://$html" >/dev/null 2>&1 &
  pid=$!
  for (( i = 0; i < 120; i++ )); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  rm -rf "$prof"
  [ -s "$out" ] || { echo "the browser did not write $out" >&2; rm -f "$out"; open "$html" 2>/dev/null; return 1; }
  chmod 600 "$out" 2>/dev/null
  open -R "$out" 2>/dev/null
  show_note "$T_REP_AUTO_TITLE" "$T_PDF_DONE: ${out##*/}"
  echo "$out"
  return 0
}

# `script --export [DAYS|all]` (Tools -> Export CSV): writes the readings of the last DAYS days (default 30) or of
# all log files as one tidy CSV (sorted, duplicates dropped, always in mg/dL plus a mmol/L column when that is the
# display unit) to $BASE/export/ and reveals it in Finder.
generate_export() {
  local arg=${1:-30} days=0 t0="0000-00-00 00:00" dest f out
  local -a files=()
  case $arg in
    all) ;;
    *) [[ $arg =~ ^[0-9]{1,4}$ ]] && (( 10#$arg >= 1 && 10#$arg <= 3650 )) || arg=30
       days=$(( 10#$arg )); t0=$(date -r $(( NOW - days * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || return 1 ;;
  esac
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_EXPORT_NOLOG" >&2; return 1; fi
  if (( days > 0 )); then
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -$(( days + 2 )) 2>/dev/null)
  else
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' 2>/dev/null)
  fi
  (( ${#files[@]} )) || { echo "no log files" >&2; return 1; }
  ensure_dir "$BASE/export" || return 1
  clean_report_tmp
  dest="$BASE/export/glucose-$([ "$days" -gt 0 ] && echo "${days}d" || echo all).csv"
  cat "${files[@]}" | sort -t, -k1,1 -k2,2 -k5,5n | awk -F, -v thr="$t0" -v thre="$(( days > 0 ? NOW - days * 86400 : 0 ))" -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" '
    BEGIN { print "date,time,glucose_mg_dl,trend,epoch" (mmol ? ",glucose_mmol_l" : "") }
    $1 == "date" { next }
    { key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0
      id = (ep ? "e" ep : "k" key); if (id == lastkey || (ep ? ep < thre : key < thr)) next; lastkey = id
      v = $3 + 0; if (v <= 0) next
      printf "%s,%s,%d,%s,%s%s\n", $1, $2, v, $4, (ep ? ep : ""), (mmol ? sprintf(",%.1f", v / 18.0182) : "") }' > "$dest.tmp.$$" 2>/dev/null
  if ! mv "$dest.tmp.$$" "$dest" 2>/dev/null; then rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; return 1; fi
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open -R "$dest" 2>/dev/null
  return 0
}
# --- Report ---
# Report: the first days of a new sensor compared with the sensor before it (a page of its own, by hand or after the change).

# SENSOR_AWK: the numbers and the chart of the sensor change report. Input: the log lines sorted by time. -v ps/pe and cs/ce: the windows [start, end) of the
# previous and of the current sensor (epochs), hp/hc: their length in hours, lo/hi: the limits, mmol, lab1/lab2: the names in the legend. Records: "W|i|n|mean|sd|
# in|below|above|hours|lows" per window (i = 1 previous, 2 current), then "SC|<svg element>" lines.
SENSOR_AWK='
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
function yy(v) { if (v < 40) v = 40; if (v > 300) v = 300; return top + ph * (300 - v) / 260 }
BEGIN { FS = ","; left = 46; top = 8; pw = 720 - left - 12; ph = 190 }
$5 ~ /^[0-9]+$/ && length($5) >= 9 && $3 + 0 > 0 {
  ep = $5 + 0; v = $3 + 0
  if (ep == lastep) next; lastep = ep
  if (ep >= ps && ep < pe) { w = 1; st = ps } else if (ep >= cs && ep < ce) { w = 2; st = cs } else next
  b = int((ep - st) / 3600)
  n[w]++; sum[w] += v; sq[w] += v * v
  if (v < lo) { bel[w]++; if (!lastlow[w] || ep - lastlow[w] > 1200) lows[w]++; lastlow[w] = ep } else if (v > hi) abv[w]++; else inr[w]++
  hs[w, b] += v; hc[w, b]++; if (!((w, b) in seen)) { seen[w, b] = 1; hrs[w]++ }
}
END {
  for (w = 1; w <= 2; w++) {
    if (n[w] == 0) continue
    m = sum[w] / n[w]; var = sq[w] / n[w] - m * m; if (var < 0) var = 0
    printf "W|%d|%d|%.9f|%.9f|%d|%d|%d|%d|%d\n", w, n[w], m, sqrt(var), inr[w] * 100 / n[w] + 0.5, bel[w] * 100 / n[w] + 0.5, abv[w] * 100 / n[w] + 0.5, hrs[w], lows[w]
  }
  printf "SC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  printf "SC|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", left, yy(hi), pw, yy(lo) - yy(hi)
  for (g = 50; g <= 300; g += 50) {
    printf "SC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, yy(g), left + pw, yy(g)
    printf "SC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yy(g) + 4, fv(g)
  }
  step = (hp > 48 ? 12 : (hp > 24 ? 6 : 3))
  for (g = 0; g <= hp; g += step) {
    gx = left + pw * g / hp
    printf "SC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"#ddd\"/>\n", gx, top, gx, top + ph
    printf "SC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%d h</text>\n", gx, top + ph + 15, g
  }
  split("#0b6fa4 #d35400", col, " "); lab[1] = lab1; lab[2] = lab2
  for (w = 1; w <= 2; w++) {
    np = 0
    for (b = 0; b < hp; b++) if (hc[w, b] > 0) { np++; Mx[np] = left + pw * (b + 0.5) / hp; My[np] = yy(hs[w, b] / hc[w, b]) }
    if (np >= 2) printf "SC|<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><title>%s</title></path>\n", smoothpath(np, "M"), col[w], lab[w]
    lx = left + (w - 1) * 170
    printf "SC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"%s\" stroke-width=\"2\"/>\n", lx, top + ph + 30, lx + 18, top + ph + 30, col[w]
    printf "SC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s</text>\n", lx + 22, top + ph + 34, lab[w]
  }
}'

# sensor_starts: the starts of the sensors recorded in events.csv, oldest first, one epoch per line.
sensor_starts() {
  [ -r "$LOG_DIR/events.csv" ] || return 0
  awk -F, '$4 == "sensor_start" && length($1) >= 9 && $1 ~ /^[0-9]+$/ { print $1 }' "$LOG_DIR/events.csv" 2>/dev/null | sort -n | uniq
}
# sensor_starts_known: succeeds when events.csv holds the starts of two sensors or more (no process is started).
sensor_starts_known() {
  local n=0 l
  [ -n "$LOG_DIR" ] && [ -r "$LOG_DIR/events.csv" ] || return 1
  while IFS= read -r l; do [[ $l == *,sensor_start ]] && n=$(( n + 1 )); done < "$LOG_DIR/events.csv"
  (( n >= 2 ))
}

# sensor_report DEST: writes the page of the first 72 hours (or as many as the current sensor has) of the current sensor next to the same hours of the sensor
# before it. Fails (and says why on the standard error) without a log, with the start of one sensor only, or when the current sensor is under 6 hours old.
sensor_report() {
  local dest=$1 starts cs ps L hp pe ce mp mc w out lab1 lab2 u=$UNIT_TXT
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || { echo "$T_REP_NOLOG" >&2; return 1; }
  starts=$(sensor_starts)
  [ "$(grep -c . <<<"$starts")" -ge 2 ] || { echo "$T_SC_NOSENSORS" >&2; return 1; }
  cs=$(tail -n 1 <<<"$starts"); ps=$(tail -n 2 <<<"$starts" | head -n 1)
  L=$(( NOW - cs )); (( L > 259200 )) && L=259200
  (( L >= 21600 )) || { echo "$T_SC_TOOEARLY" >&2; return 1; }
  hp=$(( L / 3600 )); L=$(( hp * 3600 ))
  pe=$(( ps + L )); (( pe > cs )) && pe=$cs
  ce=$(( cs + L ))
  lab1="$(date -r "$ps" +%Y-%m-%d) $T_SC_PREVIOUS"; lab2="$(date -r "$cs" +%Y-%m-%d) $T_SC_CURRENT"
  local days=$(( (NOW - ps) / 86400 + 3 )) files=()
  while IFS= read -r w; do files+=("$w"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -"$days" 2>/dev/null)
  (( ${#files[@]} )) || { echo "no log files" >&2; return 1; }
  out=$(cat "${files[@]}" 2>/dev/null | sort -t, -k1,1 -k2,2 -k5,5n | LC_ALL=C awk -v ps="$ps" -v pe="$pe" -v cs="$cs" -v ce="$ce" -v hp="$hp" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" \
        -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" -v lab1="$(html_esc "$lab1")" -v lab2="$(html_esc "$lab2")" "$SMOOTH_AWK"$'\n'"$SENSOR_AWK" 2>/dev/null)
  grep -q '^W|2|' <<<"$out" || { echo "$T_SC_NODATA" >&2; return 1; }
  ensure_dir "${dest%/*}" || return 1
  {
    report_head "$T_SC_TITLE"
    echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_SC_INTRO" "h=$hp" "c=$(date -r "$cs" '+%Y-%m-%d %H:%M')" "p=$(date -r "$ps" '+%Y-%m-%d %H:%M')")") &middot; $(html_esc "$(tr_ "$T_REP_GENERATED" "t=$(date '+%d-%m-%Y %H:%M' 2>/dev/null)")")</p>"
    if (( NOW - cs < 259200 )); then echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_SC_PARTIAL" "h=$hp")")</p>"; fi
    echo "<h2>$(html_esc "$T_SC_COMPARE")</h2>"
    echo "<table><tr><th></th><th>$(html_esc "$lab1")</th><th>$(html_esc "$lab2")</th><th>$(html_esc "$T_REP_CMP_DELTA")</th></tr>"
    local r1 r2 n1 m1 s1 in1 b1 a1 h1 l1 n2 m2 s2 in2 b2 a2 h2 l2 t1 t2 d
    r1=$(grep -m1 '^W|1|' <<<"$out"); r2=$(grep -m1 '^W|2|' <<<"$out")
    IFS='|' read -r _ _ n1 m1 s1 in1 b1 a1 h1 l1 <<<"$r1"; IFS='|' read -r _ _ n2 m2 s2 in2 b2 a2 h2 l2 <<<"$r2"
    n1=${n1:-0}; m1=${m1:-0}; s1=${s1:-0}; in1=${in1:-0}; b1=${b1:-0}; a1=${a1:-0}; h1=${h1:-0}; l1=${l1:-0}
    sgn() { local x=$1; if (( x > 0 )); then printf '+%d' "$x"; else printf '%d' "$x"; fi; }
    sc_row() { echo "<tr><td>$(html_esc "$1")</td><td>$2</td><td>$3</td><td>$4</td></tr>"; }
    sc_row "$T_REP_READINGS" "$n1" "$n2" "$(sgn $(( n2 - n1 )))"
    sc_row "$T_REP_COVERAGE" "$(( h1 * 100 / hp ))%" "$(( h2 * 100 / hp ))%" "$(sgn $(( h2 * 100 / hp - h1 * 100 / hp )))"
    printf -v mp '%.0f' "$m1"; printf -v mc '%.0f' "$m2"
    d=$(( mc - mp )); t1=$mp; t2=$mc; fmt_into t1 "$mp"; fmt_into t2 "$mc"
    if [ "$GLUCOSE_UNIT" = mmol ]; then local ad=$d; (( ad < 0 )) && ad=$(( -ad )); local tt=$(( (ad * 10000 + 9009) / 18018 )); local dtxt="$(( tt / 10 )).$(( tt % 10 ))"; (( d > 0 && tt > 0 )) && dtxt="+$dtxt"; (( d < 0 && tt > 0 )) && dtxt="-$dtxt"; else local dtxt; dtxt=$(sgn "$d"); fi
    sc_row "$T_REP_MEAN ($u)" "$t1" "$t2" "$dtxt"
    local cv1=0 cv2=0
    awk -v m="$m1" -v s="$s1" 'BEGIN { exit !(m > 0) }' && cv1=$(awk -v m="$m1" -v s="$s1" 'BEGIN { printf "%d", 100 * s / m + 0.5 }')
    awk -v m="$m2" -v s="$s2" 'BEGIN { exit !(m > 0) }' && cv2=$(awk -v m="$m2" -v s="$s2" 'BEGIN { printf "%d", 100 * s / m + 0.5 }')
    sc_row "$T_REP_CV" "${cv1}%" "${cv2}%" "$(sgn $(( cv2 - cv1 )))"
    sc_row "$T_REP_CMP_TIR" "${in1}%" "${in2}%" "$(sgn $(( in2 - in1 )))"
    sc_row "$T_REP_CMP_BELOW" "${b1}%" "${b2}%" "$(sgn $(( b2 - b1 )))"
    sc_row "$T_REP_CMP_ABOVE" "${a1}%" "${a2}%" "$(sgn $(( a2 - a1 )))"
    sc_row "$T_REP_CMP_LOWS" "$l1" "$l2" "$(sgn $(( l2 - l1 )))"
    echo "</table>"
    echo "<h2>$(html_esc "$T_SC_CHART")</h2><svg viewBox=\"0 0 720 236\" xmlns=\"http://www.w3.org/2000/svg\">"
    grep '^SC|<' <<<"$out" | sed 's/^SC|//'
    echo "<text x=\"41\" y=\"16\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">$UNIT_TXT</text></svg>"
    echo "<p class=\"muted\">$(html_esc "$T_SC_CHART_NOTE")</p>"
    echo "<p class=\"muted disc\">$(html_esc "$T_REP_DISCLAIMER")</p>"
    report_footer
    echo "</body></html>"
  } > "$dest.tmp.$$" 2>/dev/null
  mv "$dest.tmp.$$" "$dest" 2>/dev/null || { rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; return 1; }
  return 0
}

# `script --sensor-report` (Reports -> More... -> Sensor change report): makes the page report/sensor-change-<date of the start>.html and opens it.
sensor_report_cmd() {
  local cs dest
  cs=$(sensor_starts | tail -n 1)
  [[ $cs =~ ^[0-9]{9,11}$ ]] || { echo "$T_SC_NOSENSORS" >&2; show_note "$T_REP_AUTO_TITLE" "$T_SC_NOSENSORS"; return 1; }
  clean_report_tmp
  dest="$BASE/report/sensor-change-$(date -r "$cs" +%Y-%m-%d).html"
  sensor_report "$dest" 2>"$CACHE_DIR/sensor-report.err" || { local e; e=$(cat "$CACHE_DIR/sensor-report.err" 2>/dev/null); rm -f "$CACHE_DIR/sensor-report.err"; echo "$e" >&2; show_note "$T_REP_AUTO_TITLE" "${e:-$T_SC_NODATA}"; return 1; }
  rm -f "$CACHE_DIR/sensor-report.err"
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open "$dest" 2>/dev/null
  return 0
}

# auto_sensor_report: with SENSOR_REPORT_ON, 72 hours after a new sensor was started the report of its first days is saved to report/archive (sensor-<date>.html)
# and a notification says so, once per sensor (cache/sensor.report holds the start it was made for). It looks once an hour; the page is made by a background
# job, so the refresh is not slowed down.
auto_sensor_report() {
  (( SENSOR_REPORT_ON )) && sensor_starts_known || return 0
  local f="$CACHE_DIR/sensor.check" last cs done_cs dest
  state_load "$f" last
  (( NOW - last >= 3600 )) || return 0
  state_save "$f" "$NOW"
  cs=$(sensor_starts | tail -n 1)
  [[ $cs =~ ^[0-9]{9,11}$ ]] && (( NOW - cs >= 259200 )) || return 0
  state_load "$CACHE_DIR/sensor.report" done_cs
  (( done_cs == cs )) && return 0
  state_save "$CACHE_DIR/sensor.report" "$cs"
  dest="$BASE/report/archive/sensor-$(date -r "$cs" +%Y-%m-%d).html"
  ( sensor_report "$dest" >/dev/null 2>&1 && show_note "$T_REP_AUTO_TITLE" "$(tr_ "$T_SC_AUTO" "d=$(date -r "$cs" +%Y-%m-%d)")" ) </dev/null >/dev/null 2>&1 &
  return 0
}
# --- main -----------------------------------------------------------------------------------------------------
# The normal run (a SwiftBar refresh): checks, fetch (sign in when needed), the reading, the log, the alerts and the menu, one function for each (main below runs them).
# Everything above only defines functions and reads the settings, so a test can source this file without running a refresh;
# the line at the very end starts main only when the file is run as a script.
# error_screen LINE...: the menu of a run that has nothing to show: the "?" title, the lines, the footer; and the end of the run.
error_screen() {
  echo "🩸 ?"; echo "---"
  (( $# )) && printf '%s\n' "$@"
  print_footer
  exit 0
}

# main: the stages of a refresh, in order. Each stage ends the run itself (error_screen) when there is nothing to go on with.
main() {
  dispatch_mode "$@"
  set_alert_limits
  set_quiet_now
  main_check
  main_fetch
  main_patient
  main_reading
  main_times
  main_log
  main_alerts
  main_menu
}

# main_check: what has to be there at all: jq does all the JSON work, and an e-mail address.
main_check() {
  command -v jq >/dev/null 2>&1 || error_screen "$T_ERR_NOJQ"
  if [ -z "$EMAIL" ]; then
    if [[ $SELF == /* ]] && safe_path "$SELF"; then error_screen "$T_NO_EMAIL" "$T_TOOL_SETUP | shell=$SELF param1=--setup terminal=false refresh=true"; fi
    error_screen "$T_NO_EMAIL"
  fi
}

# main_fetch: the reply of the server, signing in when it is needed (only when the token is missing or was rejected).
main_fetch() {
  HTTP_CODE=""; HTTP_BODY=""; reason=""; BACKOFF_LEFT=""; LOGIN_CODE=""
  [ -f "$CACHE" ] && fetch
  data=$HTTP_BODY
  extract_m
  if [ -z "$m" ]; then
    # We sign in only when the token is missing or the server rejected it (401/403). A network error, 5xx or 429
    # is no reason to sign in again: we show the last known reading.
    if [ ! -f "$CACHE" ] || [[ $HTTP_CODE == 401 || $HTTP_CODE == 403 ]] \
       || jq -e '.message == "notAuthenticated"' >/dev/null 2>&1 <<<"$data"; then
      if login_allowed; then   # during a pause login_allowed sets reason
        if login; then
          fetch; data=$HTTP_BODY
          extract_m
        else reason=$LOGIN_ERR; fi
      fi
    fi
  fi
}

# main_patient: whose data this is. LLU_PATIENT names nobody (or several people): say so instead of showing someone else's glucose. The caches hold one
# person's data (last reading, change, recent readings, sensor, target range, alert state); when the person changes (the first connection is replaced, or
# LLU_PATIENT is edited while there is no connection and the reply cannot say who it is), they are dropped, so nothing of the previous person is shown as
# "last known" or compared with the new readings. cache/patient holds the id of the person and the LLU_PATIENT it was chosen with.
main_patient() {
  local sel_txt prev_pid="" prev_sel="" reset
  if [ -n "$patient_err" ]; then
    sel_txt=${LLU_PATIENT//|/ }; sel_txt=${sel_txt//[[:cntrl:]]/}; sel_txt=${sel_txt:0:40}
    error_screen "$(tr_ "$T_ERR_PATIENT" "p=$sel_txt" "n=$patient_n") | color=red" "$patient_list"
  fi
  PATIENT_FILE="$CACHE_DIR/patient"
  [ -r "$PATIENT_FILE" ] && { IFS= read -r prev_pid; IFS= read -r prev_sel; } < "$PATIENT_FILE"
  if [ -n "$prev_pid" ]; then
    reset=""
    if [[ $pid =~ ^[A-Za-z0-9-]{1,64}$ ]]; then [ "$prev_pid" != "$pid" ] && reset=1
    elif [ -z "$m" ] && [ "$prev_sel" != "$LLU_PATIENT" ]; then reset=1; fi
    if [ -n "$reset" ]; then
      rm -f "$PATIENT_FILE" "$LAST" "$CACHE_DIR/delta" "$CACHE_DIR/recent" "$CACHE_DIR/sensor" "$CACHE_DIR/targets" "$CACHE_DIR/stuck" "$CACHE_DIR/highsince" "$ALERT_STATE".* "$CACHE_DIR"/logged "$CACHE_DIR"/logged.*
      prev_pid=""; prev_sel=""
    fi
  fi
  if [[ $pid =~ ^[A-Za-z0-9-]{1,64}$ ]] && [ "$prev_pid $prev_sel" != "$pid $LLU_PATIENT" ]; then
    ensure_dir "$CACHE_DIR"; printf '%s\n%s\n' "$pid" "$LLU_PATIENT" > "$PATIENT_FILE" 2>/dev/null
  fi
}

# main_reading: the reading to show: the fresh one, or (no reply: network, API, sign-in) the last known one marked "offline"; its fields are checked, and
# a fresh one is kept for the next refresh.
main_reading() {
  offline=""
  if [ -z "$m" ]; then
    [ -n "$reason" ] || reason=$(derive_reason)
    # remember what the server said, unless this run made no new request about it (the sign-in pause)
    case $reason in rejected|terms|network|ratelimit|server|noconn|unknown) [ -n "${HTTP_URL:-}" ] && [ -z "$BACKOFF_LEFT" ] && save_exchange ;; esac
    m=""; [ -r "$LAST" ] && read -r m < "$LAST"
    [ -n "$m" ] || error_screen "$T_NO_DATA" "$(err_line "$(reason_text)")"
    offline=1
  fi

  # One jq call for all three fields (FactoryTimestamp is UTC, so there is no time-zone problem).
  IFS='|' read -r val trend fts <<<"$(jq -r '[.ValueInMgPerDl, .TrendArrow, (.FactoryTimestamp // "")] | map(tostring) | join("|")' <<<"$m" 2>/dev/null)"

  # API data is untrusted: bash treats values in (( )) and in array indexes as arithmetic expressions
  # (which may contain $(...)), so before use they must be plain numbers.
  [[ $val =~ ^[0-9]{1,4}$ ]] || error_screen "$T_BAD_READING"
  val=$(( 10#$val ))                   # no interpretation of leading zeros as octal
  [[ $trend =~ ^[1-5]$ ]] || trend=0   # unknown trend => "?"

  # Save the validated fresh reading in case there is no connection on the next refresh.
  if [ -z "$offline" ]; then
    save_targets
    [ -e "$LASTERR" ] && rm -f "$LASTERR"      # the server answers again: the old failure is history
    ensure_dir "${LAST%/*}"
    # Temporary file with the PID: parallel runs (manual + automatic refresh) do not overwrite each other's data.
    { printf '%s\n' "$m" > "$LAST.tmp.$$" && mv "$LAST.tmp.$$" "$LAST"; } 2>/dev/null || rm -f "$LAST.tmp.$$"
  fi
}

# main_times: the arrow, and the age of the reading with the forms of its time (for the log, the menu and the alerts).
main_times() {
  arrows=("?" "↓" "↘" "→" "↗" "↑")
  arrow=${arrows[$trend]}
  age=""; epoch=""; d_iso=""; t_hm=""; d_file=""; when_txt="?"
  if parse_fts "$fts"; then
    age=$(( ( NOW - epoch ) / 60 ))
    (( age < 0 )) && age=0   # slight clock skew
    # A single `date` call gives all the local forms of the time (log and menu text).
    IFS='|' read -r d_iso t_hm d_file when_txt <<<"$(date -r "$epoch" '+%Y-%m-%d|%H:%M|%d-%m-%Y|%d-%m-%Y %H:%M:%S' 2>/dev/null)"
    [ -n "$when_txt" ] || when_txt="?"
  fi
}

# main_log: the displayed form of the value, the change since the last reading, and the log of a fresh reading with what hangs on it (the automatic
# reports, the Shortcut, the summary of the day).
main_log() {
  # The displayed form of the value (mg/dL or mmol/L) for the menu bar, alerts and the dropdown.
  fmt_into vtxt "$val"
  delta_txt=""
  [ -n "${epoch:-}" ] && update_delta

  # Log only fresh, validated readings (not the last known one while offline).
  if [ -z "$offline" ] && [ -n "${epoch:-}" ]; then
    backfill_log "$epoch"    # first fill the gap (entries older than the current one), then log the current reading
    log_reading "$epoch" "$val"
    auto_reports
    auto_sensor_report
    export_latest
    auto_daily_summary
    auto_update_check
  fi
}

# main_alerts: how old the reading is in words (age_txt, stale), the offline warning, and the alerts: the threshold alerts for a fresh reading, the no-data
# alert when there is none.
main_alerts() {
  age_short=""
  if [ -z "$age" ]; then
    age_txt="$T_AGE_UNKNOWN"; stale=" ⚠️"
  elif (( age < 1 )); then
    age_txt="$T_JUST_NOW"; stale=""
  elif (( age >= 60 )); then
    age_short="$(( age / 60 ))h"
    age_txt=$(tr_ "$T_AGO_HM" "h=$(( age / 60 ))" "m=$(( age % 60 ))"); stale=" ⚠️${age_short}"
  else
    age_short="${age}m"
    age_txt=$(tr_ "$T_AGO_MIN" "n=$age"); stale=""
    (( age >= STALE_MIN )) && stale=" ⚠️${age_short}"
  fi

  # No connection: always a warning, even if the last reading is still fresh.
  if [ -n "$offline" ]; then
    stale=" ⚠️${T_OFFLINE}${age_short:+ $age_short}"
  fi

  # Alerts: threshold alerts only for a fresh reading; when there is no fresh data (offline or the sensor
  # is silent) the no-data alert, computed from the age of the last known reading.
  if [ -n "$age" ]; then
    if [ -z "$offline" ] && (( age < STALE_MIN )); then
      (( ((ALERT_LOW_ON || ALERT_HIGH_ON) && (ALERT_PREDICT_MIN > 0 || ALERT_RATE_ON)) || ALERT_POSTMEAL_ON )) && [ -n "${epoch:-}" ] && update_recent
      check_alert "$val" "$arrow"
      check_predictive_alert
      check_predictive_high_alert
      check_rate_alert
      check_long_high_alert
      check_stuck_alert
      check_postmeal_alert
    else check_nodata_alert "$age"; fi
  fi
  (( ALERT_SENSOR_HOURS > 0 && SENSOR_DAYS > 0 )) && check_sensor_alert
}

# main_menu: the menu bar title and the dropdown: the reading, the Info rows, the lines about a snooze, a quiet time, a training or no connection, the footer.
main_menu() {
  color=""
  (( val < A_LOW ))  && color=" | color=red"
  (( val > A_HIGH )) && color=" | color=orange"
  [ -n "$stale" ] && [ -z "$color" ] && color=" | color=gray"

  print_menubar_title
  INFO_ROWS=""
  info_row "$T_MEASURED: $when_txt ($age_txt)"
  [ -n "$delta_txt" ] && info_row "$delta_txt"
  sensor_txt=$(print_sensor); [ -n "$sensor_txt" ] && info_row "$sensor_txt"
  print_patient
  # While alerts are snoozed, say until when (a reading below 54 mg/dL still alerts).
  if snoozed; then
    fmt_into urgent_txt "$URGENT_LOW"
    echo "$(tr_ "$T_SNOOZE_ACTIVE" "t=$(date -r "$snooze_until" +%H:%M)" "x=$urgent_txt" "u=$UNIT_TXT") | color=orange"
  elif (( QUIET_NOW )); then
    fmt_into urgent_txt "$URGENT_LOW"
    echo "$(tr_ "$T_QUIET_ACTIVE" "t=$QUIET_END" "x=$urgent_txt" "u=$UNIT_TXT") | color=orange"
  fi
  if training_active; then
    fmt_into urgent_txt "$TRAINING_LOW"
    echo "$(tr_ "$T_TRAINING_ACTIVE" "t=$(date -r "$training_until" +%H:%M)" "x=$urgent_txt" "u=$UNIT_TXT") | color=orange"
  fi
  if [ -n "$offline" ]; then
    echo "$T_OFFLINE_MSG | color=red"
    err_line "$(reason_text)"
  elif [ -n "$stale" ]; then
    echo "$T_STALE_MSG | color=red"
  fi
  stats_txt=$(print_stats today); [ -n "$stats_txt" ] && info_row "$stats_txt"       # "Today" and "Last 24 h" are submenus of Info, in Tools
  stats_txt=$(print_stats); [ -n "$stats_txt" ] && info_row "$stats_txt"
  print_gmi
  print_footer
  exit 0
}

# init: what has to run once, after every function and constant above is defined, in this order: the settings (the config file, then the checks), the API
# and its headers, the language and the texts, the log folder and the snooze. Sourcing the script (the tests do) runs it too.
init() {
  parse_config_file
  apply_settings
  init_api
  init_client_version
  set_headers
  find_i18n_dir
  choose_language
  load_texts
  init_log_dir
  load_snooze
}
init

[[ ${BASH_SOURCE[0]} == "$0" ]] && main "$@"
