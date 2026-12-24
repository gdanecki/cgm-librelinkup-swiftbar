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
