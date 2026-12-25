# --- Data ---
# Data: what is computed from the readings: the change since the last one, the last 24 hours, the GMI and the numbers of the sensor.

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

# compute_stats [today]: statistics from the log for the last 24 h (with "today": since midnight, from the file of today only) (today's and yesterday's file): count, min, max, mean,
# share of readings below/in/above the range, variability (SD and CV), the low episodes (count, total minutes,
# lowest value), the number of hours with data and an hourly text chart (fixed scale 40-300 mg/dL, "·" = no
# data in that hour). One `date` and one `awk`. A low episode is a run of readings below the lower threshold
# with gaps of at most 20 minutes.
compute_stats() {
  local y t24 f1 f2 out since=$(( NOW - 86400 )) hh mm ss
  s_n=""
  [ -n "$LOG_DIR" ] && (( STATS_ENABLED )) && [ -n "$d_file" ] || return 1
  IFS='|' read -r y t24 <<<"$(date -r $(( NOW - 86400 )) '+%d-%m-%Y|%Y-%m-%d %H:%M' 2>/dev/null)"
  [ -n "$t24" ] || return 1
  f1="$LOG_DIR/$y.log"; f2="$LOG_DIR/$d_file.log"
  if [ "${1:-}" = today ]; then                         # from midnight: only the file of today
    IFS='|' read -r t24 hh mm ss <<<"$(date -r "$NOW" '+%Y-%m-%d 00:00|%H|%M|%S' 2>/dev/null)"
    [ -n "$t24" ] || return 1
    since=$(( NOW - 10#$hh * 3600 - 10#$mm * 60 - 10#$ss )); f1=$f2; f2=/dev/null
  fi
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$y" != "$d_file" ] || f2=/dev/null
  out=$(LC_ALL=C awk -F, -v thr="$t24" -v thre="$since" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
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

# GMI (%) = 3.31 + 0.02392 * mean glucose (mg/dL) (Bergenstal et al., 2018). Computed from the log for the
# 14/30/90-day windows as the mean of hourly means (each hour counts once, so the density of entries, e.g.
# the 15-minute points from gap filling, does not distort the result). Coverage = hours with data / all hours of the window.
# A value is shown as reliable at coverage >= 70% (the CGM consensus recommendation). It is an estimate, not a
# lab result. The result is cached in cache/gmi and recomputed at most once an hour, in a background job so that it
# never delays a refresh (see gmi_refresh).
GMI_FILE="$CACHE_DIR/gmi"

GMI_MIN_COVERAGE=70

gmi_compute() {
  local d t files=() f ts="" tes=""
  for d in 14 30 90; do
    t=$(date -r $(( NOW - d * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || return 1
    ts="$ts${ts:+,}$t"; tes="$tes${tes:+,}$(( NOW - d * 86400 ))"
  done
  while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -92 2>/dev/null)
  {
    echo "$NOW"
    (( ${#files[@]} )) && LC_ALL=C awk -F, -v thr="$ts" -v thre="$tes" '
      function dn(y, m, d,   era, yoe, doy) {
        if (m <= 2) y--
        era = int(y / 400); yoe = y - era * 400
        doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
        return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      }
      BEGIN { split(thr, TT, ","); split(thre, TE, ","); DD[1] = 14; DD[2] = 30; DD[3] = 90 }
      $1 == "date" { next }
      { key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0; v = $3 + 0; if (v <= 0) next
        split($1, D, "-"); split($2, T, ":")
        h = dn(D[1] + 0, D[2] + 0, D[3] + 0) * 24 + T[1]
        for (w = 1; w <= 3; w++) if (ep ? ep >= TE[w] : key >= TT[w]) {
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
  } > "$GMI_FILE.tmp.$$" 2>/dev/null
  mv "$GMI_FILE.tmp.$$" "$GMI_FILE" 2>/dev/null || rm -f "$GMI_FILE.tmp.$$"
}

# gmi_refresh: when the cached result is older than an hour, recompute it in a BACKGROUND job (with a lock, so only one
# runs), and keep showing the previous result meanwhile. With a long log history the computation takes a couple of
# seconds, which must never delay the menu bar. The very first run has nothing to show yet ("calculating...").
gmi_refresh() {
  local last lock="$GMI_FILE.lock"
  state_load "$GMI_FILE" last && (( NOW - last < 3600 )) && return 0
  ensure_dir "${GMI_FILE%/*}"
  if ! ( set -C; : > "$lock" ) 2>/dev/null; then
    [ -n "$(find "$lock" -mmin +5 2>/dev/null)" ] && rm -f "$lock"       # a job that died: forget its lock
    return 0
  fi
  ( gmi_compute; rm -f "$lock" ) </dev/null >/dev/null 2>&1 &
  return 0
}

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
