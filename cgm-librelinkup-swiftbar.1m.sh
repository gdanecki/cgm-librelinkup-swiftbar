#!/bin/bash
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <xbar.title>Continuous Glucose Monitoring</xbar.title>
# <xbar.version>v1.3.0</xbar.version>
# <xbar.author>Grzegorz Danecki</xbar.author>
# <xbar.author.github>gdanecki</xbar.author.github>
# <xbar.desc>CGM Level in the menu bar</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <xbar.abouturl>https://github.com/gdanecki/cgm-librelinkup-swiftbar</xbar.abouturl>

# SwiftBar often runs plugins with a minimal PATH (so Homebrew's jq would not be found).
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# The script runs every minute, so it avoids needless processes (fork/exec): wherever possible it uses
# bash built-ins instead of dirname/sed/tail/cat/rm etc.
umask 077                 # every file we create is private (token, cache, log)
NOW=$(date +%s)

# ensure_dir DIR: creates the directory only when it is missing (no process is spawned in the common case).
ensure_dir() { [ -d "$1" ] || mkdir -p "$1" 2>/dev/null; }

# --- Working directory ----------------------------------------------------------------------
# Everything the plugin creates lives in one directory (outside SwiftBar's plugin folder, which
# treats every file as a plugin):
#   ~/.cgm-librelinkup-swiftbar/config   settings (KEY=value)
#   ~/.cgm-librelinkup-swiftbar/cache/   token, last reading, alert state, etc.
#   ~/.cgm-librelinkup-swiftbar/log/     CSV logs (dd-mm-yyyy.log)
#   ~/.cgm-librelinkup-swiftbar/i18n/    translations (*.lang)
BASE="${CGM_HOME:-$HOME/.cgm-librelinkup-swiftbar}"
CACHE_DIR="$BASE/cache"

# --- Configuration warnings -----------------------------------------------------------------
# Mistakes in the settings do not stop the plugin (the defaults apply) but are shown in the menu.
WK=(); WKEY=(); WVAL=(); WDEF=()
cfg_warn() {  # cfg_warn KIND KEY [VALUE] [DEFAULT]; the value is shortened and stripped of "|" (SwiftBar parameters)
  local v=${3//|/}
  WK+=("$1"); WKEY+=("$2"); WVAL+=("${v:0:30}"); WDEF+=("${4:-}")
}

# --- Settings ------------------------------------------------------------------------------
# Sources (highest priority first): environment variables, the file ~/.cgm-librelinkup-swiftbar/config, the defaults
# below. The file holds simple KEY=value lines (see config.example); it is PARSED, never
# executed. From a terminal: LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh
CONF="${LLU_CONFIG:-$BASE/config}"
if [ -r "$CONF" ]; then
  conf_re='^[[:space:]]*([A-Z_]+)[[:space:]]*=[[:space:]]*(.*)$'
  CFG_KEYS=" LLU_EMAIL LLU_REGION LLU_CLIENT_VERSION GLUCOSE_LOW GLUCOSE_HIGH ALERT_LOW_ON ALERT_HIGH_ON ALERT_NODATA_MIN ALERT_REPEAT_MIN ALERT_HYST STALE_MIN LOG_ENABLED LOG_DIR LOG_BACKFILL_MIN LANG_CODE GLUCOSE_UNIT STATS_ENABLED GMI_ENABLED MENUBAR_STYLE SENSOR_DAYS "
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

# num NAME DEFAULT: integer 0-99999 (the digit limit protects against overflow of the 64-bit arithmetic).
# An invalid (non-empty) value produces a warning in the menu and the default.
num()  { local n=$1 raw=${!1-}
  if [[ $raw =~ ^[0-9]{1,5}$ ]]; then printf -v "$n" %d "$((10#$raw))"
  else [ -n "$raw" ] && cfg_warn invalid "$n" "$raw" "$2"; printf -v "$n" %s "$2"; fi; }
flag() { local n=$1 raw=${!1-}
  case $raw in 1|true|TRUE|True|yes|on) printf -v "$n" 1;; 0|false|FALSE|False|no|off) printf -v "$n" 0;;
    *) [ -n "$raw" ] && cfg_warn invalid "$n" "$raw" "$2"; printf -v "$n" %s "$2";; esac; }

# Display unit: mgdl (default) or mmol. Internally everything is mg/dL; thresholds from the config
# are given in the selected unit (in mmol/L with a decimal part, e.g. 3.9), and the logs stay in mg/dL.
case ${GLUCOSE_UNIT:-mgdl} in
  mgdl|MGDL|mg/dL|mg) GLUCOSE_UNIT=mgdl ;;
  mmol|MMOL|mmol/L)   GLUCOSE_UNIT=mmol ;;
  *) cfg_warn invalid GLUCOSE_UNIT "$GLUCOSE_UNIT" mgdl; GLUCOSE_UNIT=mgdl ;;
esac
UNIT_TXT="mg/dL"; [ "$GLUCOSE_UNIT" = mmol ] && UNIT_TXT="mmol/L"

# fmt_into VAR MG: stores the value MG (mg/dL) in the user's unit (mmol/L: one decimal place).
fmt_into() {
  local t
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    t=$(( ($2 * 10000 + 9009) / 18018 )); printf -v "$1" '%d.%d' $(( t / 10 )) $(( t % 10 ))
  else printf -v "$1" %d "$2"; fi
}

# thr NAME DEFAULT_MG: a threshold given in the user's unit -> mg/dL. Invalid value: warning + default.
thr() {
  local n=$1 def=$2 raw=${!1-} ip fp d
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    if [[ $raw =~ ^([0-9]{1,2})(\.([0-9]{1,2}))?$ ]]; then
      ip=${BASH_REMATCH[1]}; fp=${BASH_REMATCH[3]}00; fp=${fp:0:2}
      printf -v "$n" %d $(( ( (10#$ip * 100 + 10#$fp) * 18018 + 50000 ) / 100000 )); return 0
    fi
  elif [[ $raw =~ ^[0-9]{1,5}$ ]]; then printf -v "$n" %d "$((10#$raw))"; return 0
  fi
  if [ -n "$raw" ]; then fmt_into d "$def"; cfg_warn invalid "$n" "$raw" "$d"; fi
  printf -v "$n" %s "$def"
}

thr GLUCOSE_LOW 70          # below = red and low alert (default 70 mg/dL = 3.9 mmol/L)
thr GLUCOSE_HIGH 180        # above = orange and high alert (180 mg/dL = 10.0 mmol/L)
flag ALERT_LOW_ON 1
flag ALERT_HIGH_ON 0
num ALERT_NODATA_MIN 20     # 0 = no-data alert disabled
num ALERT_REPEAT_MIN 15
thr ALERT_HYST 5           # alert hysteresis (5 mg/dL = 0.3 mmol/L)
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
num SENSOR_DAYS 14        # sensor wear time in days, for the sensor line (0 = hide it)
flag STATS_ENABLED 1
flag GMI_ENABLED 1
flag LOG_ENABLED 1
num LOG_BACKFILL_MIN 20     # a log gap longer than this many minutes is filled from the server history (0 = off)
LOG_DIR="${LOG_DIR:-}"      # empty = default directory (see below)
LANG_CODE="${LANG_CODE:-}"  # empty = automatic, from the macOS settings
EMAIL="${LLU_EMAIL:-}"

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

CACHE="$CACHE_DIR/token"
LAST="$CACHE_DIR/last"                    # last successful reading (used when there is no connection)
LOGIN_FAIL="$CACHE_DIR/loginfail"         # "time kind code" of the last rejected sign-in (back-off)
LOGIN_BACKOFF_MIN=10                      # pause (minutes) after a rejected sign-in
ALERT_STATE="$CACHE_DIR/alert"            # + suffix .low / .high / .nodata

# --- API client version ----------------------------------------------------------------------
# The API rejects too old app versions. The default version can be changed in the config
# (LLU_CLIENT_VERSION), and when the server demands a newer one (data.minimumVersion) the plugin adopts it
# on its own and remembers it in cache/client_version.
ver_re='^[0-9]{1,4}(\.[0-9]{1,4}){1,3}$'
ver_gt() {  # ver_gt A B: succeeds when version A is newer than B
  local IFS=. i x y; local -a a=($1) b=($2)
  for i in 0 1 2 3; do
    x=$(( 10#${a[i]:-0} )); y=$(( 10#${b[i]:-0} ))
    (( x > y )) && return 0
    (( x < y )) && return 1
  done
  return 1
}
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
set_headers() {
  # --connect-timeout: a hung network (e.g. a captive portal) does not block the menu for the full 15 s.
  H=(-s --connect-timeout 5 -m 15 -H "Content-Type: application/json" -H "product: llu.android" -H "version: $CLIENT_VERSION")
}
set_headers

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

# --- i18n: loading the texts ---------------------------------------------------------------
# SwiftBar treats every file in its plugin folder as a plugin, so translations must NOT live there.
# The i18n directory is looked up in this order: next to the script (after resolving symlinks, i.e. in the clone
# of the repository), then in the working directory ($BASE/i18n).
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

LANG_USER=$LANG_CODE   # value given by the user (for a warning when there is no language file)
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
[[ $LANG_CODE =~ ^[a-z]{2,3}$ && -f "$I18N_DIR/$LANG_CODE.lang" ]] || { [ -n "$LANG_USER" ] && cfg_warn invalid LANG_CODE "$LANG_USER" en; LANG_CODE="en"; }

# load_lang FILE: reads T_KEY="value" lines. The file is PARSED, never executed (no source/eval),
# so a third-party translation file cannot run code; $(...) and `...` in values stay plain text.
# The "|" character is removed because in a menu line SwiftBar would treat it as the start of parameters (e.g. shell=).
load_lang() {
  local line k v re='^(T_[A-Z0-9_]+)=(.*)$'
  [ -r "$1" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ $line =~ $re ]] || continue
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
    case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac
    printf -v "$k" %s "${v//|/}"
  done < "$1"
}
load_lang "$I18N_DIR/en.lang"                    # defaults for missing keys
[ "$LANG_CODE" = "en" ] || load_lang "$I18N_DIR/$LANG_CODE.lang"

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

# print_footer: the lower part of the menu. Configuration warnings in one submenu (if any) and the tools submenu.
# Submenu items carry the "--" prefix. It is also shown on error screens (where the tools are needed most).
print_footer() {
  local i t
  echo "---"
  if (( ${#WK[@]} > 0 )); then
    echo "⚠️ $(tr_ "$T_CFG_TITLE" "n=${#WK[@]}") | color=orange $NOOP"
    for i in "${!WK[@]}"; do
      case ${WK[$i]} in
        unknown)  t=$(tr_ "$T_CFG_UNKNOWN" "k=${WKEY[$i]}") ;;
        line)     t=$(tr_ "$T_CFG_LINE" "n=${WKEY[$i]}") ;;
        adjusted) t=$(tr_ "$T_CFG_ADJUSTED" "k=${WKEY[$i]}" "v=${WVAL[$i]}" "d=${WDEF[$i]}") ;;
        range)    t=$(tr_ "$T_CFG_RANGE" "l=${WVAL[$i]}" "h=${WDEF[$i]}") ;;
        *)        t=$(tr_ "$T_CFG_INVALID" "k=${WKEY[$i]}" "v=${WVAL[$i]}" "d=${WDEF[$i]}") ;;
      esac
      echo "--${t//|/} | $NOOP"
    done
  fi
  echo "$T_TOOLS | $NOOP"
  # Opens the config in an editor; if the file is missing it is first created with an empty LLU_EMAIL.
  if safe_path "$CONF" && safe_path "$BASE"; then
    echo "--$T_TOOL_CONFIG | shell=/bin/sh param1=-c param2=\"if [ ! -e $CONF ]; then mkdir -p $BASE; echo LLU_EMAIL= > $CONF; fi; open -e $CONF\" terminal=false"
  fi
  if [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && safe_path "$LOG_DIR"; then
    echo "--$T_TOOL_LOGS | shell=/usr/bin/open param1=$LOG_DIR terminal=false"
  fi
  # Forgets the session and the pause after a rejected sign-in: the next refresh signs in from scratch.
  if { [ -e "$CACHE" ] || [ -e "$LOGIN_FAIL" ]; } && safe_path "$CACHE" && safe_path "$LOGIN_FAIL"; then
    echo "--$T_TOOL_RELOGIN | shell=/bin/rm param1=-f param2=$CACHE param3=$LOGIN_FAIL terminal=false refresh=true"
  fi
  echo "--$T_TOOL_REFRESH | refresh=true"
  echo "--$T_TOOL_ABOUT | href=https://github.com/gdanecki/cgm-librelinkup-swiftbar"
}

# Default: $BASE/log (outside the plugin folder).
(( LOG_ENABLED )) || LOG_DIR=""
[ -z "$LOG_DIR" ] && (( LOG_ENABLED )) && LOG_DIR="$BASE/log"

# Appends a reading to dd-mm-yyyy.log (CSV, one file per day): date, time (local time of the measurement),
# value in mg/dL. The same reading is never written twice (the epoch of the last write is remembered).
# The time fields (d_iso, t_hm, d_file) are set by the main flow with a single `date` call.
LOG_STATE="$CACHE_DIR/logged"
log_reading() {
  local epoch=$1 value=$2 file="$LOG_DIR/$d_file.log" prev=""
  [ -n "$LOG_DIR" ] && [ -n "$d_file" ] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  [ "$prev" = "$epoch" ] && return 0
  ensure_dir "$LOG_DIR" || return 0
  {
    [ -s "$file" ] || echo "date,time,value_mg_dl" > "$file"
    echo "$d_iso,$t_hm,$value" >> "$file" && echo "$epoch" > "$LOG_STATE"
  } 2>/dev/null
  return 0
}

# --- alerts ---------------------------------------------------------------------------------
# alert_due KIND: succeeds when ALERT_REPEAT_MIN has passed since the last alert of this kind; records the time.
alert_due() {
  local f="$ALERT_STATE.$1" last=0
  [ -f "$f" ] && read -r last < "$f"
  [[ $last =~ ^[0-9]+$ ]] || last=0
  (( NOW - last >= ALERT_REPEAT_MIN * 60 )) || return 1
  ensure_dir "${f%/*}"; echo "$NOW" > "$f" 2>/dev/null
  return 0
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

# Threshold alerts; called only for a fresh reading.
check_alert() {
  local val=$1 arrow=$2 msg
  alert_clear nodata
  msg=$(tr_ "$T_ALERT_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow")
  if (( ALERT_LOW_ON )); then
    if (( val >= GLUCOSE_LOW + ALERT_HYST )); then alert_clear low
    elif (( val < GLUCOSE_LOW )) && alert_due low; then show_alert low "$T_ALERT_LOW_TITLE" "$msg"; fi
  fi
  if (( ALERT_HIGH_ON )); then
    if (( val <= GLUCOSE_HIGH - ALERT_HYST )); then alert_clear high
    elif (( val > GLUCOSE_HIGH )) && alert_due high; then show_alert high "$T_ALERT_HIGH_TITLE" "$msg"; fi
  fi
}

# No-data alert: age of the last reading (min) >= ALERT_NODATA_MIN.
check_nodata_alert() {
  local age=$1
  (( ALERT_NODATA_MIN > 0 && age >= ALERT_NODATA_MIN )) || return 0
  alert_due nodata && show_alert nodata "$T_ALERT_NODATA_TITLE" "$(tr_ "$T_ALERT_NODATA_MSG" "n=$age")"
  return 0
}

# http CURL_ARGS...: performs the request and sets HTTP_BODY and HTTP_CODE ("000" = no connection).
http() {
  local out
  out=$(curl "${H[@]}" -w $'\n%{http_code}' "$@")
  HTTP_CODE=${out##*$'\n'}
  HTTP_BODY=${out%$'\n'*}
  [[ $HTTP_CODE =~ ^[0-9]{3}$ ]] || HTTP_CODE=000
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
  local pass token uid aid step region try
  LOGIN_ERR=""; LOGIN_CODE=""
  pass=$(security find-generic-password -s librelinkup -a "$EMAIL" -w 2>/dev/null) || { LOGIN_ERR=nopass; return 1; }
  local redirected=""
  for try in 1 2 3; do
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
  [ -n "$aid" ] || aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)   # file in the old format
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
      [ -s "$f" ] || echo "date,time,value_mg_dl" > "$f"
      echo "${BASH_REMATCH[2]},${BASH_REMATCH[3]},${BASH_REMATCH[5]}" >> "$f"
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

if [ -z "$EMAIL" ]; then
  echo "🩸 ?"; echo "---"; echo "$T_NO_EMAIL"; print_footer; exit 0
fi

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
extract_m() {
  pid=""; sens_a=""; sens_w=""; m=""
  { IFS= read -r pid; IFS= read -r sens_a; IFS= read -r sens_w; IFS= read -r m; } < <(jq -r '
      (.data[0].patientId // ""), (.data[0].sensor.a // ""), (.data[0].sensor.w // ""),
      (.data[0].glucoseMeasurement // empty | tojson)' <<<"$data" 2>/dev/null)
}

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

# No reply (network, API, sign-in): show the last known reading marked "offline".
offline=""
if [ -z "$m" ]; then
  [ -n "$reason" ] || reason=$(derive_reason)
  m=""; [ -r "$LAST" ] && read -r m < "$LAST"
  if [ -z "$m" ]; then
    echo "🩸 ?"; echo "---"; echo "$T_NO_DATA"; echo "$(reason_text) | color=red"; print_footer; exit 0
  fi
  offline=1
fi

# One jq call for all three fields (FactoryTimestamp is UTC, so there is no time-zone problem).
IFS='|' read -r val trend fts <<<"$(jq -r '[.ValueInMgPerDl, .TrendArrow, (.FactoryTimestamp // "")] | map(tostring) | join("|")' <<<"$m" 2>/dev/null)"

# API data is untrusted: bash treats values in (( )) and in array indexes as arithmetic expressions
# (which may contain $(...)), so before use they must be plain numbers.
if ! [[ $val =~ ^[0-9]{1,4}$ ]]; then
  echo "🩸 ?"; echo "---"; echo "$T_BAD_READING"; print_footer; exit 0
fi
val=$(( 10#$val ))                   # no interpretation of leading zeros as octal
[[ $trend =~ ^[1-5]$ ]] || trend=0   # unknown trend => "?"

# Save the validated fresh reading in case there is no connection on the next refresh.
if [ -z "$offline" ]; then
  ensure_dir "${LAST%/*}"
  # Temporary file with the PID: parallel runs (manual + automatic refresh) do not overwrite each other's data.
  { printf '%s\n' "$m" > "$LAST.tmp.$$" && mv "$LAST.tmp.$$" "$LAST"; } 2>/dev/null || rm -f "$LAST.tmp.$$"
fi

arrows=("?" "↓" "↘" "→" "↗" "↑")
arrow=${arrows[$trend]}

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
age=""; epoch=""; d_iso=""; t_hm=""; d_file=""; when_txt="?"
if parse_fts "$fts"; then
  age=$(( ( NOW - epoch ) / 60 ))
  (( age < 0 )) && age=0   # slight clock skew
  # A single `date` call gives all the local forms of the time (log and menu text).
  IFS='|' read -r d_iso t_hm d_file when_txt <<<"$(date -r "$epoch" '+%Y-%m-%d|%H:%M|%d-%m-%Y|%d-%m-%Y %H:%M:%S' 2>/dev/null)"
  [ -n "$when_txt" ] || when_txt="?"
fi

# The displayed form of the value (mg/dL or mmol/L) for the menu bar, alerts and the dropdown.
fmt_into vtxt "$val"

# update_delta: change relative to the previous (different) reading. The file cache/delta holds
# "epoch value previous_epoch previous_value", so the previous value is not lost when
# the same reading is seen on several consecutive refreshes. The change is shown if the gap is 1-30 min.
DELTA_FILE="$CACHE_DIR/delta"
delta_txt=""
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
[ -n "${epoch:-}" ] && update_delta

# compute_stats: statistics from the log for the last 24 h (today's and yesterday's file): count, min, max, mean,
# share of readings below/in/above the range and an hourly text chart (fixed scale 40-300 mg/dL, "·" = no
# data in that hour). One `date` and one `awk`.
compute_stats() {
  local y t24 f1 f2 out
  s_n=""
  [ -n "$LOG_DIR" ] && (( STATS_ENABLED )) && [ -n "$d_file" ] || return 1
  IFS='|' read -r y t24 <<<"$(date -r $(( NOW - 86400 )) '+%d-%m-%Y|%Y-%m-%d %H:%M' 2>/dev/null)"
  [ -n "$t24" ] || return 1
  f1="$LOG_DIR/$y.log"; f2="$LOG_DIR/$d_file.log"
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$y" != "$d_file" ] || f2=/dev/null
  out=$(LC_ALL=C awk -F, -v thr="$t24" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
    function dn(y, m, d,   era, yoe, doy) {
      if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400
      doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
      return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    }
    BEGIN { c[0]="▁"; c[1]="▂"; c[2]="▃"; c[3]="▄"; c[4]="▅"; c[5]="▆"; c[6]="▇"; c[7]="█" }
    $1 == "date" { next }
    { key = $1 " " $2; if (key < thr) next
      v = $3 + 0; if (v <= 0) next
      n++; sum += v; if (min == "" || v < min) min = v; if (v > max) max = v
      if (v < lo) b++; else if (v > hi) a++
      split($1, D, "-"); split($2, T, ":")
      h = dn(D[1] + 0, D[2] + 0, D[3] + 0) * 24 + T[1]
      bs[h] += v; bc[h]++
      if (first == "" || h < first) first = h; if (h > last) last = h }
    END {
      if (n < 2) exit
      for (h = first; h <= last; h++) {
        if (bc[h] > 0) { l = int((bs[h] / bc[h] - 40) / 260 * 8); if (l < 0) l = 0; if (l > 7) l = 7; sp = sp c[l] }
        else sp = sp "·"
      }
      pb = int(b * 100 / n + 0.5); pa = int(a * 100 / n + 0.5); pr = 100 - pb - pa; if (pr < 0) pr = 0
      printf "%d|%d|%d|%d|%d|%d|%d|%s\n", n, min, max, sum / n + 0.5, pb, pr, pa, sp
    }' "$f1" "$f2" 2>/dev/null)
  IFS='|' read -r s_n s_min s_max s_avg s_below s_in s_above s_spark <<<"$out"
  [[ $s_n$s_min$s_max$s_avg$s_below$s_in$s_above =~ ^[0-9]+$ ]] && (( s_n >= 2 ))
}

# print_stats: the "Last 24 h" submenu with the chart in its header.
print_stats() {
  local a b c lo hi
  compute_stats || return 0
  fmt_into a "$s_min"; fmt_into b "$s_max"; fmt_into c "$s_avg"; fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"
  echo "$T_STATS_TITLE  $s_spark | $NOOP"
  echo "--$(tr_ "$T_STATS_COUNT" "n=$s_n") | $NOOP"
  echo "--$(tr_ "$T_STATS_MINMAX" "a=$a" "b=$b" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_AVG" "a=$c" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_TIR" "lo=$lo" "hi=$hi" "u=$UNIT_TXT" "r=$s_in") | $NOOP"
  echo "--$(tr_ "$T_STATS_OUT" "b=$s_below" "a=$s_above") | $NOOP"
}

# --- GMI (estimated HbA1c) -----------------------------------------------------------------
# GMI (%) = 3.31 + 0.02392 * mean glucose (mg/dL) (Bergenstal et al., 2018). Computed from the log for the
# 14/30/90-day windows as the mean of hourly means (each hour counts once, so the density of entries, e.g.
# the 15-minute points from gap filling, does not distort the result). Coverage = hours with data / all hours of the window.
# A value is shown as reliable at coverage >= 70% (the CGM consensus recommendation). It is an estimate, not a
# lab result. The result is cached in cache/gmi and computed at most once an hour (three date calls, find and awk).
GMI_FILE="$CACHE_DIR/gmi"
GMI_MIN_COVERAGE=70
gmi_refresh() {
  local last=0 d t files=() f ts=""
  [ -r "$GMI_FILE" ] && read -r last < "$GMI_FILE"
  [[ $last =~ ^[0-9]+$ ]] && (( NOW - last < 3600 )) && return 0
  for d in 14 30 90; do
    t=$(date -r $(( NOW - d * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || return 0
    ts="$ts${ts:+,}$t"
  done
  while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -92 2>/dev/null)
  ensure_dir "${GMI_FILE%/*}"
  {
    echo "$NOW"
    (( ${#files[@]} )) && LC_ALL=C awk -F, -v thr="$ts" '
      function dn(y, m, d,   era, yoe, doy) {
        if (m <= 2) y--
        era = int(y / 400); yoe = y - era * 400
        doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
        return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      }
      BEGIN { split(thr, TT, ","); DD[1] = 14; DD[2] = 30; DD[3] = 90 }
      $1 == "date" { next }
      { key = $1 " " $2; v = $3 + 0; if (v <= 0) next
        split($1, D, "-"); split($2, T, ":")
        h = dn(D[1] + 0, D[2] + 0, D[3] + 0) * 24 + T[1]
        for (w = 1; w <= 3; w++) if (key >= TT[w]) {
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
  } > "$GMI_FILE.tmp.$$" 2>/dev/null && mv "$GMI_FILE.tmp.$$" "$GMI_FILE" 2>/dev/null
  return 0
}

# print_gmi: the GMI submenu for 14/30/90-day windows; the header shows the first reliable value.
print_gmi() {
  local d n line mean g cov best_g="" best_d="" rows="" disp
  (( GMI_ENABLED )) && [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 0
  gmi_refresh
  [ -r "$GMI_FILE" ] || return 0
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

# --- Sensor -----------------------------------------------------------------------------------
# The API reports the sensor activation time (sensor.a, epoch seconds) and the warm-up length in minutes
# (sensor.w). The wear time is not reported, so it comes from SENSOR_DAYS (14 by default). The values are
# cached in cache/sensor so that the line is also shown while offline.
SENSOR_FILE="$CACHE_DIR/sensor"
sensor_load() {
  local fa="" fw=""
  [ -r "$SENSOR_FILE" ] && read -r fa fw < "$SENSOR_FILE"
  if [ -z "$offline" ] && [[ $sens_a =~ ^[0-9]{9,11}$ ]]; then
    s_a=$sens_a; s_w=$sens_w
    [[ $s_w =~ ^[0-9]{1,3}$ ]] || s_w=0
    if [ "$fa $fw" != "$s_a $s_w" ]; then ensure_dir "${SENSOR_FILE%/*}"; echo "$s_a $s_w" > "$SENSOR_FILE" 2>/dev/null; fi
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

# print_sensor: one dropdown line with the sensor's age and remaining time. Orange when less than a day
# is left, red once the nominal wear time has passed; during warm-up it shows the minutes left.
print_sensor() {
  local el rem
  (( SENSOR_DAYS > 0 )) || return 0
  sensor_load
  [[ $s_a =~ ^[0-9]{9,11}$ ]] || return 0
  el=$(( NOW - s_a ))
  (( el >= 0 && el < 400 * 86400 )) || return 0           # ignore nonsense values
  if [[ $s_w =~ ^[0-9]+$ ]] && (( s_w > 0 && el < s_w * 60 )); then
    echo "$(tr_ "$T_SENSOR_WARMUP" "n=$(( (s_w * 60 - el + 59) / 60 ))")"; return 0
  fi
  rem=$(( SENSOR_DAYS * 86400 - el ))
  if (( rem > 0 )); then
    local line; line=$(tr_ "$T_SENSOR" "n=$(( el / 86400 + 1 ))" "t=$SENSOR_DAYS" "l=$(fmt_span "$rem")")
    if (( rem < 86400 )); then echo "$line | color=orange"; else echo "$line"; fi
  else
    echo "$(tr_ "$T_SENSOR_EXPIRED" "l=$(fmt_span $(( -rem )))") | color=red"
  fi
}

# Log only fresh, validated readings (not the last known one while offline).
if [ -z "$offline" ] && [ -n "${epoch:-}" ]; then
  backfill_log "$epoch"    # first fill the gap (entries older than the current one), then log the current reading
  log_reading "$epoch" "$val"
fi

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
  if [ -z "$offline" ] && (( age < STALE_MIN )); then check_alert "$val" "$arrow"
  else check_nodata_alert "$age"; fi
fi

# --- menu bar as an image --------------------------------------------------------------------
# The image (PNG, 2x) is drawn by AppKit through JavaScript for Automation (osascript, no dependencies) and
# cached in cache/img/<key>.b64, so drawing (about 0.1 s) happens only for a new
# value/arrow/colour combination. The normal and stale states are template images (templateImage: macOS
# tints them for a light/dark menu bar), red and orange are coloured images. The text goes to
# osascript only as an argument, never into the script code.
JXA='ObjC.import("AppKit");
function run(argv) {
  var text = argv[0], r = +argv[1], g = +argv[2], b = +argv[3], a = +argv[4], scale = 2;
  var font = $.NSFont.monospacedDigitSystemFontOfSizeWeight(13 * scale, $.NSFontWeightMedium);
  var color = $.NSColor.colorWithSRGBRedGreenBlueAlpha(r, g, b, a);
  var attrs = $.NSMutableDictionary.alloc.init;
  attrs.setObjectForKey(font, $.NSFontAttributeName);
  attrs.setObjectForKey(color, $.NSForegroundColorAttributeName);
  var str = $.NSString.stringWithString(text);
  var size = str.sizeWithAttributes(attrs);
  var w = Math.ceil(size.width) + 2, h = 22 * scale;
  var rep = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(null, w, h, 8, 4, true, false, $.NSDeviceRGBColorSpace, 0, 0);
  var ctx = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep);
  $.NSGraphicsContext.saveGraphicsState; $.NSGraphicsContext.setCurrentContext(ctx);
  str.drawAtPointWithAttributes($.NSMakePoint(1, (h - size.height) / 2), attrs);
  $.NSGraphicsContext.restoreGraphicsState;
  rep.size = $.NSMakeSize(w / scale, h / scale);
  var png = rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $());
  return ObjC.unwrap(png.base64EncodedStringWithOptions(0));
}'

# menubar_image TEXT KEY R G B A: prints a base64 PNG (from the cache or freshly drawn), returns 1 on failure.
menubar_image() {
  local text=$1 key=$2 f="$CACHE_DIR/img/$2.b64" b64=""
  [ -r "$f" ] && read -r b64 < "$f"
  # (the repetition limit of bash regexes on macOS is 255, so the length is checked separately)
  if ! { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); }; then
    b64=$(osascript -l JavaScript -e "$JXA" "$text" "$3" "$4" "$5" "$6" 2>/dev/null)
    { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); } || return 1
    ensure_dir "${f%/*}"; echo "$b64" > "$f" 2>/dev/null
  fi
  printf '%s' "$b64"
}

# print_menubar_title: the first menu line (text or image; falls back to text if drawing fails).
print_menubar_title() {
  local plain kind rgba key img param
  if [ "$MENUBAR_STYLE" = image ]; then
    plain=${stale//$'\xef\xb8\x8f'/}                 # "⚠️" -> "⚠" (text glyph, not emoji: fits the template)
    case $color in
      *red*)    kind=r; rgba="1 0.23 0.19 1"; param=image ;;
      *orange*) kind=o; rgba="1 0.58 0 1";    param=image ;;
      *gray*)   kind=g; rgba="0 0 0 0.55";    param=templateImage ;;
      *)        kind=n; rgba="0 0 0 1";       param=templateImage ;;
    esac
    key="${kind}_${trend}_${vtxt//[^0-9]/p}_${plain//[^A-Za-z0-9]/_}"
    # shellcheck disable=SC2086
    if img=$(menubar_image "$vtxt $arrow$plain" "$key" $rgba); then
      echo "| $param=$img"
      echo "---"
      echo "$vtxt $UNIT_TXT $arrow$stale"      # the value also as text (readability, screen readers)
      return 0
    fi
  fi
  echo "${vtxt} ${arrow}${stale}${color}"
  echo "---"
}

color=""
(( val < GLUCOSE_LOW ))  && color=" | color=red"
(( val > GLUCOSE_HIGH )) && color=" | color=orange"
[ -n "$stale" ] && [ -z "$color" ] && color=" | color=gray"

print_menubar_title
# We format the measurement time ourselves, from the epoch (local time). Raw API text would reach the menu, where
# "|" starts SwiftBar parameters (injection of e.g. shell=), so we never print it.
echo "$T_MEASURED: $when_txt ($age_txt)"
[ -n "$delta_txt" ] && echo "$delta_txt"
print_sensor
if [ -n "$offline" ]; then
  echo "$T_OFFLINE_MSG | color=red"
  echo "$(reason_text) | color=red"
elif [ -n "$stale" ]; then
  echo "$T_STALE_MSG | color=red"
fi
print_stats
print_gmi
print_footer
exit 0
