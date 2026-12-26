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
