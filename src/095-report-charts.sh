# --- Report ---
# Report: the chart of a day, the chart of the meals and the highlighting of the notes.

# DAY_AWK: the 24-hour chart of one day for the report (SVG elements, one per line, prefixed DC|). Input: the day's CSV log file;
# -v d=DATE; the marks (notes and sensor starts) come in the environment variable CGM_DAYMARK, one per line: "N|index|HH:MM|text"
# or "S|HH:MM". The readings are averaged in 5-minute buckets and the line breaks where there is a gap of over 30 minutes.
DAY_AWK='
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
function yy(v) { if (v < 40) v = 40; if (v > 300) v = 300; return top + ph * (300 - v) / 260 }
function xm(m) { return left + pw * m / 1440 }
function flush(   i, w) {                    # one run of readings (no gap of more than 30 minutes): a soft halo, the area under it and the curve, all coloured by the glucose
  if (np > 1) {
    seg++
    printf "DC|<defs><path id=\"%sp%d\" d=\"%s\"/></defs>\n", gid, seg, smoothpath(np, "M")
    printf "DC|<path d=\"%s L%.1f,%.1f L%.1f,%.1f Z\" fill=\"url(#%s)\" fill-opacity=\"0.2\"/>\n", smoothpath(np, "M"), Mx[np], yy(40), Mx[1], yy(40), gid
    for (w = 15; w >= 3; w -= 2)                   # seven translucent strokes, wide to narrow: where they pile up the colour is denser, so it fades out from the curve
      printf "DC|<use href=\"#%sp%d\" fill=\"none\" stroke=\"url(#%s)\" stroke-width=\"%d\" stroke-opacity=\"0.09\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>\n", gid, seg, gid, w
    printf "DC|<use href=\"#%sp%d\" fill=\"none\" stroke=\"url(#%s)\" stroke-width=\"2.2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>\n", gid, seg, gid
  } else if (np == 1) printf "DC|<circle cx=\"%.1f\" cy=\"%.1f\" r=\"2.2\" fill=\"url(#%s)\"/>\n", Mx[1], My[1], gid
  np = 0 }
# gradstop(v, colour): a stop of the colour gradient at the glucose value v (the gradient runs from 300 mg/dL at the top to 40 at the bottom)
function gradstop(v, col) { return sprintf("<stop offset=\"%.4f\" stop-color=\"%s\"/>", (300 - v) / 260, col) }
BEGIN { W = 720; H = 256; left = 46; top = 24; pw = W - left - 12; ph = H - top - 30; FS = "," }
$1 == d { split($2, T, ":"); m = T[1] * 60 + T[2]; v = $3 + 0; if (v <= 0) next
  b = int(m / 5); bs[b] += v; bc[b]++ }
END {
  printf "DC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  printf "DC|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", left, yy(hi), pw, yy(lo) - yy(hi)
  for (g = 50; g <= 300; g += 50) {
    printf "DC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, yy(g), left + pw, yy(g)
    printf "DC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yy(g) + 4, fv(g)
  }
  for (hh = 0; hh <= 24; hh += 3) printf "DC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%02d:00</text>\n", xm(hh * 60), H - 10, hh
  # The colour of the curve follows the glucose: very high, high, in range, low and very low, melting into each other around the limits (a gradient
  # in the coordinates of the chart, so the line changes colour at the right height whatever the shape of the curve).
  tz = 6                                        # half the width, in mg/dL, of the blend around a limit
  printf "DC|<defs><linearGradient id=\"%s\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" y1=\"%.1f\" x2=\"0\" y2=\"%.1f\">", gid, yy(300), yy(40)
  printf "%s%s%s%s", gradstop(300, "#c76a00"), gradstop(250 + tz, "#c76a00"), gradstop(250 - tz, "#f0a020"), gradstop(hi + tz, "#f0a020")
  printf "%s%s%s%s", gradstop(hi - tz, "#2e9b4a"), gradstop(lo + tz, "#2e9b4a"), gradstop(lo - tz, "#e5322d"), gradstop(54 + tz, "#e5322d")
  printf "%s%s</linearGradient></defs>\n", gradstop(54 - tz, "#a0151b"), gradstop(40, "#a0151b")
  lastb = -99; np = 0
  for (b = 0; b < 288; b++) if (bc[b] > 0) {
    v = bs[b] / bc[b]
    if (b - lastb > 6) flush()
    np++; Mx[np] = xm(b * 5 + 2.5); My[np] = yy(v); lastb = b
  }
  flush()
  nmk = split(ENVIRON["CGM_DAYMARK"], mk, "\n")
  for (i = 1; i <= nmk; i++) if (mk[i] != "") {
    kind = substr(mk[i], 1, 1)
    if (kind == "N") { rest = substr(mk[i], 3); idx = substr(rest, 1, index(rest, "|") - 1); rest = substr(rest, index(rest, "|") + 1)
                       tm = substr(rest, 1, index(rest, "|") - 1); txt = substr(rest, index(rest, "|") + 1); col = "#666" }
    else { idx = "S"; tm = substr(mk[i], 3); txt = sensor; col = "#c76a00" }
    split(tm, T, ":"); x = xm(T[1] * 60 + T[2])
    if (kind == "N") printf "DC|<g class=\"nm\" data-k=\"%s-%s\">\n", gid, idx
    printf "DC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"%s\" stroke-dasharray=\"3 3\"/>\n", x, top, x, top + ph, col
    printf "DC|<circle cx=\"%.1f\" cy=\"%d\" r=\"7\" fill=\"%s\"><title>%s %s</title></circle>\n", x, top + 8, col, tm, txt
    printf "DC|<text x=\"%.1f\" y=\"%d\" font-size=\"9\" text-anchor=\"middle\" fill=\"#fff\">%s</text>\n", x, top + 11, idx
    if (kind == "N") printf "DC|</g>\n"
  }
}'

# render_day_chart DATE ID: the chart of one day (the log file of that date, its notes and the sensor starts) and the numbered notes.
# A few lines of script: hovering over a note number in a day chart highlights its text under the chart, and the other way round.
NOTE_HL_JS='<script>(function(){if(window.nhl)return;window.nhl=1;function m(e,on){var t=e.target.closest&&e.target.closest("[data-k]");if(!t)return;var k=t.getAttribute("data-k"),a=document.querySelectorAll("[data-k]");for(var i=0;i<a.length;i++)if(a[i].getAttribute("data-k")===k)a[i].classList[on?"add":"remove"]("hl")}document.addEventListener("mouseover",function(e){m(e,1)});document.addEventListener("mouseout",function(e){m(e,0)})})()</script>'

render_day_chart() {
  local date=$1 gid=$2 f marks="" i=0 nd nt nx list="" ln
  f="$LOG_DIR/${date:8:2}-${date:5:2}-${date:0:4}.log"
  [ -r "$f" ] || return 0
  while IFS=, read -r _ nd nt nx; do
    [ "$nd" = "$date" ] || continue
    i=$(( i + 1 )); marks="${marks}N|$i|$nt|$(html_esc "$nx")"$'\n'; list="$list<span class=\"ni\" data-k=\"$gid-$i\">$i $nt $(html_esc "$nx")</span>; "
  done <<<"$nrows"
  if [ -r "$LOG_DIR/events.csv" ]; then
    while IFS= read -r ln; do marks="${marks}S|$ln"$'\n'; done < <(awk -F, -v d="$date" '$4 == "sensor_start" && $2 == d { print $3 }' "$LOG_DIR/events.csv" 2>/dev/null)
  fi
  echo "<svg viewBox=\"0 0 720 256\" xmlns=\"http://www.w3.org/2000/svg\">"
  CGM_DAYMARK="$marks" LC_ALL=C awk -v d="$date" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" \
    -v sensor="$(html_esc "$T_REP_SENSOR_START")" -v gid="$gid" "$SMOOTH_AWK"$'\n'"$DAY_AWK" "$f" 2>/dev/null | sed 's/^DC|//'
  echo "<text x=\"41\" y=\"16\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">$UNIT_TXT</text></svg>"
  [ -n "$list" ] && echo "<p class=\"muted\">${list%; }</p>$NOTE_HL_JS"
  return 0
}

# MEAL_AWK: the "change after a meal" chart of the report (SVG elements, prefixed MC|). Input: one line per meal note,
# "at|highest|minutes|after2h|word|c0|...|c14" (the readings every 15 minutes from 30 minutes before to 180 after the note), -F'|'.
# Every curve is the mean CHANGE from the glucose at the meal, so meals that started at different levels can be compared; there is
# one curve per meal word with at least two meals (up to six) and a thick black one for all meals.
MEAL_AWK='
function fdv(v,   t) { t = mmol ? sprintf("%+.1f", v / 18.0182) : sprintf("%+d", (v < 0 ? v - 0.5 : v + 0.5)); return (t == "+0" || t == "-0" || t == "+0.0" || t == "-0.0") ? "0" : t }
function xk(k) { return left + pw * k / 14 }
function yv(v) { return top + ph * (ymax - v) / (ymax - ymin) }
BEGIN { W = 720; H = 300; left = 46; top = 10; pw = W - left - 14; ph = 210
  split("#0b6fa4 #c76a00 #2e9b4a #8e44ad #16a085 #d35400", pal, " ") }
NF >= 20 && $1 != "" {
  w = tolower($5); if (!(w in seen)) { seen[w] = ++ng; gname[ng] = $5 }
  g = seen[w]; gn[g]++; an++
  for (k = 0; k <= 14; k++) { c = $(6 + k); if (c != "") { dl = c - $1; gs[g, k] += dl; gc[g, k]++; as[k] += dl; ac[k]++ } }
}
END {
  if (an < 3) exit
  ymin = 0; ymax = 0; nshow = 0
  for (g = 1; g <= ng; g++) if (gn[g] >= 2 && nshow < 6) { show[++nshow] = g }
  for (k = 0; k <= 14; k++) {
    if (ac[k] >= 2) { m = as[k] / ac[k]; if (m < ymin) ymin = m; if (m > ymax) ymax = m }
    for (i = 1; i <= nshow; i++) { g = show[i]; if (gc[g, k] >= 2) { m = gs[g, k] / gc[g, k]; if (m < ymin) ymin = m; if (m > ymax) ymax = m } }
  }
  ymin = (int(ymin / 20) - (ymin < 0 ? 1 : 0)) * 20 - 10; ymax = (int(ymax / 20) + 1) * 20 + 10
  if (ymax - ymin < 80) ymax = ymin + 80
  printf "MC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  step = ((ymax - ymin) > 200 ? 50 : ((ymax - ymin) > 100 ? 20 : 10))
  for (v = int(ymin / step) * step; v <= ymax; v += step) if (v >= ymin) {
    printf "MC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"%s\"/>\n", left, yv(v), left + pw, yv(v), (v == 0 ? "#888" : "#ddd")
    printf "MC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yv(v) + 4, fdv(v)
  }
  for (k = 0; k <= 14; k += 2) printf "MC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%d</text>\n", xk(k), top + ph + 16, (k - 2) * 15
  printf "MC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"#888\" stroke-dasharray=\"3 3\"/>\n", xk(2), top, xk(2), top + ph
  for (i = 1; i <= nshow; i++) {
    g = show[i]; pts = ""; tl = ""
    for (k = 0; k <= 14; k++) if (gc[g, k] >= 2) { m = gs[g, k] / gc[g, k]; pts = pts sprintf("%.1f,%.1f ", xk(k), yv(m)); tl = tl (tl == "" ? "" : ", ") fdv(m) }
    printf "MC|<polyline points=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.8\"><title>%s (%d): %s</title></polyline>\n", pts, pal[i], gname[g], gn[g], tl
    lx = left + (i - 1) * 118
    printf "MC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"%s\" stroke-width=\"2\"/>\n", lx, top + ph + 36, lx + 18, top + ph + 36, pal[i]
    printf "MC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s (%d)</text>\n", lx + 22, top + ph + 40, gname[g], gn[g]
  }
  pts = ""; tl = ""
  for (k = 0; k <= 14; k++) if (ac[k] >= 2) { m = as[k] / ac[k]; pts = pts sprintf("%.1f,%.1f ", xk(k), yv(m)); tl = tl (tl == "" ? "" : ", ") fdv(m) }
  printf "MC|<polyline points=\"%s\" fill=\"none\" stroke=\"#000\" stroke-width=\"3\"><title>%s (%d): %s</title></polyline>\n", pts, allname, an, tl
  lx = left + nshow * 118
  printf "MC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"#000\" stroke-width=\"3\"/>\n", lx, top + ph + 36, lx + 18, top + ph + 36
  printf "MC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s (%d)</text>\n", lx + 22, top + ph + 40, allname, an
}'
