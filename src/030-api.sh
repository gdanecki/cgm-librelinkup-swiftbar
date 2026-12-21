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
