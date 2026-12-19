# --- alerts ---------------------------------------------------------------------------------
# alert_due KIND: succeeds when ALERT_REPEAT_MIN has passed since the last alert of this kind; records the time.
# Two runs may pass the first check at the same moment, so the winner takes a short-lived lock file (atomic
# creation with noclobber) and re-reads the time under it; the other run then finds a fresh timestamp and stays
# quiet. A lock left behind by a crashed run is removed once it is older than a minute.
alert_last() { local last=0; [ -f "$1" ] && read -r last < "$1"; [[ $last =~ ^[0-9]+$ ]] || last=0; ALERT_LAST=$last; }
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

# show_alert KIND TITLE MESSAGE: an alert window (osascript) or, when it cannot be shown (macOS permission
# missing, AppleScript error), a plain system notification. If neither works we delete the alert's timestamp
# so that the next refresh tries again instead of waiting ALERT_REPEAT_MIN minutes in silence.
# Texts are passed as osascript arguments (never pasted into AppleScript code). Everything runs in the background
# without inheriting the output, so SwiftBar does not wait for the window to be closed.
show_alert() {
  local kind=$1 title=$2 msg=$3
  ( afplay /System/Library/Sounds/Basso.aiff &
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
load_snooze() {
  snooze_until=0
  [ -r "$SNOOZE_FILE" ] && read -r snooze_until < "$SNOOZE_FILE"
  [[ $snooze_until =~ ^[0-9]+$ ]] || snooze_until=0
}
load_snooze
snoozed() { (( snooze_until > NOW )); }

# --- Predictive low alert -----------------------------------------------------------------------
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
# print_forecast: one line with the glucose expected in FORECAST_MIN minutes if the last ten minutes continue: the same straight line as the predictive
# alert (at least 4 readings over 4+ minutes, a clear trend: r^2 >= 0.5) and a change of at least 0.5 mg/dL per minute. Nothing is shown otherwise: a
# flat or noisy curve says nothing. The value is kept between 40 and 400 and is only an estimate, which the line says.
print_forecast() {
  (( FORECAST_MIN > 0 )) && [ -r "$RECENT_FILE" ] && [ -n "${epoch:-}" ] || return 0
  local f ft col=""
  f=$(LC_ALL=C awk -v now="$epoch" -v val="$val" -v horizon="$FORECAST_MIN" '
    { if ($1 + 0 >= now - 600) { n++; x[n] = ($1 - now) / 60; y[n] = $2 + 0 } }
    END {
      if (n < 4 || x[n] - x[1] < 4) exit
      for (i = 1; i <= n; i++) { sx += x[i]; sy += y[i]; sxx += x[i] * x[i]; syy += y[i] * y[i]; sxy += x[i] * y[i] }
      dx = n * sxx - sx * sx; dy = n * syy - sy * sy
      if (dx <= 0 || dy <= 0) exit
      slope = (n * sxy - sx * sy) / dx; r2 = (n * sxy - sx * sy) ^ 2 / (dx * dy)
      if (r2 < 0.5 || slope > -0.5 && slope < 0.5) exit
      p = val + slope * horizon; if (p < 40) p = 40; if (p > 400) p = 400
      printf "%d\n", p + 0.5
    }' "$RECENT_FILE" 2>/dev/null)
  [[ $f =~ ^[0-9]+$ ]] || return 0
  (( f < A_LOW )) && col=" | color=red"
  (( f > A_HIGH )) && col=" | color=orange"
  fmt_into ft "$f"
  echo "$(tr_ "$T_FORECAST" "m=$FORECAST_MIN" "v=$ft" "u=$UNIT_TXT")${col:- | $NOOP}"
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

# --- Rapid-change alert ---------------------------------------------------------------------------------------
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

# --- Long high alert -----------------------------------------------------------------------------------------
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
  [ -r "$LONGHIGH_FILE" ] && read -r since last < "$LONGHIGH_FILE"
  [[ $since =~ ^[0-9]+$ && $last =~ ^[0-9]+$ ]] || { since=0; last=0; }
  (( since > 0 && (epoch < last || epoch - last > 1800) )) && since=0                # a gap (or a clock going back) breaks the streak
  if (( val <= A_HIGH - ALERT_HYST )); then
    [ -e "$LONGHIGH_FILE" ] && rm -f "$LONGHIGH_FILE"; alert_clear highlong; return 0
  fi
  if (( val > A_HIGH )); then (( since > 0 )) || since=$epoch
  elif (( since == 0 )); then return 0                                               # inside the hysteresis band a streak can only go on
  fi
  ensure_dir "${LONGHIGH_FILE%/*}"; echo "$since $epoch" > "$LONGHIGH_FILE" 2>/dev/null
  (( val > A_HIGH && epoch - since >= ALERT_HIGH_LONG_MIN * 60 )) || return 0
  alert_quiet && return 0
  (( rep < 60 )) && rep=60
  alert_due highlong "$rep" || return 0
  fmt_into hi "$A_HIGH"
  show_alert highlong "$T_ALERT_LONGHIGH_TITLE" "$(tr_ "$T_ALERT_LONGHIGH_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow" "hi=$hi" "t=$(fmt_span $(( epoch - since )))")"
}

# set_alert_limits: A_LOW and A_HIGH are GLUCOSE_LOW and GLUCOSE_HIGH, or the night limits (ALERT_LOW_NIGHT, ALERT_HIGH_NIGHT) while the local hour is
# in the night (NIGHT_START to NIGHT_END, which may span midnight). They are what the alerts and the colour of the value use; the reports and the
# statistics keep the day limits.
set_alert_limits() {
  A_LOW=$GLUCOSE_LOW; A_HIGH=$GLUCOSE_HIGH
  (( ALERT_LOW_NIGHT > 0 || ALERT_HIGH_NIGHT > 0 )) || return 0
  local h; h=$(date -r "$NOW" +%H 2>/dev/null) || return 0
  h=$(( 10#$h ))
  if (( NIGHT_START < NIGHT_END )); then (( h >= NIGHT_START && h < NIGHT_END )) || return 0
  else (( h >= NIGHT_START || h < NIGHT_END )) || return 0; fi
  (( ALERT_LOW_NIGHT > 0 )) && A_LOW=$ALERT_LOW_NIGHT
  (( ALERT_HIGH_NIGHT > 0 )) && A_HIGH=$ALERT_HIGH_NIGHT
  return 0
}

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

