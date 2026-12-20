# --- the one-shot command line modes ---------------------------------------------------------------------------
# dispatch_mode ARGS: `script --report DAYS`, `--export DAYS|all`, `--snooze MINUTES|morning|off` and `--note ...` are started
# from the Tools / Notes / Alerts / Reports menus (or a terminal). Each mode does its job and ends the script; any other
# argument (or none: SwiftBar's normal refresh) falls through to the menu below.
dispatch_mode() {
  case ${1:-} in
    --report) generate_report "${2:-14}" ;;
    --export) generate_export "${2:-30}" ;;
    --pdf)    pdf_cmd "${2:-14}" ;;
    --visit)  CGM_REPORT_BRIEF=1 pdf_cmd "${2:-14}" ;;
    --snooze) snooze_cmd "${2:-}" ;;
    --note)   shift; note_cmd "$@" ;;
    --show-error) show_error_cmd ;;
    --doctor) doctor_cmd "${2:-}" ;;
    --setup) setup_cmd ;;
    --toggle) toggle_cmd "${2:-}" ;;
  esac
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

# compute_stats: statistics from the log for the last 24 h (today's and yesterday's file): count, min, max, mean,
# share of readings below/in/above the range, variability (SD and CV), the low episodes (count, total minutes,
# lowest value), the number of hours with data and an hourly text chart (fixed scale 40-300 mg/dL, "·" = no
# data in that hour). One `date` and one `awk`. A low episode is a run of readings below the lower threshold
# with gaps of at most 20 minutes.
compute_stats() {
  local y t24 f1 f2 out
  s_n=""
  [ -n "$LOG_DIR" ] && (( STATS_ENABLED )) && [ -n "$d_file" ] || return 1
  IFS='|' read -r y t24 <<<"$(date -r $(( NOW - 86400 )) '+%d-%m-%Y|%Y-%m-%d %H:%M' 2>/dev/null)"
  [ -n "$t24" ] || return 1
  f1="$LOG_DIR/$y.log"; f2="$LOG_DIR/$d_file.log"
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$y" != "$d_file" ] || f2=/dev/null
  out=$(LC_ALL=C awk -F, -v thr="$t24" -v thre="$(( NOW - 86400 ))" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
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

# print_stats: the "Last 24 h" submenu with the chart in its header. When the log covers less than 23 of the
# 24 hours the header says how many hours of data the numbers are based on.
print_stats() {
  local a b c lo hi sd lowest title
  compute_stats || return 0
  fmt_into a "$s_min"; fmt_into b "$s_max"; fmt_into c "$s_avg"; fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"
  fmt_into sd "$s_sd"
  title=$T_STATS_TITLE
  (( s_hrs < 23 )) && title=$(tr_ "$T_STATS_TITLE_PART" "h=$s_hrs")
  echo "$title  $s_spark | $NOOP"
  echo "--$(tr_ "$T_STATS_COUNT" "n=$s_n") | $NOOP"
  echo "--$(tr_ "$T_STATS_MINMAX" "a=$a" "b=$b" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_AVG" "a=$c" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_TIR" "lo=$lo" "hi=$hi" "u=$UNIT_TXT" "r=$s_in") | $NOOP"
  echo "--$(tr_ "$T_STATS_OUT" "b=$s_below" "a=$s_above") | $NOOP"
  if (( TIR_TARGET > 0 )); then
    local gf=$(( s_in * 10 / TIR_TARGET )) gb="" gi gs
    (( gf > 10 )) && gf=10
    for (( gi = 0; gi < 10; gi++ )); do (( gi < gf )) && gb="$gb▰" || gb="$gb▱"; done
    if (( s_in >= TIR_TARGET )); then gs=$(tr_ "$T_STATS_GOAL_MET" "r=$s_in"); else gs=$(tr_ "$T_STATS_GOAL_TODO" "d=$(( TIR_TARGET - s_in ))" "r=$s_in"); fi
    echo "--$(tr_ "$T_STATS_GOAL" "g=$TIR_TARGET" "bar=$gb" "st=$gs") | $NOOP"
  fi
  echo "--$(tr_ "$T_STATS_VAR" "s=$sd" "u=$UNIT_TXT" "c=$s_cv") | $NOOP"
  if (( s_epn > 0 )); then     # low episodes: count, total minutes and the lowest value
    fmt_into lowest "$s_eplow"
    echo "--$(tr_ "$T_STATS_LOWS" "lo=$lo" "n=$s_epn" "m=$s_epmin" "v=$lowest" "u=$UNIT_TXT") | $NOOP"
  fi
}

