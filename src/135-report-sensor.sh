# --- Report ---
# Report: the first days of a new sensor compared with the sensor before it (a page of its own, by hand or after the change).

# SENSOR_AWK: the numbers and the chart of the sensor change report. Input: the log lines sorted by time. -v ps/pe and cs/ce: the windows [start, end) of the
# previous and of the current sensor (epochs), hp/hc: their length in hours, lo/hi: the limits, mmol, lab1/lab2: the names in the legend. Records: "W|i|n|mean|sd|
# in|below|above|hours|lows" per window (i = 1 previous, 2 current), then "SC|<svg element>" lines.
SENSOR_AWK='
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
function yy(v) { if (v < 40) v = 40; if (v > 300) v = 300; return top + ph * (300 - v) / 260 }
BEGIN { FS = ","; left = 46; top = 8; pw = 720 - left - 12; ph = 190 }
$5 ~ /^[0-9]+$/ && length($5) >= 9 && $3 + 0 > 0 {
  ep = $5 + 0; v = $3 + 0
  if (ep == lastep) next; lastep = ep
  if (ep >= ps && ep < pe) { w = 1; st = ps } else if (ep >= cs && ep < ce) { w = 2; st = cs } else next
  b = int((ep - st) / 3600)
  n[w]++; sum[w] += v; sq[w] += v * v
  if (v < lo) { bel[w]++; if (!lastlow[w] || ep - lastlow[w] > 1200) lows[w]++; lastlow[w] = ep } else if (v > hi) abv[w]++; else inr[w]++
  hs[w, b] += v; hc[w, b]++; if (!((w, b) in seen)) { seen[w, b] = 1; hrs[w]++ }
}
END {
  for (w = 1; w <= 2; w++) {
    if (n[w] == 0) continue
    m = sum[w] / n[w]; var = sq[w] / n[w] - m * m; if (var < 0) var = 0
    printf "W|%d|%d|%.9f|%.9f|%d|%d|%d|%d|%d\n", w, n[w], m, sqrt(var), inr[w] * 100 / n[w] + 0.5, bel[w] * 100 / n[w] + 0.5, abv[w] * 100 / n[w] + 0.5, hrs[w], lows[w]
  }
  printf "SC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  printf "SC|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", left, yy(hi), pw, yy(lo) - yy(hi)
  for (g = 50; g <= 300; g += 50) {
    printf "SC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, yy(g), left + pw, yy(g)
    printf "SC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yy(g) + 4, fv(g)
  }
  step = (hp > 48 ? 12 : (hp > 24 ? 6 : 3))
  for (g = 0; g <= hp; g += step) {
    gx = left + pw * g / hp
    printf "SC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"#ddd\"/>\n", gx, top, gx, top + ph
    printf "SC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%d h</text>\n", gx, top + ph + 15, g
  }
  split("#0b6fa4 #d35400", col, " "); lab[1] = lab1; lab[2] = lab2
  for (w = 1; w <= 2; w++) {
    np = 0
    for (b = 0; b < hp; b++) if (hc[w, b] > 0) { np++; Mx[np] = left + pw * (b + 0.5) / hp; My[np] = yy(hs[w, b] / hc[w, b]) }
    if (np >= 2) printf "SC|<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><title>%s</title></path>\n", smoothpath(np, "M"), col[w], lab[w]
    lx = left + (w - 1) * 170
    printf "SC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"%s\" stroke-width=\"2\"/>\n", lx, top + ph + 30, lx + 18, top + ph + 30, col[w]
    printf "SC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s</text>\n", lx + 22, top + ph + 34, lab[w]
  }
}'

# sensor_starts: the starts of the sensors recorded in events.csv, oldest first, one epoch per line.
sensor_starts() {
  [ -r "$LOG_DIR/events.csv" ] || return 0
  awk -F, '$4 == "sensor_start" && length($1) >= 9 && $1 ~ /^[0-9]+$/ { print $1 }' "$LOG_DIR/events.csv" 2>/dev/null | sort -n | uniq
}
# sensor_starts_known: succeeds when events.csv holds the starts of two sensors or more (no process is started).
sensor_starts_known() {
  local n=0 l
  [ -n "$LOG_DIR" ] && [ -r "$LOG_DIR/events.csv" ] || return 1
  while IFS= read -r l; do [[ $l == *,sensor_start ]] && n=$(( n + 1 )); done < "$LOG_DIR/events.csv"
  (( n >= 2 ))
}

# sensor_report DEST: writes the page of the first 72 hours (or as many as the current sensor has) of the current sensor next to the same hours of the sensor
# before it. Fails (and says why on the standard error) without a log, with the start of one sensor only, or when the current sensor is under 6 hours old.
sensor_report() {
  local dest=$1 starts cs ps L hp pe ce mp mc w out lab1 lab2 u=$UNIT_TXT
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || { echo "$T_REP_NOLOG" >&2; return 1; }
  starts=$(sensor_starts)
  [ "$(grep -c . <<<"$starts")" -ge 2 ] || { echo "$T_SC_NOSENSORS" >&2; return 1; }
  cs=$(tail -n 1 <<<"$starts"); ps=$(tail -n 2 <<<"$starts" | head -n 1)
  L=$(( NOW - cs )); (( L > 259200 )) && L=259200
  (( L >= 21600 )) || { echo "$T_SC_TOOEARLY" >&2; return 1; }
  hp=$(( L / 3600 )); L=$(( hp * 3600 ))
  pe=$(( ps + L )); (( pe > cs )) && pe=$cs
  ce=$(( cs + L ))
  lab1="$(date -r "$ps" +%Y-%m-%d) $T_SC_PREVIOUS"; lab2="$(date -r "$cs" +%Y-%m-%d) $T_SC_CURRENT"
  local days=$(( (NOW - ps) / 86400 + 3 )) files=()
  while IFS= read -r w; do files+=("$w"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -"$days" 2>/dev/null)
  (( ${#files[@]} )) || { echo "no log files" >&2; return 1; }
  out=$(cat "${files[@]}" 2>/dev/null | sort -t, -k1,1 -k2,2 -k5,5n | LC_ALL=C awk -v ps="$ps" -v pe="$pe" -v cs="$cs" -v ce="$ce" -v hp="$hp" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" \
        -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" -v lab1="$(html_esc "$lab1")" -v lab2="$(html_esc "$lab2")" "$SMOOTH_AWK"$'\n'"$SENSOR_AWK" 2>/dev/null)
  grep -q '^W|2|' <<<"$out" || { echo "$T_SC_NODATA" >&2; return 1; }
  ensure_dir "${dest%/*}" || return 1
  {
    report_head "$T_SC_TITLE"
    echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_SC_INTRO" "h=$hp" "c=$(date -r "$cs" '+%Y-%m-%d %H:%M')" "p=$(date -r "$ps" '+%Y-%m-%d %H:%M')")") &middot; $(html_esc "$(tr_ "$T_REP_GENERATED" "t=$(date '+%d-%m-%Y %H:%M' 2>/dev/null)")")</p>"
    if (( NOW - cs < 259200 )); then echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_SC_PARTIAL" "h=$hp")")</p>"; fi
    echo "<h2>$(html_esc "$T_SC_COMPARE")</h2>"
    echo "<table><tr><th></th><th>$(html_esc "$lab1")</th><th>$(html_esc "$lab2")</th><th>$(html_esc "$T_REP_CMP_DELTA")</th></tr>"
    local r1 r2 n1 m1 s1 in1 b1 a1 h1 l1 n2 m2 s2 in2 b2 a2 h2 l2 t1 t2 d
    r1=$(grep -m1 '^W|1|' <<<"$out"); r2=$(grep -m1 '^W|2|' <<<"$out")
    IFS='|' read -r _ _ n1 m1 s1 in1 b1 a1 h1 l1 <<<"$r1"; IFS='|' read -r _ _ n2 m2 s2 in2 b2 a2 h2 l2 <<<"$r2"
    n1=${n1:-0}; m1=${m1:-0}; s1=${s1:-0}; in1=${in1:-0}; b1=${b1:-0}; a1=${a1:-0}; h1=${h1:-0}; l1=${l1:-0}
    sgn() { local x=$1; if (( x > 0 )); then printf '+%d' "$x"; else printf '%d' "$x"; fi; }
    sc_row() { echo "<tr><td>$(html_esc "$1")</td><td>$2</td><td>$3</td><td>$4</td></tr>"; }
    sc_row "$T_REP_READINGS" "$n1" "$n2" "$(sgn $(( n2 - n1 )))"
    sc_row "$T_REP_COVERAGE" "$(( h1 * 100 / hp ))%" "$(( h2 * 100 / hp ))%" "$(sgn $(( h2 * 100 / hp - h1 * 100 / hp )))"
    printf -v mp '%.0f' "$m1"; printf -v mc '%.0f' "$m2"
    d=$(( mc - mp )); t1=$mp; t2=$mc; fmt_into t1 "$mp"; fmt_into t2 "$mc"
    if [ "$GLUCOSE_UNIT" = mmol ]; then local ad=$d; (( ad < 0 )) && ad=$(( -ad )); local tt=$(( (ad * 10000 + 9009) / 18018 )); local dtxt="$(( tt / 10 )).$(( tt % 10 ))"; (( d > 0 && tt > 0 )) && dtxt="+$dtxt"; (( d < 0 && tt > 0 )) && dtxt="-$dtxt"; else local dtxt; dtxt=$(sgn "$d"); fi
    sc_row "$T_REP_MEAN ($u)" "$t1" "$t2" "$dtxt"
    local cv1=0 cv2=0
    awk -v m="$m1" -v s="$s1" 'BEGIN { exit !(m > 0) }' && cv1=$(awk -v m="$m1" -v s="$s1" 'BEGIN { printf "%d", 100 * s / m + 0.5 }')
    awk -v m="$m2" -v s="$s2" 'BEGIN { exit !(m > 0) }' && cv2=$(awk -v m="$m2" -v s="$s2" 'BEGIN { printf "%d", 100 * s / m + 0.5 }')
    sc_row "$T_REP_CV" "${cv1}%" "${cv2}%" "$(sgn $(( cv2 - cv1 )))"
    sc_row "$T_REP_CMP_TIR" "${in1}%" "${in2}%" "$(sgn $(( in2 - in1 )))"
    sc_row "$T_REP_CMP_BELOW" "${b1}%" "${b2}%" "$(sgn $(( b2 - b1 )))"
    sc_row "$T_REP_CMP_ABOVE" "${a1}%" "${a2}%" "$(sgn $(( a2 - a1 )))"
    sc_row "$T_REP_CMP_LOWS" "$l1" "$l2" "$(sgn $(( l2 - l1 )))"
    echo "</table>"
    echo "<h2>$(html_esc "$T_SC_CHART")</h2><svg viewBox=\"0 0 720 236\" xmlns=\"http://www.w3.org/2000/svg\">"
    grep '^SC|<' <<<"$out" | sed 's/^SC|//'
    echo "<text x=\"41\" y=\"16\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">$UNIT_TXT</text></svg>"
    echo "<p class=\"muted\">$(html_esc "$T_SC_CHART_NOTE")</p>"
    echo "<p class=\"muted disc\">$(html_esc "$T_REP_DISCLAIMER")</p>"
    report_footer
    echo "</body></html>"
  } > "$dest.tmp.$$" 2>/dev/null
  mv "$dest.tmp.$$" "$dest" 2>/dev/null || { rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; return 1; }
  return 0
}

# `script --sensor-report` (Reports -> More... -> Sensor change report): makes the page report/sensor-change-<date of the start>.html and opens it.
sensor_report_cmd() {
  local cs dest
  cs=$(sensor_starts | tail -n 1)
  [[ $cs =~ ^[0-9]{9,11}$ ]] || { echo "$T_SC_NOSENSORS" >&2; show_note "$T_REP_AUTO_TITLE" "$T_SC_NOSENSORS"; return 1; }
  clean_report_tmp
  dest="$BASE/report/sensor-change-$(date -r "$cs" +%Y-%m-%d).html"
  sensor_report "$dest" 2>"$CACHE_DIR/sensor-report.err" || { local e; e=$(cat "$CACHE_DIR/sensor-report.err" 2>/dev/null); rm -f "$CACHE_DIR/sensor-report.err"; echo "$e" >&2; show_note "$T_REP_AUTO_TITLE" "${e:-$T_SC_NODATA}"; return 1; }
  rm -f "$CACHE_DIR/sensor-report.err"
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open "$dest" 2>/dev/null
  return 0
}

# auto_sensor_report: with SENSOR_REPORT_ON, 72 hours after a new sensor was started the report of its first days is saved to report/archive (sensor-<date>.html)
# and a notification says so, once per sensor (cache/sensor.report holds the start it was made for). It looks once an hour; the page is made by a background
# job, so the refresh is not slowed down.
auto_sensor_report() {
  (( SENSOR_REPORT_ON )) && sensor_starts_known || return 0
  local f="$CACHE_DIR/sensor.check" last cs done_cs dest
  state_load "$f" last
  (( NOW - last >= 3600 )) || return 0
  state_save "$f" "$NOW"
  cs=$(sensor_starts | tail -n 1)
  [[ $cs =~ ^[0-9]{9,11}$ ]] && (( NOW - cs >= 259200 )) || return 0
  state_load "$CACHE_DIR/sensor.report" done_cs
  (( done_cs == cs )) && return 0
  state_save "$CACHE_DIR/sensor.report" "$cs"
  dest="$BASE/report/archive/sensor-$(date -r "$cs" +%Y-%m-%d).html"
  ( sensor_report "$dest" >/dev/null 2>&1 && show_note "$T_REP_AUTO_TITLE" "$(tr_ "$T_SC_AUTO" "d=$(date -r "$cs" +%Y-%m-%d)")" ) </dev/null >/dev/null 2>&1 &
  return 0
}
