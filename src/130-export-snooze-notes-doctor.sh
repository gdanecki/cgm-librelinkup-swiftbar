# `script --export [DAYS|all]` (Tools -> Export CSV): writes the readings of the last DAYS days (default 30) or of
# all log files as one tidy CSV (sorted, duplicates dropped, always in mg/dL plus a mmol/L column when that is the
# display unit) to $BASE/export/ and reveals it in Finder.
generate_export() {
  local arg=${1:-30} days=0 t0="0000-00-00 00:00" dest f out
  local -a files=()
  case $arg in
    all) ;;
    *) [[ $arg =~ ^[0-9]{1,4}$ ]] && (( 10#$arg >= 1 && 10#$arg <= 3650 )) || arg=30
       days=$(( 10#$arg )); t0=$(date -r $(( NOW - days * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || exit 1 ;;
  esac
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_EXPORT_NOLOG" >&2; exit 1; fi
  if (( days > 0 )); then
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -$(( days + 2 )) 2>/dev/null)
  else
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' 2>/dev/null)
  fi
  (( ${#files[@]} )) || { echo "no log files" >&2; exit 1; }
  ensure_dir "$BASE/export" || exit 1
  clean_report_tmp
  dest="$BASE/export/glucose-$([ "$days" -gt 0 ] && echo "${days}d" || echo all).csv"
  cat "${files[@]}" | sort -t, -k1,1 -k2,2 -k5,5n | awk -F, -v thr="$t0" -v thre="$(( days > 0 ? NOW - days * 86400 : 0 ))" -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" '
    BEGIN { print "date,time,glucose_mg_dl,trend,epoch" (mmol ? ",glucose_mmol_l" : "") }
    $1 == "date" { next }
    { key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0
      id = (ep ? "e" ep : "k" key); if (id == lastkey || (ep ? ep < thre : key < thr)) next; lastkey = id
      v = $3 + 0; if (v <= 0) next
      printf "%s,%s,%d,%s,%s%s\n", $1, $2, v, $4, (ep ? ep : ""), (mmol ? sprintf(",%.1f", v / 18.0182) : "") }' > "$dest.tmp.$$" 2>/dev/null
  if ! mv "$dest.tmp.$$" "$dest" 2>/dev/null; then rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; exit 1; fi
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open -R "$dest" 2>/dev/null
  exit 0
}

# `script --snooze MINUTES|morning|off`: started from the Tools menu; sets or clears the alert snooze.
# "morning" = the next 07:00 local time. 1-1440 minutes are accepted.
snooze_cmd() {
  local arg=$1 until=0
  case $arg in
    off) rm -f "$SNOOZE_FILE"; exit 0 ;;
    morning) until=$(date -v7H -v0M -v0S +%s 2>/dev/null) || exit 1; (( until > NOW )) || until=$(( until + 86400 )) ;;
    *) if ! [[ $arg =~ ^[0-9]{1,4}$ ]] || (( 10#$arg < 1 || 10#$arg > 1440 )); then echo "usage: --snooze MINUTES|morning|off" >&2; exit 1; fi
       until=$(( NOW + 10#$arg * 60 )) ;;
  esac
  ensure_dir "${SNOOZE_FILE%/*}"; echo "$until" > "$SNOOZE_FILE" && exit 0
  exit 1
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
  local txt ago=0 undo=0 had d f ep
  [ -n "$LOG_DIR" ] || { echo "$T_NOTE_NOLOG" >&2; exit 1; }
  f="$LOG_DIR/notes.csv"
  while [ $# -gt 0 ]; do
    case $1 in
      --undo) undo=1; shift ;;
      --clear-recent)     # the recent notes of the menu start afresh: remember how many lines the notes file has now; nothing is deleted
        ensure_dir "$CACHE_DIR" || exit 1
        if [ -s "$f" ]; then ep=$(wc -l < "$f"); else ep=0; fi
        echo "${ep//[[:space:]]/}" > "$CACHE_DIR/recent.cleared" 2>/dev/null || exit 1
        exit 0 ;;
      --ago)
        if [ "${2:-}" = ask ]; then
          ago=$(note_dialog "$T_NOTE_AGO_PROMPT" "$T_NOTE_TITLE" 30) || exit 0
          ago=${ago//[[:space:]]/}
          if ! [[ $ago =~ ^[0-9]{1,4}$ ]] || (( 10#$ago < 1 || 10#$ago > 1440 )); then echo "$T_NOTE_BAD_AGO" >&2; exit 1; fi
          ago=$(( 10#$ago )); shift 2
        else
          if ! [[ ${2:-} =~ ^[0-9]{1,4}$ ]] || (( 10#$2 < 1 || 10#$2 > 1440 )); then echo "usage: --note [--ago MINUTES] TEXT" >&2; exit 1; fi
          ago=$(( 10#$2 )); shift 2
        fi ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  if (( undo )); then
    if [ -s "$f" ] && [ "$(sed -n '$p' "$f")" != "epoch,date,time,note" ]; then
      sed '$d' "$f" > "$f.tmp.$$" 2>/dev/null && mv "$f.tmp.$$" "$f" 2>/dev/null && exit 0
      rm -f "$f.tmp.$$"; exit 1
    fi
    echo "$T_NOTE_NOTHING_TO_UNDO" >&2; exit 1
  fi
  had=$#; txt=${1-}
  if (( ! had )); then
    txt=$(note_dialog "$T_NOTE_PROMPT" "$T_NOTE_TITLE" "") || exit 0          # Cancel: nothing to do
  fi
  txt=$(printf '%s' "${txt:0:400}" | LC_ALL=C tr -d '\000-\037\177' | tr ',' ';' | iconv -c -f UTF-8 -t UTF-8 2>/dev/null)
  txt=${txt:0:200}
  txt=${txt#"${txt%%[![:space:]]*}"}; txt=${txt%"${txt##*[![:space:]]}"}               # trim
  if [ -z "$txt" ]; then (( had )) && { echo "usage: --note [--ago MINUTES] TEXT" >&2; exit 1; }; exit 0; fi
  ensure_dir "$LOG_DIR" || exit 1
  ep=$(( NOW - ago * 60 ))
  d=$(date -r "$ep" '+%Y-%m-%d,%H:%M' 2>/dev/null) || exit 1
  { [ -s "$f" ] || echo "epoch,date,time,note" > "$f"; echo "$ep,$d,$txt" >> "$f"; } 2>/dev/null || exit 1
  exit 0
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
  exit 0
}

# `script --doctor [--open]`: checks the installation and the connection and prints a report (--open writes it to
# report/doctor.txt and opens it in the default text editor: Tools -> Diagnostics). Every line starts with OK, WARN, FAIL or
# INFO; the exit status is 1 when something FAILs. The report is meant to be pasted into a bug report: the e-mail is masked
# and no secret is printed (not the password, not the token). The only request it makes is the one a refresh makes anyway.
# It is in English whatever the language of the menu is.
doctor_cmd() {
  local out="" nfail=0 nwarn=0 p i f d mode sz n ep age t code rc
  dr_ok()   { out="$out$(printf 'OK    %s' "$1")"$'\n'; }
  dr_info() { out="$out$(printf 'INFO  %s' "$1")"$'\n'; }
  dr_warn() { out="$out$(printf 'WARN  %s' "$1")"$'\n'; nwarn=$(( nwarn + 1 )); }
  dr_fail() { out="$out$(printf 'FAIL  %s' "$1")"$'\n'; nfail=$(( nfail + 1 )); }
  dr_head() { out="$out"$'\n'"== $1"$'\n'; }
  dr_age()  { local s=$(( NOW - $1 )); (( s < 0 )) && s=0; if (( s < 3600 )); then printf '%d min ago' $(( s / 60 )); elif (( s < 172800 )); then printf '%d h ago' $(( s / 3600 )); else printf '%d d ago' $(( s / 86400 )); fi; }

  out="cgm-librelinkup-swiftbar $VERSION: diagnostics, $(date '+%Y-%m-%d %H:%M')"$'\n'"(safe to share: the e-mail address is masked and no password or token is shown)"$'\n'

  dr_head "System"
  dr_info "macOS $(sw_vers -productVersion 2>/dev/null || echo '?') ($(uname -m 2>/dev/null)), bash $BASH_VERSION, language ${LANG_CODE:-?}"
  if [[ $BASH_VERSION == 3.2* ]]; then dr_ok "bash 3.2 (the macOS /bin/bash, what SwiftBar uses)"
  else dr_info "not the macOS bash 3.2: results may differ from what SwiftBar sees"; fi
  for p in jq curl security osascript shasum; do
    if f=$(command -v "$p" 2>/dev/null); then dr_ok "$p: $f"; else dr_fail "$p not found (PATH: $PATH)"; fi
  done
  command -v jq >/dev/null 2>&1 && dr_info "$(jq --version 2>&1)"
  for p in iconv afplay open; do
    if f=$(command -v "$p" 2>/dev/null); then dr_ok "$p: $f"; else dr_warn "$p not found: some features will not work"; fi
  done

  dr_head "Plugin"
  local me=$SELF; [[ $me == /* ]] || me="$PWD/${me#./}"
  dr_info "script: $me"
  if [ -x "$me" ]; then dr_ok "the script is executable"; else dr_warn "the script is not executable (chmod +x)"; fi
  if safe_path "$me"; then dr_ok "the path is absolute and safe, so the menu actions (snooze, notes, reports) are shown"
  else dr_warn "the path is relative or contains characters other than letters, digits and ._/~+@-: the menu actions that start the script are hidden"; fi
  if [ -n "$I18N_DIR" ]; then dr_ok "translations: $I18N_DIR"; else dr_warn "no i18n folder found: English only"; fi
  if (( ${#WK[@]} == 0 )); then dr_ok "no configuration warnings"
  else for i in "${!WK[@]}"; do dr_warn "config: $(cfg_warn_text "$i")"; done; fi

  dr_head "Settings"
  if [ -r "$CONF" ]; then dr_ok "config file: $CONF"; else dr_warn "no config file ($CONF): defaults apply"; fi
  if [ -z "$EMAIL" ]; then dr_fail "LLU_EMAIL is not set (Tools -> Setup asks for it)"
  else dr_ok "LLU_EMAIL is set (${EMAIL:0:1}***@***)"; fi
  dr_info "region $REGION (API $API), unit $GLUCOSE_UNIT, range $GLUCOSE_LOW-$GLUCOSE_HIGH mg/dL, logging $( ((LOG_ENABLED)) && echo on || echo off)"
  if [ -n "$EMAIL" ]; then
    if security find-generic-password -s librelinkup -a "$EMAIL" >/dev/null 2>&1; then dr_ok "the password is in the Keychain (service librelinkup)"
    else dr_fail "no password in the Keychain: security add-generic-password -s librelinkup -a \"<your e-mail>\" -w"; fi
  fi

  dr_head "Folders"
  for d in "$BASE" "$CACHE_DIR" ${LOG_DIR:+"$LOG_DIR"}; do
    if [ ! -d "$d" ]; then dr_warn "$d does not exist yet (created on first use)"; continue; fi
    mode=$(stat -f %Lp "$d" 2>/dev/null)
    if ( : > "$d/.doctor.$$" ) 2>/dev/null; then rm -f "$d/.doctor.$$"; dr_ok "$d is writable (mode ${mode:-?})"; else dr_fail "$d is not writable"; fi
    [[ ${mode:-700} =~ ..[1-7]|.[1-7]. ]] && dr_warn "$d is readable by others (mode $mode; the plugin creates it as 700)"
  done

  dr_head "Server"
  if [ -z "$EMAIL" ]; then dr_info "skipped (no e-mail)"
  elif command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    if [ -f "$CACHE" ]; then api_get /llu/connections; else http "$API/llu/connections"; fi
    code=$HTTP_CODE; rc=${CURL_RC:-0}
    case $code in
      000) dr_fail "cannot reach $API ($(curl_why "$rc"))" ;;
      200) n=$(jq -r '.data | if type == "array" then length else 0 end' <<<"$HTTP_BODY" 2>/dev/null)
           dr_ok "the server answers (HTTP 200): $API"
           if [ "${n:-0}" = 0 ]; then dr_fail "the account follows nobody: accept the invitation in LibreLinkUp"
           elif (( n > 1 )); then
             if [ -n "$LLU_PATIENT" ]; then dr_info "the account follows $n people; LLU_PATIENT is '$LLU_PATIENT'"; else dr_warn "the account follows $n people and LLU_PATIENT is not set: the first one is shown"; fi
           else dr_ok "the account follows one person"; fi ;;
      401|403) if [ -f "$CACHE" ]; then dr_warn "the session was refused (HTTP $code): the next refresh signs in again"
               else dr_ok "the server answers (HTTP $code without a session: the next refresh signs in)"; fi ;;
      429) dr_warn "too many requests (HTTP 429): wait a few minutes" ;;
      *)   dr_fail "unexpected answer (HTTP $code)" ;;
    esac
  else dr_info "skipped (curl or jq missing)"; fi

  dr_head "Session and state"
  if [ -f "$CACHE" ]; then dr_ok "a session token is stored (cache/token, $(dr_age "$(stat -f %m "$CACHE" 2>/dev/null || echo "$NOW")"))"; else dr_info "no session token yet"; fi
  if [ -f "$LOGIN_FAIL" ]; then read -r t i code < "$LOGIN_FAIL"; dr_warn "the last sign-in was rejected ($i, HTTP $code, $(dr_age "${t:-$NOW}")): sign-in is paused for $LOGIN_BACKOFF_MIN min"; fi
  if [ -r "$LASTERR" ]; then { IFS= read -r ep; IFS= read -r t; IFS= read -r code; } < "$LASTERR"; dr_warn "the last failed request: ${t#https://} HTTP ${code:-?} ($(dr_age "${ep:-$NOW}")), see Tools / click the error line"; fi
  if [ -r "$LAST" ]; then dr_ok "a last reading is cached"; else dr_info "no cached reading yet"; fi
  snoozed && dr_info "alerts are snoozed until $(date -r "$snooze_until" +%H:%M)"
  [ -f "$CACHE_DIR/gmi.lock" ] && [ -n "$(find "$CACHE_DIR/gmi.lock" -mmin +10 2>/dev/null)" ] && dr_warn "a GMI lock older than 10 minutes is left over: rm cache/gmi.lock"

  dr_head "Logs"
  if [ -z "$LOG_DIR" ]; then dr_info "logging is off (LOG_ENABLED=0)"
  elif [ ! -d "$LOG_DIR" ]; then dr_info "no log folder yet"
  else
    local -a files=(); local old=0 total=0 newest=""
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' 2>/dev/null)
    for f in "${files[@]}"; do
      sz=$(wc -c < "$f" 2>/dev/null); total=$(( total + ${sz:-0} ))
      [ "$(head -n 1 "$f" 2>/dev/null)" = "$LOG_HEADER" ] || old=$(( old + 1 ))
      [ -z "$newest" ] || [ "$f" -nt "$newest" ] && newest=$f
    done
    if (( ${#files[@]} == 0 )); then dr_info "the log folder holds no logs yet"
    else
      dr_ok "${#files[@]} log files, $(( total / 1024 )) KB"
      (( old > 0 )) && dr_info "$old log file(s) in an older format (upgraded in place when next written)"
      ep=$(tail -n 1 "$newest" 2>/dev/null | cut -d, -f5)
      if [[ $ep =~ ^[0-9]{9,11}$ ]]; then age=$(( (NOW - ep) / 60 ))
        if (( age > 30 )); then dr_warn "the last logged reading is $(dr_age "$ep")"; else dr_ok "the last logged reading is $(dr_age "$ep")"; fi
      fi
    fi
    [ -f "$LOG_DIR/notes.csv" ] && dr_info "$(( $(wc -l < "$LOG_DIR/notes.csv") - 1 )) notes"
    [ -f "$LOG_DIR/events.csv" ] && dr_info "$(( $(wc -l < "$LOG_DIR/events.csv") - 1 )) sensor starts recorded"
  fi

  dr_head "Features"
  find_pdf_browser
  if [ -n "$PDF_BIN" ]; then dr_ok "Save as PDF will use $PDF_BIN"
  else dr_info "no Chromium-based browser found for Save as PDF (Chrome, Edge, Brave, Chromium, or PDF_BROWSER): the report is opened instead"; fi
  if (( ALERT_LOW_NIGHT > 0 || ALERT_HIGH_NIGHT > 0 )); then
    local nl nh nowtxt=""; fmt_into nl "${ALERT_LOW_NIGHT:-0}"; fmt_into nh "${ALERT_HIGH_NIGHT:-0}"
    set_alert_limits; if (( A_LOW != GLUCOSE_LOW || A_HIGH != GLUCOSE_HIGH )); then nowtxt="; in force now"; fi
    dr_info "night limits from $(printf '%02d' "$NIGHT_START"):00 to $(printf '%02d' "$NIGHT_END"):00: low $( ((ALERT_LOW_NIGHT)) && echo "$nl" || echo "as by day"), high $( ((ALERT_HIGH_NIGHT)) && echo "$nh" || echo "as by day") $UNIT_TXT$nowtxt"
  else dr_info "no night limits (ALERT_LOW_NIGHT, ALERT_HIGH_NIGHT)"; fi
  if [ -n "$QUIET_DAY$QUIET_WEEKEND" ]; then
    set_quiet_now; dr_info "quiet hours: ${QUIET_HOURS:-none}${QUIET_HOURS_WEEKEND:+, at weekends $QUIET_HOURS_WEEKEND}$( ((QUIET_NOW)) && echo "; in force now, until $QUIET_END" )"
  else dr_info "no quiet hours (QUIET_HOURS)"; fi
  sensor_load
  if [[ $s_a =~ ^[0-9]{9,11}$ ]] && compute_sensor_stats; then dr_ok "the current sensor has $ss_n readings in the log since $(date -r "$s_a" '+%Y-%m-%d %H:%M')"
  else dr_info "no statistics for the current sensor yet (needs logging and 30 readings since it started)"; fi
  local tmpn; tmpn=$(find "$BASE/report" "$BASE/export" -maxdepth 2 -name '*.tmp.*' 2>/dev/null | wc -l | tr -d ' ')
  if (( tmpn > 0 )); then dr_info "$tmpn temporary report file(s) left over (removed after an hour, at the next report)"; fi

  dr_head "SwiftBar"
  # pgrep says 0 = found, 1 = nothing found, anything else = it could not look at the processes (a restricted environment, e.g. a sandboxed terminal);
  # only "nothing found" is a warning, and then a second look with ps and lsappinfo before saying so.
  pgrep -x SwiftBar >/dev/null 2>&1; local pg=$?
  # shellcheck disable=SC2009
  if (( pg == 0 )); then dr_ok "SwiftBar is running"
  elif ps -axco comm 2>/dev/null | grep -qx SwiftBar || lsappinfo list 2>/dev/null | grep -q 'com.ameba.SwiftBar'; then dr_ok "SwiftBar is running"
  elif (( pg == 1 )); then dr_warn "SwiftBar is not running"
  else dr_info "could not tell whether SwiftBar is running (pgrep failed with status $pg: no access to the list of processes from here)"; fi
  d=$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null)
  if [ -n "$d" ] && [ -d "$d" ]; then
    dr_info "plugin folder: $d"
    n=0; local others=""
    while IFS= read -r f; do
      case ${f##*/} in
        cgm-librelinkup-swiftbar.*) n=$(( n + 1 )) ;;
        *.lang|config|i18n|cache|log|*.csv) others="$others ${f##*/}" ;;
      esac
    done < <(find "$d" -maxdepth 1 -mindepth 1 2>/dev/null)
    (( n > 1 )) && dr_warn "$n copies of the plugin in the folder: each one fetches and alerts on its own (fine only for two different people)"
    [ -n "$others" ] && dr_warn "files that are not plugins in the plugin folder (SwiftBar treats every file there as a plugin):$others"
    [ -z "$others" ] && dr_ok "the plugin folder holds no stray files"
  else dr_info "the SwiftBar plugin folder could not be read from its preferences"; fi

  out="$out"$'\n'"Result: $nfail problems, $nwarn warnings"$'\n'
  if [ "${1:-}" = --open ]; then
    ensure_dir "$BASE/report" && printf '%s' "$out" > "$BASE/report/doctor.txt" 2>/dev/null && open -t "$BASE/report/doctor.txt" 2>/dev/null
    echo "$BASE/report/doctor.txt"
  else printf '%s' "$out"; fi
  (( nfail == 0 )); exit
}

