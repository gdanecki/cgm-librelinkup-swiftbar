# --- Report ---
# Report: the rule-based analysis, the colours of the bars and the style sheet.

# report_analysis: the "Analysis and gentle suggestions" section at the bottom of the report: plain observations made by fixed
# rules from the numbers computed above (consensus targets: CV up to 36%, time in range 70% or more, below range under 4% and very
# low under 1%, above range under 25%), each with a general, non-binding idea. It reads the report's variables (it is called from
# generate_report) and prints HTML. Nothing here is advice about treatment, and none of it mentions doses: for those, the text
# sends the reader to the care team.
# an_add TEXT [VAR=VALUE...]: one observation of the report, a list item (items is the variable of report_analysis).
an_add() { items="$items<li>$(html_esc "$(tr_ "$@")")</li>"$'\n'; }

# an_basic: the variability, the time in range against 70% and the goal, the time below and above the range.
an_basic() {
  local d
  tbr=$(( pvl + plw )); tar=$(( phg + pvh ))
  if (( cv <= 36 )); then an_add "$T_AN_CV_OK" "cv=$cv"; else an_add "$T_AN_CV_HIGH" "cv=$cv"; fi
  if (( pir >= 70 )); then an_add "$T_AN_TIR_OK" "tir=$pir"; else an_add "$T_AN_TIR_LOW" "tir=$pir"; fi
  if (( TIR_TARGET > 0 && TIR_TARGET != 70 )); then
    if (( pir >= TIR_TARGET )); then an_add "$T_AN_GOAL_MET" "g=$TIR_TARGET" "tir=$pir"; else an_add "$T_AN_GOAL_MISS" "g=$TIR_TARGET" "tir=$pir" "d=$(( TIR_TARGET - pir ))"; fi
  fi
  (( tbr >= 4 || pvl >= 1 )) && an_add "$T_AN_TBR_HIGH" "tbr=$tbr" "vl=$pvl"
  (( tar >= 25 )) && an_add "$T_AN_TAR_HIGH" "tar=$tar"
}

# an_hours: when in the day it is highest, lowest and least predictable (hour-of-day medians and 5-95% spreads).
an_hours() {
  local c d
  # when in the day it is highest, lowest and least predictable (hour-of-day medians and 5-95% spreads)
  if (( $(grep -c '^H|' <<<"$out") >= 12 )); then
    local hi_h hi_v lo_h lo_v sp_h sp_lo sp_hi
    read -r hi_h hi_v lo_h lo_v sp_h sp_lo sp_hi < <(awk -F'|' '$1 == "H" {
        if (hi == "" || $6 > hv) { hi = $2; hv = $6 }
        if (lo == "" || $6 < lv) { lo = $2; lv = $6 }
        s = $8 - $4; if (sp == "" || s > sw) { sp = $2; sw = s; sl = $4; sh = $8 } }
      END { print hi, hv, lo, lv, sp, sl, sh }' <<<"$out")
    if (( hi_v - lo_v >= 15 )); then
      fmt_into hi_v "$hi_v"; fmt_into lo_v "$lo_v"; fmt_into sp_lo "$sp_lo"; fmt_into sp_hi "$sp_hi"
      printf -v hi_h '%02d' "$((10#$hi_h))"; printf -v lo_h '%02d' "$((10#$lo_h))"; printf -v sp_h '%02d' "$((10#$sp_h))"
      an_add "$T_AN_HOURS" "hh=$hi_h" "hv=$hi_v" "lh=$lo_h" "lv=$lo_v" "sh=$sp_h" "sl=$sp_lo" "sx=$sp_hi" "u=$u"
    fi
  fi
}

# an_weekday: the hardest day of the week (time in range by weekday, needs at least three of each).
an_weekday() {
  local a b d
  # the hardest day of the week (time in range by weekday, needs at least three of each)
  local wk_w wk_t wk_b wk_bt wk_d
  read -r wk_w wk_t wk_b wk_bt wk_d <<<"$(grep '^WD|' <<<"$out" | awk -F'|' '$3 >= 3 && $4 > 0 { v = 100 * $5 / $4; m++
        if (m == 1 || v < lo) { lo = v; lw = $2 } if (m == 1 || v > hi) { hi = v; hw = $2 } if (m == 1 || $3 < md) md = $3 }
      END { if (m < 5) print "-1 0 0 0 0"; else if (hi - lo >= 15) printf "%d %d %d %d %d\n", lw, lo + 0.5, hw, hi + 0.5, md }')"
  if [ "$wk_w" = -1 ]; then an_wd_short=1          # fewer than five weekdays have three days of readings: too short a period to say
  elif [ -n "$wk_d" ]; then
    local -a wdn; IFS=';' read -ra wdn <<<"$T_REP_WD_SHORT"
    an_add "$T_AN_WEEKDAY" "w=${wdn[$(( (wk_w + 6) % 7 ))]}" "a=$wk_t" "x=${wdn[$(( (wk_b + 6) % 7 ))]}" "b=$wk_bt" "n=$wk_d"
  fi
}

# an_night: night against day.
an_night() {
  # night against day
  local nm dm nt dt
  IFS='|' read -r _ _ _ nm _ _ nt _ <<<"$(grep -m1 '^N|1|' <<<"$out")"
  IFS='|' read -r _ _ _ dm _ _ dt _ <<<"$(grep -m1 '^N|2|' <<<"$out")"
  if [ -n "$nm" ] && [ -n "$dm" ]; then
    printf -v nm '%.0f' "$nm"; printf -v dm '%.0f' "$dm"
    if (( nm - dm >= 15 || dm - nm >= 15 )); then
      local nm_t dm_t; fmt_into nm_t "$nm"; fmt_into dm_t "$dm"
      if (( nm > dm )); then an_add "$T_AN_NIGHT_HIGHER" "nm=$nm_t" "dm=$dm_t" "u=$u" "nt=$nt" "dt=$dt"
      else an_add "$T_AN_NIGHT_LOWER" "nm=$nm_t" "dm=$dm_t" "u=$u" "nt=$nt" "dt=$dt"; fi
    fi
  fi
}

# an_weekend: weekends against weekdays.
an_weekend() {
  local d e
  # weekends against weekdays
  local wdc wdt wec wet
  IFS='|' read -r _ _ _ _ _ wdc wdt _ <<<"$(grep -m1 '^N|3|' <<<"$out")"
  IFS='|' read -r _ _ _ _ _ wec wet _ <<<"$(grep -m1 '^N|4|' <<<"$out")"
  if [ -n "$wdt" ] && [ -n "$wet" ]; then
    d=$(( wet - wdt )); e=$(( wec - wdc ))
    if (( d >= 10 || d <= -10 || e >= 5 || e <= -5 )); then an_add "$T_AN_WEEKEND" "wdt=$wdt" "wet=$wet" "wdc=$wdc" "wec=$wec"; fi
  fi
}

# an_lowtime: whether the low episodes cluster at one time of the day.
an_lowtime() {
  local a b c d
  # do the low episodes cluster at one time of the day?
  read -r a b c < <(awk -F'|' '$1 == "E" { h = substr($2, 12, 2) + 0; k[h]++; t++ } END { for (h in k) if (k[h] > m || (k[h] == m && h < bh)) { m = k[h]; bh = h } print t + 0, m + 0, bh + 0 }' <<<"$out")
  if (( a >= 3 && b >= 2 && b * 100 / a >= 40 )); then printf -v c '%02d' "$c"; an_add "$T_AN_LOWS_TIME" "k=$b" "c=$a" "h=$c"; fi
}

# an_patterns: repeating highs and lows at one time of the day.
an_patterns() {
  local d
  # repeating highs and lows at one time of the day
  local pl pn pk
  IFS='|' read -r _ pl pn pk <<<"$(grep -m1 '^PH|' <<<"$out")"
  if [[ $pk =~ ^[0-9]+$ ]] && (( pn >= 5 && pk * 100 / pn >= 60 )); then printf -v pl '%02d' "$pl"; an_add "$T_AN_PAT_HIGH" "h=$pl" "k=$pk" "n=$pn"; fi
  pk=""; IFS='|' read -r _ pl pn pk <<<"$(grep -m1 '^PL|' <<<"$out")"
  if [[ $pk =~ ^[0-9]+$ ]] && (( pn >= 5 && pk * 100 / pn >= 40 )); then printf -v pl '%02d' "$pl"; an_add "$T_AN_PAT_LOW" "h=$pl" "k=$pk" "n=$pn"; fi
}

# an_notes: what the notes have in common with the lows (a note within 3 hours before a low episode) and with the rises (the first word of the note).
an_notes() {
  local a c
  # what the notes have in common with the lows (a note within 3 hours before a low episode) and with the rises (the first word of the note)
  if [ -n "$nrows" ]; then
    local nw nk nc nr nn2
    read -r nc nw nk <<<"$(pattern_note_lows "$nrows" "$out")"
    if (( nc >= 3 && nk >= 2 && nk * 100 / nc >= 50 )) && [ "$nw" != - ]; then an_add "$T_AN_PAT_NOTE_LOWS" "k=$nk" "c=$nc" "w=$nw"; fi
    read -r nn2 nw nr <<<"$(pattern_note_rise "$nrows" "$out")"
    if (( nn2 >= 3 && nr >= 50 )) && [ "$nw" != - ]; then fmt_into nr "$nr"; an_add "$T_AN_PAT_NOTE_RISE" "w=$nw" "n=$nn2" "r=$nr" "u=$u"; fi
  fi
}

# an_meals: the meals, when the notes allow an "After meals" section.
an_meals() {
  # meals (when the notes allow an "After meals" section)
  if [ -n "${meal_n:-}" ]; then
    local mr=${meal_rise_mg:-0}; (( mr < 0 )) && mr=$(( -mr )); fmt_into mr "$mr"
    if (( ${meal_rise_mg:-0} >= 50 )); then an_add "$T_AN_MEALS_HIGH" "r=$mr" "u=$u" "t=$m_hit" "m=$meal_n"
    else an_add "$T_AN_MEALS_OK" "r=$mr" "u=$u" "t=$m_hit" "m=$meal_n"; fi
  fi
}

# an_trend: the change against the previous period.
an_trend() {
  local d e
  # against the previous period
  if [ -n "${pline:-}" ] && (( ${qcov:-0} >= 50 )); then
    d=$(( pir - qir )); e=$(( cv - qcv ))
    (( d >= 3 )) && an_add "$T_AN_TREND_TIR_UP" "d=$d"
    (( d <= -3 )) && an_add "$T_AN_TREND_TIR_DOWN" "d=$(( -d ))"
    (( e <= -3 )) && an_add "$T_AN_TREND_CV_DOWN" "d=$(( -e ))"
    (( e >= 3 )) && an_add "$T_AN_TREND_CV_UP" "d=$e"
  fi
}

report_analysis() {
  local items="" tbr tar an_wd_short=0
  echo "<h2>$(html_esc "$T_REP_AN")</h2>"
  if (( cov < 30 )); then echo "<p>$(html_esc "$(tr_ "$T_AN_FEWDATA" "c=$cov")")</p>"; return 0; fi
  echo "<p class=\"muted\">$(html_esc "$T_REP_AN_INTRO")</p>"
  an_basic
  an_hours
  an_weekday
  an_night
  an_weekend
  an_lowtime
  an_patterns
  an_notes
  an_meals
  an_trend
  echo "<ul>"; printf '%s' "$items"; echo "</ul>"
  (( an_wd_short )) && echo "<p class=\"muted\">$(html_esc "$T_AN_HINT_WEEKDAY")</p>"
  return 0
}

# fade_bg "COLOUR ..." VALUE...: the CSS gradient of a segmented bar whose neighbouring colours melt into each other. Each segment keeps its own
# colour over most of its width and blends into the next one over at most 3% of the bar (1.5% on each side of the boundary); a segment with
# a value of 0 is skipped, so the colours that meet are the ones that really are next to each other. The colours are CSS variables, so the
# theme still applies.
fade_bg() {
  local cols=$1; shift
  awk -v cols="$cols" -v vals="$*" 'BEGIN {
    n = split(cols, c, " "); split(vals, p, " "); S = 0; for (i = 1; i <= n; i++) S += p[i]
    if (S <= 0) { print "none"; exit }
    pos = 0; out = ""; lastend = 0
    for (i = 1; i <= n; i++) if (p[i] > 0) {
      w = p[i] * 100 / S; mid = pos + w / 2; t = (w / 2 < 1.5 ? w / 2 : 1.5); pl = w / 2 - t
      if (out == "" && mid - pl > 0.05) out = c[i] " 0%"
      out = out (out == "" ? "" : ", ") sprintf("%s %.2f%%", c[i], mid - pl)
      if (pl > 0.01) out = out sprintf(", %s %.2f%%", c[i], mid + pl)
      last = c[i]; lastend = mid + pl; pos += w
    }
    if (lastend < 99.95) out = out ", " last " 100%"
    printf "linear-gradient(to right, %s)", out }'
}

# report_css: the style sheet of the report. Every colour is a CSS variable: the light palette is the default, the dark one is set on
# <html data-theme="dark"> (REPORT_THEME=dark) or, for data-theme="auto", when the browser asks for a dark page (the system's
# appearance); printing is always light. The charts keep their fixed colours in the markup (fill="#2e9b4a" ...), and the rules at the end
# map each of them to a variable, so a theme only has to change variables. A test checks that every colour of the markup has a rule.
report_css() {
  local light='--bg:#f7f0e6;--fg:#3a2a1e;--fg2:#58422f;--muted:#7a6350;--border:#d8c6ae;--rowline:#e8dccb;--th:#ebdfcd;--cardb:#d8c6ae;--plot:#fbf6ee;--grid:#dccdb8;--axis:#7a6350;--zero:#9b856d;--band:#e5ebd5;--nodata:#e9dfd0;--line:#6f4220;--line2:#8a5528;--b2575:#c79a6b;--vlow:#a0151b;--low:#e5322d;--in:#2e9b4a;--high:#f0a020;--vhigh:#c76a00;--heat3:#8fd19e;--heat4:#4fb76a;--rff:#3b6fb6;--rf:#9db9e0;--rs:#d6cbbd;--rr:#f2c28b;--rrf:#d9822b;--m1:#0b6fa4;--m4:#8e44ad;--m5:#16a085;--m6:#d35400;--onmark:#fff;--bartext:#fff;--seg1:#3a2a1e;--seg2:#1b1f27;--bad:#c0392b'
  local dark='--bg:#1e1610;--fg:#eadccb;--fg2:#cdb9a2;--muted:#a8917a;--border:#3d2e22;--rowline:#2c2118;--th:#2a1f16;--cardb:#3d2e22;--plot:#261c14;--grid:#352a1f;--axis:#a8917a;--zero:#7d6852;--band:#2b3322;--nodata:#2b2218;--line:#e0a96d;--line2:#e8b985;--b2575:#b07a45;--vlow:#b3263a;--low:#ee6a6a;--in:#3fbf75;--high:#f0b24a;--vhigh:#e0823a;--heat3:#2d5f47;--heat4:#3a8a62;--rff:#4f84e8;--rf:#86a9ee;--rs:#4a3d31;--rr:#f2b987;--rrf:#e8873b;--m1:#5aa9e6;--m4:#b48ae8;--m5:#4fd1c5;--m6:#f27c5a;--onmark:#1e1610;--bartext:#14100b;--seg1:#eadccb;--seg2:#1b1f27;--bad:#ff8080'
  cat <<EOF
:root{$light}
html[data-theme=dark]{color-scheme:dark;$dark}
@media (prefers-color-scheme: dark){html[data-theme=auto]{color-scheme:dark;$dark}}
body{font:14px -apple-system,Helvetica,Arial,sans-serif;margin:24px auto;max-width:780px;color:var(--fg);background:var(--bg);padding:0 12px}
h1{font-size:22px;margin-bottom:2px}h2{font-size:16px;margin:26px 0 8px;border-bottom:1px solid var(--border);padding-bottom:3px}h3{font-size:14px;margin:14px 0 4px}h3 small{font-weight:normal;color:var(--muted)}
.muted{color:var(--muted);font-size:12px}table{border-collapse:collapse;width:100%}td,th{padding:3px 8px;text-align:right;border-bottom:1px solid var(--rowline)}
th{background:var(--th)}td:first-child,th:first-child{text-align:left}.cards{display:flex;flex-wrap:wrap;gap:10px}
.card{border:1px solid var(--cardb);border-radius:6px;padding:8px 12px;min-width:120px}.card b{display:block;font-size:20px}
.bar{display:flex;height:26px;border-radius:4px;overflow:hidden;margin:6px 0}.bar div{color:var(--bartext);font-size:11px;text-align:center;line-height:26px}
.bar.fade div{background:transparent!important}.bar,.legend i{-webkit-print-color-adjust:exact;print-color-adjust:exact}
.legend span{display:inline-block;margin-right:12px;font-size:12px}.legend i{display:inline-block;width:10px;height:10px;margin-right:4px}
.goal{display:flex;align-items:center;gap:10px;margin:4px 0}.goalbar{width:160px;height:8px;border-radius:4px;background:var(--rowline);overflow:hidden;flex:none}.goalbar i{display:block;height:100%}.goalbar i.met{background:var(--in)}.goalbar i.todo{background:var(--high)}
svg{width:100%;height:auto}
.footer{margin-top:18px;border-top:1px solid var(--border);padding-top:6px}.footer a{color:var(--muted)}
.nm{cursor:pointer}.nm.hl circle{stroke:var(--fg);stroke-width:2.5}.nm.hl line{stroke-width:2}.ni{cursor:default;border-radius:3px}.ni.hl{background:var(--th);color:var(--fg);outline:1px solid var(--border)}
svg [fill="#fafafa"]{fill:var(--plot)}svg [fill="#dff3e1"]{fill:var(--band)}svg [fill="#eee"]{fill:var(--nodata)}svg [fill="#666"]{fill:var(--axis)}svg [fill="#444"]{fill:var(--fg2)}svg [fill="#fff"]{fill:var(--onmark)}
svg [fill="#000"]{fill:var(--fg)}svg [stroke="#000"]{stroke:var(--fg)}svg [stroke="#ddd"]{stroke:var(--grid)}svg [stroke="#666"]{stroke:var(--axis)}svg [stroke="#888"]{stroke:var(--zero)}
svg [fill="#7fa9e6"]{fill:var(--b2575)}svg [stroke="#1b4f9c"]{stroke:var(--line)}svg [stroke="#2563b0"]{stroke:var(--line2)}
svg [fill="#a0151b"],.bar [style*="background:#a0151b"],.legend [style*="background:#a0151b"]{fill:var(--vlow);background:var(--vlow)!important}
svg [fill="#e5322d"],[style*="background:#e5322d"]{fill:var(--low);background:var(--low)!important}
svg [fill="#2e9b4a"],[style*="background:#2e9b4a"]{fill:var(--in);background:var(--in)!important}
svg [stroke="#2e9b4a"]{stroke:var(--in)}
svg [fill="#f0a020"],[style*="background:#f0a020"]{fill:var(--high);background:var(--high)!important}
svg [fill="#c76a00"],[style*="background:#c76a00"]{fill:var(--vhigh);background:var(--vhigh)!important}
svg [stroke="#c76a00"]{stroke:var(--vhigh)}
svg [fill="#8fd19e"]{fill:var(--heat3)}svg [fill="#4fb76a"]{fill:var(--heat4)}
svg [stop-color="#a0151b"]{stop-color:var(--vlow)}svg [stop-color="#e5322d"]{stop-color:var(--low)}svg [stop-color="#2e9b4a"]{stop-color:var(--in)}svg [stop-color="#f0a020"]{stop-color:var(--high)}svg [stop-color="#c76a00"]{stop-color:var(--vhigh)}
[style*="background:#3b6fb6"]{background:var(--rff)!important}[style*="background:#9db9e0"]{background:var(--rf)!important}[style*="background:#cfcfcf"]{background:var(--rs)!important}
[style*="background:#f2c28b"]{background:var(--rr)!important}[style*="background:#d9822b"]{background:var(--rrf)!important}
svg [stroke="#0b6fa4"]{stroke:var(--m1)}svg [stroke="#8e44ad"]{stroke:var(--m4)}svg [stroke="#16a085"]{stroke:var(--m5)}svg [stroke="#d35400"]{stroke:var(--m6)}
[style*="background:#cfcfcf"]{color:var(--seg1)!important}[style*="background:#9db9e0"],[style*="background:#f2c28b"]{color:var(--seg2)!important}
[style*="color:#2e9b4a"]{color:var(--in)!important}[style*="color:#c0392b"]{color:var(--bad)!important}
@media print{html[data-theme]{color-scheme:light;$light}body{margin:0;max-width:none;font-size:12px}h2{break-after:avoid}table,svg,.cards,.bar{break-inside:avoid}.card{border-color:#999}}
EOF
}
