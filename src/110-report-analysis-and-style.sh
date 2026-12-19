# report_analysis: the "Analysis and gentle suggestions" section at the bottom of the report: plain observations made by fixed
# rules from the numbers computed above (consensus targets: CV up to 36%, time in range 70% or more, below range under 4% and very
# low under 1%, above range under 25%), each with a general, non-binding idea. It reads the report's variables (it is called from
# generate_report) and prints HTML. Nothing here is advice about treatment, and none of it mentions doses: for those, the text
# sends the reader to the care team.
report_analysis() {
  local items="" tbr tar d a b c e f g
  an_add() { items="$items<li>$(html_esc "$(tr_ "$@")")</li>"$'\n'; }
  echo "<h2>$(html_esc "$T_REP_AN")</h2>"
  if (( cov < 30 )); then echo "<p>$(html_esc "$(tr_ "$T_AN_FEWDATA" "c=$cov")")</p>"; return 0; fi
  echo "<p class=\"muted\">$(html_esc "$T_REP_AN_INTRO")</p>"
  tbr=$(( pvl + plw )); tar=$(( phg + pvh ))
  if (( cv <= 36 )); then an_add "$T_AN_CV_OK" "cv=$cv"; else an_add "$T_AN_CV_HIGH" "cv=$cv"; fi
  if (( pir >= 70 )); then an_add "$T_AN_TIR_OK" "tir=$pir"; else an_add "$T_AN_TIR_LOW" "tir=$pir"; fi
  if (( TIR_TARGET > 0 && TIR_TARGET != 70 )); then
    if (( pir >= TIR_TARGET )); then an_add "$T_AN_GOAL_MET" "g=$TIR_TARGET" "tir=$pir"; else an_add "$T_AN_GOAL_MISS" "g=$TIR_TARGET" "tir=$pir" "d=$(( TIR_TARGET - pir ))"; fi
  fi
  (( tbr >= 4 || pvl >= 1 )) && an_add "$T_AN_TBR_HIGH" "tbr=$tbr" "vl=$pvl"
  (( tar >= 25 )) && an_add "$T_AN_TAR_HIGH" "tar=$tar"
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
  # the hardest day of the week (time in range by weekday, needs at least three of each)
  local wk_w wk_t wk_b wk_bt wk_d
  read -r wk_w wk_t wk_b wk_bt wk_d <<<"$(grep '^WD|' <<<"$out" | awk -F'|' '$3 >= 3 && $4 > 0 { v = 100 * $5 / $4; m++
        if (m == 1 || v < lo) { lo = v; lw = $2 } if (m == 1 || v > hi) { hi = v; hw = $2 } if (m == 1 || $3 < md) md = $3 }
      END { if (m >= 5 && hi - lo >= 15) printf "%d %d %d %d %d\n", lw, lo + 0.5, hw, hi + 0.5, md }')"
  if [ -n "$wk_d" ]; then
    local -a wdn; IFS=';' read -ra wdn <<<"$T_REP_WD_SHORT"
    an_add "$T_AN_WEEKDAY" "w=${wdn[$(( (wk_w + 6) % 7 ))]}" "a=$wk_t" "x=${wdn[$(( (wk_b + 6) % 7 ))]}" "b=$wk_bt" "n=$wk_d"
  fi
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
  # weekends against weekdays
  local wdc wdt wec wet
  IFS='|' read -r _ _ _ _ _ wdc wdt _ <<<"$(grep -m1 '^N|3|' <<<"$out")"
  IFS='|' read -r _ _ _ _ _ wec wet _ <<<"$(grep -m1 '^N|4|' <<<"$out")"
  if [ -n "$wdt" ] && [ -n "$wet" ]; then
    d=$(( wet - wdt )); e=$(( wec - wdc ))
    if (( d >= 10 || d <= -10 || e >= 5 || e <= -5 )); then an_add "$T_AN_WEEKEND" "wdt=$wdt" "wet=$wet" "wdc=$wdc" "wec=$wec"; fi
  fi
  # do the low episodes cluster at one time of the day?
  read -r a b c < <(awk -F'|' '$1 == "E" { h = substr($2, 12, 2) + 0; k[h]++; t++ } END { for (h in k) if (k[h] > m || (k[h] == m && h < bh)) { m = k[h]; bh = h } print t + 0, m + 0, bh + 0 }' <<<"$out")
  if (( a >= 3 && b >= 2 && b * 100 / a >= 40 )); then printf -v c '%02d' "$c"; an_add "$T_AN_LOWS_TIME" "k=$b" "c=$a" "h=$c"; fi
  # repeating highs and lows at one time of the day
  local pl pn pk
  IFS='|' read -r _ pl pn pk <<<"$(grep -m1 '^PH|' <<<"$out")"
  if [[ $pk =~ ^[0-9]+$ ]] && (( pn >= 5 && pk * 100 / pn >= 60 )); then printf -v pl '%02d' "$pl"; an_add "$T_AN_PAT_HIGH" "h=$pl" "k=$pk" "n=$pn"; fi
  pk=""; IFS='|' read -r _ pl pn pk <<<"$(grep -m1 '^PL|' <<<"$out")"
  if [[ $pk =~ ^[0-9]+$ ]] && (( pn >= 5 && pk * 100 / pn >= 40 )); then printf -v pl '%02d' "$pl"; an_add "$T_AN_PAT_LOW" "h=$pl" "k=$pk" "n=$pn"; fi
  # what the notes have in common with the lows (a note within 3 hours before a low episode) and with the rises (the first word of the note)
  if [ -n "$nrows" ]; then
    local nw nk nc nr nn2
    read -r nc nw nk <<<"$(pattern_note_lows "$nrows" "$out")"
    if (( nc >= 3 && nk >= 2 && nk * 100 / nc >= 50 )) && [ "$nw" != - ]; then an_add "$T_AN_PAT_NOTE_LOWS" "k=$nk" "c=$nc" "w=$nw"; fi
    read -r nn2 nw nr <<<"$(pattern_note_rise "$nrows" "$out")"
    if (( nn2 >= 3 && nr >= 50 )) && [ "$nw" != - ]; then fmt_into nr "$nr"; an_add "$T_AN_PAT_NOTE_RISE" "w=$nw" "n=$nn2" "r=$nr" "u=$u"; fi
  fi
  # meals (when the notes allow an "After meals" section)
  if [ -n "${meal_n:-}" ]; then
    local mr=${meal_rise_mg:-0}; (( mr < 0 )) && mr=$(( -mr )); fmt_into mr "$mr"
    if (( ${meal_rise_mg:-0} >= 50 )); then an_add "$T_AN_MEALS_HIGH" "r=$mr" "u=$u" "t=$m_hit" "m=$meal_n"
    else an_add "$T_AN_MEALS_OK" "r=$mr" "u=$u" "t=$m_hit" "m=$meal_n"; fi
  fi
  # against the previous period
  if [ -n "${pline:-}" ] && (( ${qcov:-0} >= 50 )); then
    d=$(( pir - qir )); e=$(( cv - qcv ))
    (( d >= 3 )) && an_add "$T_AN_TREND_TIR_UP" "d=$d"
    (( d <= -3 )) && an_add "$T_AN_TREND_TIR_DOWN" "d=$(( -d ))"
    (( e <= -3 )) && an_add "$T_AN_TREND_CV_DOWN" "d=$(( -e ))"
    (( e >= 3 )) && an_add "$T_AN_TREND_CV_UP" "d=$e"
  fi
  echo "<ul>"; printf '%s' "$items"; echo "</ul>"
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
  local light='--bg:#fff;--fg:#222;--fg2:#444;--muted:#666;--border:#ddd;--rowline:#eee;--th:#f5f5f5;--cardb:#ddd;--plot:#fafafa;--grid:#ddd;--axis:#666;--zero:#888;--band:#dff3e1;--nodata:#eee;--line:#1b4f9c;--line2:#2563b0;--b2575:#7fa9e6;--vlow:#a0151b;--low:#e5322d;--in:#2e9b4a;--high:#f0a020;--vhigh:#c76a00;--heat3:#8fd19e;--heat4:#4fb76a;--rff:#3b6fb6;--rf:#9db9e0;--rs:#cfcfcf;--rr:#f2c28b;--rrf:#d9822b;--m1:#0b6fa4;--m4:#8e44ad;--m5:#16a085;--m6:#d35400;--onmark:#fff;--bartext:#fff;--seg1:#333;--seg2:#1b1f27;--bad:#c0392b'
  local dark='--bg:#12141a;--fg:#e4e7ec;--fg2:#c3c9d2;--muted:#9aa4b2;--border:#2d333d;--rowline:#232832;--th:#1d222b;--cardb:#2d333d;--plot:#1a1e26;--grid:#2a303a;--axis:#9aa4b2;--zero:#6b7686;--band:#1f3b2b;--nodata:#242a33;--line:#7fb2ff;--line2:#7fb2ff;--b2575:#4b80c8;--vlow:#b3263a;--low:#ee6a6a;--in:#3fbf75;--high:#f0b24a;--vhigh:#e0823a;--heat3:#2d5f47;--heat4:#3a8a62;--rff:#4f84e8;--rf:#86a9ee;--rs:#3a4150;--rr:#f2b987;--rrf:#e8873b;--m1:#5aa9e6;--m4:#b48ae8;--m5:#4fd1c5;--m6:#f27c5a;--onmark:#12141a;--bartext:#0d0f13;--seg1:#e4e7ec;--seg2:#1b1f27;--bad:#ff8080'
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

# report_period ARG: sets the period of a report from its argument (globals, read by generate_report):
#   N                         the last N days (1-365); the previous period is the N days before them
#   YYYY-MM-DD..YYYY-MM-DD    from the first date to the last one, both included
#   YYYY-MM, month, last-month   a calendar month (month = this one so far); compared with the month before it
# P_S, P_E: the period as [start, end) epochs (P_E = 0: open ended); P_PS: start of the previous period (it ends at P_S);
# P_DAYS: its length in days; P_HRS / P_PHRS: hours a full coverage would have (the current period only up to now);
# P_TAG: the file name part; P_A / P_B: the dates to show (empty for "the last N days"). Fails for an invalid argument.
report_period() {
  local arg=$1 a b y m
  P_A=""; P_B=""; P_E=0
  if [[ $arg =~ ^[0-9]{1,3}$ ]] && (( 10#$arg >= 1 && 10#$arg <= 365 )); then
    P_DAYS=$(( 10#$arg )); P_S=$(( NOW - P_DAYS * 86400 )); P_PS=$(( NOW - 2 * P_DAYS * 86400 )); P_TAG="${P_DAYS}d"
    P_HRS=$(( P_DAYS * 24 )); P_PHRS=$P_HRS; return 0
  fi
  case $arg in
    month) arg=$(date -r "$NOW" +%Y-%m) ;;
    last-month) y=$(date -r "$NOW" +%Y); m=$(date -r "$NOW" +%m); m=$(( 10#$m - 1 )); (( m == 0 )) && { m=12; y=$(( y - 1 )); }; arg=$(printf '%04d-%02d' "$y" "$m") ;;
  esac
  if [[ $arg =~ ^([0-9]{4})-(0[1-9]|1[0-2])$ ]]; then
    y=${BASH_REMATCH[1]}; m=${BASH_REMATCH[2]}
    a="$y-$m-01"; P_TAG="$y-$m"
    if (( 10#$m == 12 )); then b="$(( y + 1 ))-01-01"; else b=$(printf '%04d-%02d-01' "$y" $(( 10#$m + 1 ))); fi
    P_S=$(date -j -f '%Y-%m-%d %H:%M:%S' "$a 00:00:00" +%s 2>/dev/null) || return 1
    P_E=$(date -j -f '%Y-%m-%d %H:%M:%S' "$b 00:00:00" +%s 2>/dev/null) || return 1
    if (( 10#$m == 1 )); then y=$(( y - 1 )); m=12; else m=$(printf '%02d' $(( 10#$m - 1 ))); fi
    P_PS=$(date -j -f '%Y-%m-%d %H:%M:%S' "$y-$m-01 00:00:00" +%s 2>/dev/null) || return 1
    P_A=$a; P_B=$(date -r $(( P_E - 86400 )) +%Y-%m-%d)
  elif [[ $arg =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2})\.\.([0-9]{4}-[0-9]{2}-[0-9]{2})$ ]]; then
    P_A=${BASH_REMATCH[1]}; P_B=${BASH_REMATCH[2]}; P_TAG="${P_A}_${P_B}"
    P_S=$(date -j -f '%Y-%m-%d %H:%M:%S' "$P_A 00:00:00" +%s 2>/dev/null) || return 1
    P_E=$(date -j -f '%Y-%m-%d %H:%M:%S' "$P_B 00:00:00" +%s 2>/dev/null) || return 1
    [ "$(date -r "$P_S" +%Y-%m-%d 2>/dev/null)" = "$P_A" ] && [ "$(date -r "$P_E" +%Y-%m-%d 2>/dev/null)" = "$P_B" ] || return 1   # no 2026-02-31
    P_E=$(( P_E + 86400 ))                                                  # the last date is included
    (( P_E > P_S && P_E - P_S <= 366 * 86400 )) || return 1
    P_PS=$(( P_S - (P_E - P_S) ))
  else return 1; fi
  P_DAYS=$(( (P_E - P_S + 43200) / 86400 )); (( P_DAYS >= 1 )) || P_DAYS=1
  local eff=$P_E; (( eff > NOW )) && eff=$NOW; (( eff > P_S )) || eff=$(( P_S + 3600 ))
  P_HRS=$(( (eff - P_S) / 3600 )); (( P_HRS >= 1 )) || P_HRS=1
  P_PHRS=$(( (P_S - P_PS) / 3600 ))
  return 0
}

# plugin_meta TAG: the value of "# <xbar.TAG>value</xbar.TAG>" in the header of this script (empty when the script cannot be read).
plugin_meta() {
  local l v
  [ -r "$SELF" ] || return 0
  while IFS= read -r l; do
    case $l in "# <xbar.$1>"*"</xbar.$1>") v=${l#"# <xbar.$1>"}; printf '%s' "${v%"</xbar.$1>"}"; return 0 ;; esac
  done < <(head -n 20 "$SELF" 2>/dev/null)
}
# report_footer: the last line of a report, from the metadata in the header: the name, version and codename of the plugin, its author and the
# address of the project.
report_footer() {
  local name ver code author url what
  name=$(plugin_meta title); ver=$(plugin_meta version); code=$(plugin_meta codename); author=$(plugin_meta author); url=$(plugin_meta abouturl)
  ver=${ver#v}; : "${name:=cgm-librelinkup-swiftbar}" "${ver:=$VERSION}"
  what="$name v$ver"; [ -n "$code" ] && what="$what "'“'"$code"'”'
  printf '<p class="muted footer">%s' "$(html_esc "$(tr_ "$T_REP_FOOTER" "p=$what" "a=${author:-?}")")"
  if [[ $url =~ ^https://[A-Za-z0-9./_-]+$ ]]; then printf ' &middot; <a href="%s">%s</a>' "$url" "$url"; fi
  echo "</p>"
}
# clean_report_tmp: removes what an interrupted report, export or PDF left behind (temporary files and profile folders older than an hour).
clean_report_tmp() {
  find "$BASE/report" "$BASE/export" -maxdepth 2 -name '*.tmp.*' -mmin +60 -delete 2>/dev/null
  find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'cgmpdf.*' -mmin +60 -exec rm -rf {} + 2>/dev/null
  return 0
}
# find_pdf_browser: sets PDF_BIN to the browser that makes the PDFs (PDF_BROWSER, or the first Chromium-based one in /Applications); empty when none.
find_pdf_browser() {
  local c; PDF_BIN=""
  if [ -n "$PDF_BROWSER" ] && [[ $PDF_BROWSER == /* ]] && [ -x "$PDF_BROWSER" ]; then PDF_BIN=$PDF_BROWSER; return 0; fi
  for c in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" \
           "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser" "/Applications/Chromium.app/Contents/MacOS/Chromium"; do
    [ -x "$c" ] && { PDF_BIN=$c; return 0; }
  done
  return 0
}

