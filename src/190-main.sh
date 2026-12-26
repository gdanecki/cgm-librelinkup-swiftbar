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
