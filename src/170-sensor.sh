# --- Sensor -----------------------------------------------------------------------------------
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

