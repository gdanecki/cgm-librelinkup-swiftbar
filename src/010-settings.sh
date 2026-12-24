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

parse_config_file() {
  local conf_re CFG_KEYS lineno line k v
  if [ -r "$CONF" ]; then
    conf_re='^[[:space:]]*([A-Z_]+)[[:space:]]*=[[:space:]]*(.*)$'
    CFG_KEYS=" LLU_EMAIL LLU_REGION LLU_CLIENT_VERSION GLUCOSE_LOW GLUCOSE_HIGH ALERT_LOW_ON ALERT_HIGH_ON ALERT_NODATA_MIN ALERT_REPEAT_MIN ALERT_HYST STALE_MIN LOG_ENABLED LOG_DIR LOG_BACKFILL_MIN LANG_CODE GLUCOSE_UNIT STATS_ENABLED GMI_ENABLED MENUBAR_STYLE SENSOR_DAYS ACCOUNT_TARGETS ALERT_PREDICT_MIN ALERT_SENSOR_HOURS LLU_PATIENT NOTE_PRESETS MEAL_WORDS NIGHT_START NIGHT_END ALERT_RATE_ON ALERT_RATE NARROW_LOW NARROW_HIGH REPORT_AUTO REPORT_THEME ALERT_HIGH_LONG_MIN TIR_TARGET NOTE_RECENT PDF_BROWSER ALERT_LOW_NIGHT ALERT_HIGH_NIGHT TRAINING_LOW QUIET_HOURS QUIET_HOURS_WEEKEND ACTIVITY_WORDS INSULIN_WORDS MENUBAR_CHART ALERT_STUCK_ON ALERT_STUCK_MIN ALERT_POSTMEAL_ON ALERT_POSTMEAL_FALL SENSOR_REPORT_ON ALERT_PREDICT_ON ALERT_NODATA_ON SHORTCUT_ON SHORTCUT_NAME ALERT_SOUND ALERT_SOUND_LOW ALERT_SOUND_HIGH ALERT_SOUND_URGENT DAILY_SUMMARY_ON DAILY_SUMMARY_HOUR "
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

# apply_settings: validates every setting (the environment and the config file were merged by parse_config_file) and
# applies the defaults; mistakes become warnings in the menu. The settings are global variables.
apply_settings() {
  local acc_low acc_high lo_t hi_t nd
  # Display unit: mgdl (default) or mmol. Internally everything is mg/dL; thresholds from the config
  # are given in the selected unit (in mmol/L with a decimal part, e.g. 3.9), and the logs stay in mg/dL.
  case ${GLUCOSE_UNIT:-mgdl} in
    mgdl|MGDL|mg/dL|mg) GLUCOSE_UNIT=mgdl ;;
    mmol|MMOL|mmol/L)   GLUCOSE_UNIT=mmol ;;
    *) cfg_warn invalid GLUCOSE_UNIT "$GLUCOSE_UNIT" mgdl; GLUCOSE_UNIT=mgdl ;;
  esac
  UNIT_TXT="mg/dL"; [ "$GLUCOSE_UNIT" = mmol ] && UNIT_TXT="mmol/L"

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
  thr GLUCOSE_LOW "$acc_low"       # below = red and low alert (default 70 mg/dL = 3.9 mmol/L)
  thr GLUCOSE_HIGH "$acc_high"     # above = orange and high alert (180 mg/dL = 10.0 mmol/L)
  flag ALERT_LOW_ON 1
  flag ALERT_HIGH_ON 0
  # The yes/no switches of the predictive and the no-data alert (Tools -> Settings) sit on top of the minutes: a 0 in the config still means off,
  # and a switch turned on while the minutes are 0 brings back the default.
  nd=1; [ "${ALERT_NODATA_MIN:-}" = 0 ] && nd=0
  flag ALERT_NODATA_ON "$nd"
  num ALERT_NODATA_MIN 20     # 0 = no-data alert disabled
  if (( ! ALERT_NODATA_ON )); then ALERT_NODATA_MIN=0; elif (( ALERT_NODATA_MIN == 0 )); then ALERT_NODATA_MIN=20; fi
  num ALERT_REPEAT_MIN 15
  num ALERT_SENSOR_HOURS 24   # warn once when the sensor has this many hours left (0 = off; needs SENSOR_DAYS > 0)
  LLU_PATIENT="${LLU_PATIENT:-}"   # which connection to show when the account follows several people: a number or part of the name
  case ${REPORT_THEME:-auto} in                        # the look of the reports: follow the system (auto), or always light or dark
  auto|AUTO|Auto) REPORT_THEME=auto ;;
  light|LIGHT|Light) REPORT_THEME=light ;;
  dark|DARK|Dark) REPORT_THEME=dark ;;
  *) cfg_warn invalid REPORT_THEME "$REPORT_THEME" auto; REPORT_THEME=auto ;;
esac
flag REPORT_AUTO 0        # save a weekly (Sunday evening) and a monthly report to report/archive and say so in a notification
num TIR_TARGET 70             # your goal for the time in range, in per cent (0 = no goal)
if (( TIR_TARGET > 100 )); then cfg_warn invalid TIR_TARGET "$TIR_TARGET" 100; TIR_TARGET=100; fi
num NOTE_RECENT 3             # one-click notes: the last distinct notes you wrote (0 = none, at most 5)
if (( NOTE_RECENT > 5 )); then cfg_warn invalid NOTE_RECENT "$NOTE_RECENT" 5; NOTE_RECENT=5; fi
PDF_BROWSER=${PDF_BROWSER:-}  # a Chromium-based browser used for "Save as PDF" (empty = look for Chrome, Edge, Brave, Chromium)
snd ALERT_SOUND Basso            # the sound of the alerts that are neither about a low nor a high (no data, sensor, value not changing); Tools -> Settings -> Alert sounds sets them
snd ALERT_SOUND_LOW Basso        # ... of a low alert (also the predicted low, the fall after a meal and the fast fall)
snd ALERT_SOUND_HIGH Basso       # ... of a high alert (also the predicted high, the long high and the fast rise)
snd ALERT_SOUND_URGENT Basso     # ... of a reading below 54 mg/dL; it is played three times
flag DAILY_SUMMARY_ON 0          # in the evening a notification about the day: time in range, lowest, highest, lows (needs logging) (Tools -> Settings switches it)
num DAILY_SUMMARY_HOUR 21        # ... from this hour (0-23)
if (( DAILY_SUMMARY_HOUR > 23 )); then cfg_warn invalid DAILY_SUMMARY_HOUR "$DAILY_SUMMARY_HOUR" 21; DAILY_SUMMARY_HOUR=21; fi
flag SHORTCUT_ON 0              # write every fresh reading to latest.json and hand it to a Shortcut (Apple Health, home automation...) (Tools -> Settings switches it)
SHORTCUT_NAME=${SHORTCUT_NAME:-}     # the name of the Shortcut to run with the reading (empty = only the file is written)
if [ -n "$SHORTCUT_NAME" ] && { (( ${#SHORTCUT_NAME} > 80 )) || [[ $SHORTCUT_NAME == -* || $SHORTCUT_NAME == *[[:cntrl:]]* ]]; }; then
  cfg_warn invalid SHORTCUT_NAME "${SHORTCUT_NAME//[[:cntrl:]]/}" ""; SHORTCUT_NAME=""
fi
flag SENSOR_REPORT_ON 0         # 72 hours after a new sensor was started, save a report of its first days next to the sensor before it (Tools -> Settings switches it)
flag ALERT_POSTMEAL_ON 0      # alert when the glucose falls fast after a meal note, faster than it usually does after your meals (Tools -> Settings switches it)
thr ALERT_POSTMEAL_FALL 40 10 300   # ... and has fallen by at least this much (in your unit) in the last 30 minutes
flag ALERT_STUCK_ON 1       # alert when the sensor keeps showing the very same value (Tools -> Settings switches it)
num ALERT_STUCK_MIN 45        # ... for this many minutes (at least 20; fewer is taken as 20)
(( ALERT_STUCK_MIN < 20 )) && ALERT_STUCK_MIN=20
num ALERT_HIGH_LONG_MIN 120   # alert when the glucose has been above GLUCOSE_HIGH for this many minutes without a break (0 = off)
  flag ALERT_RATE_ON 1        # rapid-change alerts (a fall while ALERT_LOW_ON is on, a rise while ALERT_HIGH_ON is on)
  thr ALERT_RATE 3 1 20       # ... when the glucose changes this fast (3 mg/dL per minute = 0.2 mmol/L per minute)
  nd=1; [ "${ALERT_PREDICT_MIN:-}" = 0 ] && nd=0
  flag ALERT_PREDICT_ON "$nd"
  num ALERT_PREDICT_MIN 20    # predictive low alert: warn when the glucose is on course to go below the low threshold within this many minutes (0 = off)
  if (( ! ALERT_PREDICT_ON )); then ALERT_PREDICT_MIN=0; elif (( ALERT_PREDICT_MIN == 0 )); then ALERT_PREDICT_MIN=20; fi
  thr ALERT_HYST 5 1 200     # alert hysteresis (5 mg/dL = 0.3 mmol/L)
  num STALE_MIN 10            # a reading older than this many minutes is stale
  # The no-data alert must not come before the staleness threshold, otherwise it could never fire
  # (a reading younger than STALE_MIN is "fresh" and subject to the threshold alerts).
  if (( ALERT_NODATA_MIN > 0 && ALERT_NODATA_MIN < STALE_MIN )); then
    cfg_warn adjusted ALERT_NODATA_MIN "$ALERT_NODATA_MIN" "$STALE_MIN"; ALERT_NODATA_MIN=$STALE_MIN
  fi
  if (( GLUCOSE_LOW >= GLUCOSE_HIGH )); then
    fmt_into lo_t "$GLUCOSE_LOW"; fmt_into hi_t "$GLUCOSE_HIGH"; cfg_warn range GLUCOSE_LOW "$lo_t" "$hi_t"
  fi
  # Menu bar look: text (default) or image. In image mode the value is drawn as a picture (PNG),
  # so the item has no text title that changes every minute (this helps Bartender, among others).
  case ${MENUBAR_STYLE:-text} in
    text|image) ;;
    *) cfg_warn invalid MENUBAR_STYLE "$MENUBAR_STYLE" text; MENUBAR_STYLE=text ;;
  esac
  MENUBAR_STYLE=${MENUBAR_STYLE:-text}
  flag MENUBAR_CHART 1        # in the image style: a little chart of the last 24 hours in front of the value (needs logging)
  # The night of the report's "Night and day" table: from NIGHT_START to NIGHT_END (hours 0-23; it may span midnight, e.g. 22 to 6).
  num NIGHT_START 0
  num NIGHT_END 6
  if (( NIGHT_START > 23 || NIGHT_END > 23 || NIGHT_START == NIGHT_END )); then
    cfg_warn invalid NIGHT_START "$NIGHT_START-$NIGHT_END" "0-6"; NIGHT_START=0; NIGHT_END=6
  fi
  # The narrow range of the report ("tight range", default 80-140 mg/dL), in the selected unit.
  thr NARROW_LOW 80
  thr NARROW_HIGH 140
  if (( NARROW_LOW >= NARROW_HIGH )); then
    cfg_warn invalid NARROW_LOW "$NARROW_LOW-$NARROW_HIGH" "80-140"; NARROW_LOW=80; NARROW_HIGH=140
  fi
  # Other limits for the alerts (and the colour of the value) during the night, NIGHT_START to NIGHT_END: 0 or empty = the same as by day.
  thr ALERT_LOW_NIGHT 0
  thr ALERT_HIGH_NIGHT 0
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
  # Training mode (Alerts -> Training mode): while it lasts the low alert (and the colour of the value) is at TRAINING_LOW, if that is higher than the usual limit;
  # 0 = the training mode changes nothing.
  if [ "${TRAINING_LOW:-}" != 0 ]; then thr TRAINING_LOW 100; fi
  if (( TRAINING_LOW >= GLUCOSE_HIGH )); then fmt_into lo_t "$TRAINING_LOW"; cfg_warn invalid TRAINING_LOW "$lo_t" 0; TRAINING_LOW=0; fi
  A_LOW=$GLUCOSE_LOW; A_HIGH=$GLUCOSE_HIGH       # the limits in force now (set_alert_limits changes them at night)
  num SENSOR_DAYS 14        # sensor wear time in days, for the sensor line (0 = hide it)
  flag STATS_ENABLED 1
  flag GMI_ENABLED 1
  flag LOG_ENABLED 1
  num LOG_BACKFILL_MIN 20     # a log gap longer than this many minutes is filled from the server history (0 = off)
  LOG_DIR="${LOG_DIR:-}"      # empty = default directory (see below)
  LANG_CODE="${LANG_CODE:-}"  # empty = automatic, from the macOS settings
  EMAIL="${LLU_EMAIL:-}"
}
