# generate_report ARG: writes and opens the HTML report for the period ARG (see report_period); exit status 0 on success.
generate_report() {
  if [ "${1:-}" = ask ]; then          # Reports -> Custom range: a dialog asks for the dates
    local first; first=$(date -r "$NOW" +%Y-%m-01)
    set -- "$(note_dialog "$T_REP_ASK_PROMPT" "$T_REP_ASK_TITLE" "$first..$(date -r "$NOW" +%Y-%m-%d)" | tr -d '[:space:]')" || exit 0
    [ -n "$1" ] || exit 0
    report_period "$1" || { echo "$T_REP_ASK_BAD" >&2; osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_REP_ASK_BAD" >/dev/null 2>&1; exit 1; }
  fi
  local days t0 t1 f out k a b c d e f2 g mm meal_rise_mg=0 meal_n="" custom=0
  local P_S P_E P_PS P_DAYS P_HRS P_PHRS P_TAG P_A P_B P_QE=0 q_s q_e q_tag cmpmode=0
  local -a files=()
  if [ -n "${CGM_COMPARE_PREV:-}" ]; then
    # two periods side by side: the second argument is the current one, CGM_COMPARE_PREV the one it is compared with (the older of the two is "previous")
    report_period "$CGM_COMPARE_PREV" && [ -n "$P_A" ] || { echo "$T_COMPARE_BAD" >&2; exit 1; }
    q_s=$P_S; q_e=$P_E; q_tag=$P_TAG
    report_period "$1" && [ -n "$P_A" ] || { echo "$T_COMPARE_BAD" >&2; exit 1; }
    if (( q_s > P_S )); then   # the older one first: the period that was given first is the current one after all
      local c_s=$P_S c_e=$P_E c_t=$P_TAG
      report_period "$CGM_COMPARE_PREV" || { echo "$T_COMPARE_BAD" >&2; exit 1; }
      q_s=$c_s; q_e=$c_e; q_tag=$c_t
    fi
    (( q_e <= P_S )) || { echo "$T_COMPARE_OVERLAP" >&2; exit 1; }
    P_PS=$q_s; P_QE=$q_e; P_PHRS=$(( (q_e - q_s) / 3600 )); (( P_PHRS >= 1 )) || P_PHRS=1; cmpmode=1
  elif ! report_period "$1"; then
    [ -n "$1" ] && echo "unknown period '$1' (use DAYS, YYYY-MM-DD..YYYY-MM-DD, YYYY-MM, month or last-month): using 14 days" >&2
    report_period 14
  fi
  days=$P_DAYS; [ -n "$P_A" ] && custom=1
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_REP_NOLOG" >&2; exit 1; fi
  t0=$(date -r "$P_S" '+%Y-%m-%d %H:%M' 2>/dev/null) || exit 1
  t1=$(date -r "$P_PS" '+%Y-%m-%d %H:%M' 2>/dev/null) || exit 1     # start of the previous period
  local tend=""; (( P_E > 0 )) && tend=$(date -r "$P_E" '+%Y-%m-%d %H:%M' 2>/dev/null)
  if (( custom )); then
    # the log files are named dd-mm-yyyy.log: take those of the two periods (and a day on each side for the time zone)
    local lo_key hi_key key
    lo_key=$(date -r $(( P_PS - 86400 )) +%Y%m%d); hi_key=$(date -r $(( P_E + 86400 )) +%Y%m%d)
    for f in "$LOG_DIR"/*.log; do
      [ -e "$f" ] || continue; key=${f##*/}; key="${key:6:4}${key:3:2}${key:0:2}"
      [[ $key =~ ^[0-9]{8}$ ]] && [[ $key > $lo_key || $key == "$lo_key" ]] && [[ $key < $hi_key || $key == "$hi_key" ]] && files+=("$f")
    done
  else
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -$(( 2 * days + 2 )) 2>/dev/null)
  fi
  mm=0; [ "$GLUCOSE_UNIT" = mmol ] && mm=1
  # The texts that go into the charts through awk are escaped first: a translation file is untrusted, and so is any text that ends up in an
  # SVG title (the weekday names are joined with "|", which load_lang_text removes from every text, so it cannot occur inside a name).
  local e_below e_in e_above e_tipm e_tipr e_wd
  e_below=$(html_esc "$T_REP_HQ_BELOW"); e_in=$(html_esc "$T_REP_HQ_IN"); e_above=$(html_esc "$T_REP_HQ_ABOVE")
  e_tipm=$(html_esc "$T_REP_TIP_MEDIAN"); e_tipr=$(html_esc "$T_REP_TIP_READINGS"); e_wd=$(html_esc "${T_REP_WD_SHORT//;/|}")
  # notes of the period (notes.csv: epoch,date,time,text), oldest first, at most the last 100; awk gets their epochs
  local nf="$LOG_DIR/notes.csv" nrows="" nepochs="" nend_ep=$NOW; (( P_E > 0 && P_E < NOW )) && nend_ep=$(( P_E - 1 ))
  [ -r "$nf" ] && nrows=$(awk -F, -v t="$P_S" -v n="$nend_ep" \
    'length($1) >= 9 && $1 ~ /^[0-9]+$/ && $1 + 0 >= t && $1 + 0 <= n { print }' "$nf" 2>/dev/null | sort -t, -k1,1n | tail -n 100)
  [ -n "$nrows" ] && nepochs=$(cut -d, -f1 <<<"$nrows")
  # sensor starts (events.csv), oldest first, for the "sensor by sensor" table
  local sensors=""
  [ -r "$LOG_DIR/events.csv" ] && sensors=$(awk -F, '$4 == "sensor_start" && length($1) >= 9 && $1 ~ /^[0-9]+$/ { print $1 }' "$LOG_DIR/events.csv" 2>/dev/null | sort -n | uniq)
  local sensor_labels="" se
  while IFS= read -r se; do [ -n "$se" ] && sensor_labels="$sensor_labels$(date -r "$se" +%Y-%m-%d 2>/dev/null)"$'\n'; done <<<"$sensors"
  if (( ${#files[@]} )); then
    out=$(cat "${files[@]}" 2>/dev/null | sort -t, -k1,1 -k2,2 -k5,5n | CGM_NOTES="$nepochs" CGM_SENSORS="$sensors" CGM_SENSOR_LABELS="$sensor_labels" LC_ALL=C awk -F, -v thr="$t0" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" \
          -v mmol="$mm" -v unit="$UNIT_TXT" -v tbelow="$e_below" -v tin="$e_in" -v tabove="$e_above" -v tipmedian="$e_tipm" -v tipreadings="$e_tipr" -v wdnames="$e_wd" -v nstart="$NIGHT_START" -v nend="$NIGHT_END" -v narlo="$NARROW_LOW" -v narhi="$NARROW_HIGH" -v days="$days" -v hrs="$P_HRS" -v phrs="$P_PHRS" -v thr2="$t1" -v pend="$P_QE" -v pendkey="$(date -r "$P_QE" "+%Y-%m-%d %H:%M" 2>/dev/null)" -v thre="$P_S" -v thre2="$P_PS" -v thend="$P_E" -v thrend="$tend" \
          "$SMOOTH_AWK"$'\n'"$REPORT_AWK" 2>/dev/null)
  else out=""; fi

  # --- parse the summary and the rates records
  local n mean sd cv mn mx pvl plw pir phg pvh gmi cov sline rline
  local have=0 rise="" risew="" fall="" fallw=""
  sline=$(grep -m1 '^S|' <<<"$out"); [ -n "$sline" ] && have=1
  IFS='|' read -r k n mean sd cv mn mx pvl plw pir phg pvh gmi cov _ nar gri <<<"$sline"
  rline=$(grep -m1 '^R|' <<<"$out"); IFS='|' read -r k rise risew fall fallw <<<"$rline"

  ensure_dir "$BASE/report" || exit 1
  clean_report_tmp
  local dest="${CGM_REPORT_OUT:-$BASE/report/report-${P_TAG}.html}" lo hi vlo vhi u=$UNIT_TXT
  [ -n "${CGM_REPORT_BRIEF:-}" ] && [ -z "${CGM_REPORT_OUT:-}" ] && dest="$BASE/report/visit-${P_TAG}.html"
  (( cmpmode )) && [ -z "${CGM_REPORT_OUT:-}" ] && dest="$BASE/report/compare-${q_tag}_vs_${P_TAG}.html"
  ensure_dir "${dest%/*}" || exit 1
  fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"; fmt_into vlo 54; fmt_into vhi 250
  local today_s; today_s=$(date '+%d-%m-%Y %H:%M' 2>/dev/null)
  {
    local cs="light dark"; [ "$REPORT_THEME" = light ] && cs=light; [ "$REPORT_THEME" = dark ] && cs=dark
    echo "<!DOCTYPE html><html data-theme=\"$REPORT_THEME\"><head><meta charset=\"utf-8\"><meta name=\"color-scheme\" content=\"$cs\">"
    echo "<title>$(html_esc "$T_REP_TITLE")</title>"
    echo "<style>"; report_css; echo "</style></head><body>"
    echo "<h1>$(html_esc "$T_REP_TITLE")</h1>"
    if (( ! have )); then
      if (( custom )); then echo "<p>$(html_esc "$(tr_ "$T_REP_NODATA_R" "a=$P_A" "b=$P_B")")</p></body></html>"
      else echo "<p>$(html_esc "$(tr_ "$T_REP_NODATA" "n=$days")")</p></body></html>"; fi
    else
      local ptxt; if (( custom )); then ptxt=$(tr_ "$T_REP_RANGE" "a=$P_A" "b=$P_B"); else ptxt=$(tr_ "$T_REP_PERIOD" "n=$days"); fi
      echo "<p class=\"muted\">$(html_esc "$ptxt") &middot; $(html_esc "$(tr_ "$T_REP_GENERATED" "t=$today_s")")</p>"
      echo "<h2>$(html_esc "$T_REP_SUMMARY")</h2><div class=\"cards\">"
      local v1 v2 v3 v4
      printf -v v1 '%.0f' "$mean"; fmt_into v1 "$v1"; printf -v v2 '%.0f' "$sd"; fmt_into v2 "$v2"
      fmt_into v3 "$mn"; fmt_into v4 "$mx"
      card() { echo "<div class=\"card\"><span class=\"muted\">$(html_esc "$1")</span><b>$2</b></div>"; }
      card "$T_REP_READINGS" "$n"
      card "$T_REP_COVERAGE" "${cov}%"
      card "$T_REP_MEAN" "$v1 <small>$u</small>"
      if (( cov >= 70 )); then card "$T_REP_GMI" "${gmi}%"; else card "$T_REP_GMI" "<small>$(html_esc "$T_REP_NA")</small>"; fi
      card "$T_REP_SD" "$v2 <small>$u</small>"
      card "$T_REP_CV" "${cv}%"
      card "$T_REP_MINMAX" "$v3 / $v4 <small>$u</small>"
      local nlo_t nhi_t gzone gi=${gri%.*}
      fmt_into nlo_t "$NARROW_LOW"; fmt_into nhi_t "$NARROW_HIGH"
      if (( gi < 20 )); then gzone=A; elif (( gi < 40 )); then gzone=B; elif (( gi < 60 )); then gzone=C; elif (( gi < 80 )); then gzone=D; else gzone=E; fi
      card "$(tr_ "$T_REP_NARROW" "lo=$nlo_t" "hi=$nhi_t" "u=$u")" "${nar}%"
      card "$T_REP_GRI" "$gri <small>($gzone)</small>"
      local vline vmage vmodd vtxt2; vline=$(grep -m1 '^V|' <<<"$out"); IFS='|' read -r _ vmage _ vmodd _ <<<"$vline"
      if [ -n "$vmage" ] && [ "${vmage%%.*}" != -1 ] && [ "${vmage:0:1}" != - ]; then printf -v vtxt2 '%.0f' "$vmage"; fmt_into vtxt2 "$vtxt2"; card "$T_REP_MAGE" "$vtxt2 <small>$u</small>"; fi
      if [ -n "$vmodd" ] && [ "${vmodd:0:1}" != - ]; then printf -v vtxt2 '%.0f' "$vmodd"; fmt_into vtxt2 "$vtxt2"; card "$T_REP_MODD" "$vtxt2 <small>$u</small>"; fi
      echo "</div><p class=\"muted\">$(html_esc "$T_REP_GRI_NOTE")</p>"
      [ -n "$vline" ] && echo "<p class=\"muted\">$(html_esc "$T_REP_VAR_NOTE")</p>"
      local gt
      echo "<h2>$(html_esc "$T_REP_TIR")</h2>"
      # one coloured segment per range; labels only on segments wide enough to hold them
      seg() { local lab=""; (( $1 >= 5 )) && lab="$1%"; echo -n "<div style=\"flex:$1;background:$2\">$lab</div>"; }
      echo "<div class=\"bar fade\" style=\"background:$(fade_bg "var(--vlow) var(--low) var(--in) var(--high) var(--vhigh)" "$pvl" "$plw" "$pir" "$phg" "$pvh")\">$(seg "$pvl" '#a0151b')$(seg "$plw" '#e5322d')$(seg "$pir" '#2e9b4a')$(seg "$phg" '#f0a020')$(seg "$pvh" '#c76a00')</div>"
      echo "<div class=\"legend\"><span><i style=\"background:#a0151b\"></i>$(html_esc "$(tr_ "$T_REP_R_VLOW" "x=$vlo" "u=$u")")</span><span><i style=\"background:#e5322d\"></i>$(html_esc "$(tr_ "$T_REP_R_LOW" "x=$vlo" "lo=$lo" "u=$u")")</span><span><i style=\"background:#2e9b4a\"></i>$(html_esc "$(tr_ "$T_REP_R_IN" "lo=$lo" "hi=$hi" "u=$u")")</span><span><i style=\"background:#f0a020\"></i>$(html_esc "$(tr_ "$T_REP_R_HIGH" "hi=$hi" "x=$vhi" "u=$u")")</span><span><i style=\"background:#c76a00\"></i>$(html_esc "$(tr_ "$T_REP_R_VHIGH" "x=$vhi" "u=$u")")</span></div>"
      if (( TIR_TARGET > 0 )); then
        local gw=$(( pir * 100 / TIR_TARGET )); (( gw > 100 )) && gw=100
        if (( pir >= TIR_TARGET )); then gt=$(tr_ "$T_REP_GOAL_MET" "g=$TIR_TARGET" "r=$pir"); else gt=$(tr_ "$T_REP_GOAL_TODO" "g=$TIR_TARGET" "r=$pir" "d=$(( TIR_TARGET - pir ))"); fi
        echo "<div class=\"goal\"><div class=\"goalbar\"><i class=\"$( (( pir >= TIR_TARGET )) && echo met || echo todo )\" style=\"width:${gw}%\"></i></div><span class=\"muted\">$(html_esc "$gt")</span></div>"
      fi
      # --- the time in ranges against the consensus targets (fixed limits 54 / 70 / 180 / 250 mg/dL)
      local tgl tg_tir tg_b70 tg_b54 tg_a180 tg_a250 l70 l180 l54 l250
      tgl=$(grep -m1 '^TG|' <<<"$out"); IFS='|' read -r _ tg_tir tg_b70 tg_b54 tg_a180 tg_a250 <<<"$tgl"
      if [ -n "$tg_tir" ]; then
        fmt_into l70 70; fmt_into l180 180; fmt_into l54 54; fmt_into l250 250
        tg_row() {   # tg_row LABEL VALUE(one decimal) TARGET_TEXT MET(0|1)
          local st="$T_REP_TG_NOT" col='#c0392b'; (( $4 )) && { st=$T_REP_TG_MET; col='#2e9b4a'; }
          echo "<tr><td>$(html_esc "$1")</td><td>$2%</td><td>$(html_esc "$3")</td><td style=\"color:$col;font-weight:bold\">$(html_esc "$st")</td></tr>"
        }
        echo "<h2>$(html_esc "$T_REP_TG")</h2><table><tr><th></th><th>$(html_esc "$T_REP_TG_YOURS")</th><th>$(html_esc "$T_REP_TG_TARGET")</th><th></th></tr>"
        tg_row "$(tr_ "$T_REP_TG_TIR" "lo=$l70" "hi=$l180" "u=$u")" "$tg_tir" ">= 70%" $(( 10#${tg_tir/./} >= 700 ))
        tg_row "$(tr_ "$T_REP_TG_BELOW" "x=$l70" "u=$u")" "$tg_b70" "< 4%" $(( 10#${tg_b70/./} < 40 ))
        tg_row "$(tr_ "$T_REP_TG_BELOW" "x=$l54" "u=$u")" "$tg_b54" "< 1%" $(( 10#${tg_b54/./} < 10 ))
        tg_row "$(tr_ "$T_REP_TG_ABOVE" "x=$l180" "u=$u")" "$tg_a180" "< 25%" $(( 10#${tg_a180/./} < 250 ))
        tg_row "$(tr_ "$T_REP_TG_ABOVE" "x=$l250" "u=$u")" "$tg_a250" "< 5%" $(( 10#${tg_a250/./} < 50 ))
        echo "<tr><td>$(html_esc "$T_REP_CV")</td><td>${cv}%</td><td>&lt;= 36%</td><td style=\"color:$( (( cv <= 36 )) && echo '#2e9b4a' || echo '#c0392b' );font-weight:bold\">$(html_esc "$( (( cv <= 36 )) && echo "$T_REP_TG_MET" || echo "$T_REP_TG_NOT" )")</td></tr></table>"
        echo "<p class=\"muted\">$(html_esc "$T_REP_TG_NOTE")</p>"
      fi
      # --- how fast the glucose changes (the share of readings by the rate over the previous ~15 minutes)
      local rcl rc_n rc0 rc1 rc2 rc3 rc4 r1t r2t
      rcl=$(grep -m1 '^RC|' <<<"$out"); IFS='|' read -r _ rc_n rc0 rc1 rc2 rc3 rc4 <<<"$rcl"
      if [ -n "$rc_n" ]; then
        if [ "$GLUCOSE_UNIT" = mmol ]; then r1t="0.06 mmol/L"; r2t="0.11 mmol/L"; else r1t="1 mg/dL"; r2t="2 mg/dL"; fi
        rcseg() { local lab=""; (( ${1%.*} >= 6 )) && lab="${1%.*}%"; echo -n "<div style=\"flex:$1;background:$2\" title=\"$(html_esc "$3"): $1%\">$lab</div>"; }
        echo "<h2>$(html_esc "$T_REP_RC")</h2>"
        echo "<div class=\"bar fade\" style=\"background:$(fade_bg "var(--rff) var(--rf) var(--rs) var(--rr) var(--rrf)" "$rc0" "$rc1" "$rc2" "$rc3" "$rc4")\">$(rcseg "$rc0" '#3b6fb6' "$(tr_ "$T_REP_RC_FF" "t=$r2t")")$(rcseg "$rc1" '#9db9e0' "$(tr_ "$T_REP_RC_F" "t=$r1t")")$(rcseg "$rc2" '#cfcfcf' "$(tr_ "$T_REP_RC_S" "t=$r1t")")$(rcseg "$rc3" '#f2c28b' "$(tr_ "$T_REP_RC_R" "t=$r1t")")$(rcseg "$rc4" '#d9822b' "$(tr_ "$T_REP_RC_RF" "t=$r2t")")</div>"
        echo "<div class=\"legend\"><span><i style=\"background:#3b6fb6\"></i>$(html_esc "$(tr_ "$T_REP_RC_FF" "t=$r2t")") ${rc0}%</span><span><i style=\"background:#9db9e0\"></i>$(html_esc "$(tr_ "$T_REP_RC_F" "t=$r1t")") ${rc1}%</span><span><i style=\"background:#cfcfcf\"></i>$(html_esc "$(tr_ "$T_REP_RC_S" "t=$r1t")") ${rc2}%</span><span><i style=\"background:#f2c28b\"></i>$(html_esc "$(tr_ "$T_REP_RC_R" "t=$r1t")") ${rc3}%</span><span><i style=\"background:#d9822b\"></i>$(html_esc "$(tr_ "$T_REP_RC_RF" "t=$r2t")") ${rc4}%</span></div>"
        echo "<p class=\"muted\">$(html_esc "$T_REP_RC_NOTE")</p>"
      fi
      # --- comparison with the previous period of the same length (only when it has data)
      local pline qn qmean qcv qvl qlw qir qhg qvh qgmi qcov qepn qepm
      pline=$(grep -m1 '^P|' <<<"$out")
      if [ -n "$pline" ]; then
        IFS='|' read -r k qn qmean _ qcv qvl qlw qir qhg qvh qgmi qcov qepn qepm qnar qgri <<<"$pline"
        local cepn cepm; cepn=$(grep -c '^E|' <<<"$out"); cepm=$(grep '^E|' <<<"$out" | awk -F'|' '{ s += $3 } END { print s + 0 }')
        local m_p m_c dd
        cmp_row() {   # label previous current change
          echo "<tr><td>$(html_esc "$1")</td><td>$(html_esc "$2")</td><td>$(html_esc "$3")</td><td>$(html_esc "$4")</td></tr>"
        }
        sgn() { local d=$1; if (( d > 0 )); then printf '+%d' "$d"; else printf '%d' "$d"; fi; }   # 0 and negatives as they are
        local cmp_h cmp_p cmp_c pa pb
        if (( custom )); then
          pa=$(date -r "$P_PS" +%Y-%m-%d); pb=$(date -r $(( (cmpmode ? P_QE : P_S) - 86400 )) +%Y-%m-%d)
          cmp_h=$T_REP_CMP_R; cmp_p=$(tr_ "$T_REP_CMP_PREV_R" "a=$pa" "b=$pb"); cmp_c=$(tr_ "$T_REP_CMP_CUR_R" "a=$P_A" "b=$P_B")
        else cmp_h=$(tr_ "$T_REP_CMP" "n=$days"); cmp_p=$(tr_ "$T_REP_CMP_PREV" "n=$days"); cmp_c=$(tr_ "$T_REP_CMP_CUR" "n=$days"); fi
        echo "<h2>$(html_esc "$cmp_h")</h2>"
        echo "<table><tr><th></th><th>$(html_esc "$cmp_p")</th><th>$(html_esc "$cmp_c")</th><th>$(html_esc "$T_REP_CMP_DELTA")</th></tr>"
        cmp_row "$T_REP_READINGS" "$qn" "$n" "$(sgn $(( n - qn )))"
        cmp_row "$T_REP_COVERAGE" "${qcov}%" "${cov}%" "$(sgn $(( cov - qcov )))"
        printf -v m_p '%.0f' "$qmean"; printf -v m_c '%.0f' "$mean"
        local md=$(( m_c - m_p )) mdt
        if [ "$GLUCOSE_UNIT" = mmol ]; then
          local ad=$md; (( ad < 0 )) && ad=$(( -ad )); local t=$(( (ad * 10000 + 9009) / 18018 ))
          mdt="$(( t / 10 )).$(( t % 10 ))"; (( md > 0 && t > 0 )) && mdt="+$mdt"; (( md < 0 && t > 0 )) && mdt="-$mdt"
        else mdt=$(sgn "$md"); fi
        fmt_into m_p "$m_p"; fmt_into m_c "$m_c"
        cmp_row "$T_REP_MEAN ($u)" "$m_p" "$m_c" "$mdt"
        if (( cov >= 70 && qcov >= 70 )); then
          dd=$(awk -v a="$gmi" -v b="$qgmi" 'BEGIN { printf "%+.1f", a - b }')
          cmp_row "$T_REP_GMI" "${qgmi}%" "${gmi}%" "$dd"
        else cmp_row "$T_REP_GMI" "$T_REP_NA_SHORT" "$T_REP_NA_SHORT" ""; fi
        cmp_row "$T_REP_CV" "${qcv}%" "${cv}%" "$(sgn $(( cv - qcv )))"
        cmp_row "$T_REP_CMP_TIR" "${qir}%" "${pir}%" "$(sgn $(( pir - qir )))"
        cmp_row "$T_REP_CMP_BELOW" "$(( qvl + qlw ))%" "$(( pvl + plw ))%" "$(sgn $(( pvl + plw - qvl - qlw )))"
        cmp_row "$T_REP_CMP_ABOVE" "$(( qhg + qvh ))%" "$(( phg + pvh ))%" "$(sgn $(( phg + pvh - qhg - qvh )))"
        cmp_row "$(tr_ "$T_REP_NARROW" "lo=$nlo_t" "hi=$nhi_t" "u=$u")" "${qnar}%" "${nar}%" "$(sgn $(( nar - qnar )))"
        cmp_row "$T_REP_GRI" "$qgri" "$gri" "$(awk -v a="$gri" -v b="$qgri" 'BEGIN { printf "%+.1f", a - b }')"
        cmp_row "$T_REP_CMP_LOWS" "$qepn" "$cepn" "$(sgn $(( cepn - qepn )))"
        cmp_row "$T_REP_CMP_LOWMIN" "$qepm" "$cepm" "$(sgn $(( cepm - qepm )))"
        echo "</table>"
        (( qcov < 70 )) && echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_REP_CMP_LOWDATA" "c=$qcov")")</p>"
      fi
      # --- night / day and weekdays / weekends, as the numbers differ a lot between them
      part_table() {   # part_table TITLE PART1 PART2: a table of two of the N records
        local pa pb
        echo "<h2>$(html_esc "$1")</h2><table><tr><th></th><th>$(html_esc "$T_REP_COL_N")</th><th>$(html_esc "$T_REP_COL_MEAN") ($u)</th><th>$(html_esc "$T_REP_CV")</th><th>$(html_esc "$T_REP_COL_TIR")</th><th>$(html_esc "$T_REP_COL_LOW")</th><th>$(html_esc "$T_REP_COL_HIGH")</th><th>$(html_esc "$(tr_ "$T_REP_COL_NARROW" "lo=$nlo_t" "hi=$nhi_t")")</th></tr>"
        grep -E "^N\|($2|$3)\|" <<<"$out" | while IFS='|' read -r k a b c d e f2 g mm nr; do
          local pm pn
          case $a in
            1) printf -v pa '%02d:00' "$NIGHT_START"; printf -v pb '%02d:00' "$NIGHT_END"; pn=$(tr_ "$T_REP_PART_NIGHT" "a=$pa" "b=$pb") ;;
            2) printf -v pa '%02d:00' "$NIGHT_END"; printf -v pb '%02d:00' "$NIGHT_START"; pn=$(tr_ "$T_REP_PART_DAY" "a=$pa" "b=$pb") ;;
            3) pn=$T_REP_PART_WEEKDAYS ;;
            *) pn=$T_REP_PART_WEEKEND ;;
          esac
          printf -v pm '%.0f' "$c"; fmt_into pm "$pm"
          echo "<tr><td>$(html_esc "$pn")</td><td>$b</td><td>$pm</td><td>${e}%</td><td>${f2}%</td><td>${g}%</td><td>${mm}%</td><td>${nr}%</td></tr>"
        done
        echo "</table>"
      }
      grep -q '^N|[12]|' <<<"$out" && part_table "$T_REP_PARTS" 1 2
      grep -q '^N|[34]|' <<<"$out" && part_table "$T_REP_WEEK" 3 4
      echo "<h2>$(html_esc "$T_REP_PROFILE")</h2>"
      local pmarks; pmarks=$(profile_marks "$nrows")
      echo "<svg viewBox=\"0 0 720 $([ -n "$pmarks" ] && echo 348 || echo 300)\" xmlns=\"http://www.w3.org/2000/svg\">"
      grep '^G|' <<<"$out" | sed 's/^G|//'
      echo "<text x=\"6\" y=\"290\" font-size=\"11\" fill=\"#666\">$u</text>"
      [ -n "$pmarks" ] && echo "$pmarks"
      echo "</svg>"
      echo "<p class=\"muted\">$(html_esc "$T_REP_PROFILE_NOTE")$( [ -n "$pmarks" ] && echo " $(html_esc "$T_REP_MARKS_NOTE")" )</p>"
      # --- the heat map of every hour (or weekday x hour for a long period) and the time in ranges by hour
      local hmh; hmh=$(grep -m1 '^HM|[0-9]' <<<"$out"); hmh=${hmh#HM|}
      if [ -n "$hmh" ]; then
        if (( days <= 31 )); then echo "<h2>$(html_esc "$T_REP_HEATMAP")</h2>"; else echo "<h2>$(html_esc "$T_REP_HEATMAP_WEEK")</h2>"; fi
        echo "<svg viewBox=\"0 0 720 $hmh\" xmlns=\"http://www.w3.org/2000/svg\">"
        grep '^HM|<' <<<"$out" | sed 's/^HM|//'
        echo "</svg><p class=\"muted\">$(html_esc "$T_REP_HEATMAP_NOTE")</p>"
        echo "<h2>$(html_esc "$T_REP_HOURLY")</h2><svg viewBox=\"0 0 720 170\" xmlns=\"http://www.w3.org/2000/svg\">"
        grep '^HQ|<' <<<"$out" | sed 's/^HQ|//'
        echo "</svg><p class=\"muted\">$(html_esc "$(tr_ "$T_REP_HOURLY_NOTE" "vlo=$vlo" "lo=$lo" "hi=$hi" "vhi=$vhi" "u=$u")")</p>"
      fi
      # --- week by week, for a period of three weeks or more
      if (( days >= 21 )) && [ "$(grep -c '^K|' <<<"$out")" -ge 3 ]; then
        echo "<h2>$(html_esc "$T_REP_WEEKS")</h2><svg viewBox=\"0 0 720 170\" xmlns=\"http://www.w3.org/2000/svg\">"
        grep '^K|' <<<"$out" | LC_ALL=C awk -F'|' -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" -v unit="$UNIT_TXT" -v tbelow="$e_below" -v tin="$e_in" -v tabove="$e_above" "$WEEK_AWK" | sed 's/^WK|//'
        echo "</svg><p class=\"muted\">$(html_esc "$T_REP_WEEKS_NOTE")</p>"
      fi
      echo "<h2>$(html_esc "$T_REP_DAYS")</h2><table><tr><th>$(html_esc "$T_REP_COL_DATE")</th><th>$(html_esc "$T_REP_COL_N")</th><th>$(html_esc "$T_REP_COL_MEAN") ($u)</th><th>$(html_esc "$T_REP_COL_RANGE") ($u)</th><th>$(html_esc "$T_REP_COL_TIR")</th><th>$(html_esc "$T_REP_COL_LOW")</th></tr>"
      grep '^D|' <<<"$out" | while IFS='|' read -r k a b c d e f2 g _; do
        local m1 a1 b1; printf -v m1 '%.0f' "$c"; fmt_into m1 "$m1"; fmt_into a1 "$d"; fmt_into b1 "$e"
        echo "<tr><td>$a</td><td>$b</td><td>$m1</td><td>$a1 &ndash; $b1</td><td>${f2}%</td><td>${g}%</td></tr>"
      done
      echo "</table>"
      # --- the best and the hardest day: the chart of each, with its notes and sensor starts
      local bwd
      bwd=$(grep '^D|' <<<"$out" | awk -F'|' '$9 + 0 >= 12 { if (bi == "" || $7 > bi_v || ($7 == bi_v && $8 < bi_b)) { bi = $2; bi_v = $7; bi_b = $8; bi_m = $4 }
                                 if (wi == "" || $7 < wi_v || ($7 == wi_v && $8 >= wi_b)) { wi = $2; wi_v = $7; wi_b = $8; wi_m = $4 } }
                               END { if (bi != "") printf "%s|%d|%d|%.0f|%s|%d|%d|%.0f\n", bi, bi_v, bi_b, bi_m, wi, wi_v, wi_b, wi_m }')
      if [ -n "$bwd" ]; then
        local bd bv bb bm wd wv wb wm bmt wmt
        IFS='|' read -r bd bv bb bm wd wv wb wm <<<"$bwd"
        fmt_into bmt "$bm"; fmt_into wmt "$wm"
        echo "<h2>$(html_esc "$T_REP_BESTWORST")</h2><p class=\"muted\">$(html_esc "$T_REP_BESTWORST_NOTE")</p>"
        echo "<h3>$(html_esc "$(tr_ "$T_REP_BEST_DAY" "d=$bd")") <small>&middot; $(html_esc "$(tr_ "$T_REP_DAY_STATS" "t=$bv" "b=$bb" "m=$bmt" "u=$u")")</small></h3>"
        render_day_chart "$bd" dcbest
        if [ "$wd" != "$bd" ]; then
          echo "<h3>$(html_esc "$(tr_ "$T_REP_HARD_DAY" "d=$wd")") <small>&middot; $(html_esc "$(tr_ "$T_REP_DAY_STATS" "t=$wv" "b=$wb" "m=$wmt" "u=$u")")</small></h3>"
          render_day_chart "$wd" dchard
        fi
      fi
      echo "<h2>$(html_esc "$(tr_ "$T_REP_LOWS" "lo=$lo" "u=$u")")</h2>"
      if grep -q '^E|' <<<"$out"; then
        # at night or by day, by the hour of the start
        local en=0 ec=0 eh es_a es_b
        while IFS='|' read -r k a b c; do
          ec=$(( ec + 1 )); eh=$(( 10#${a:11:2} ))
          if (( NIGHT_START < NIGHT_END )); then (( eh >= NIGHT_START && eh < NIGHT_END )) && en=$(( en + 1 ))
          else (( eh >= NIGHT_START || eh < NIGHT_END )) && en=$(( en + 1 )); fi
        done < <(grep '^E|' <<<"$out")
        printf -v es_a '%02d:00' "$NIGHT_START"; printf -v es_b '%02d:00' "$NIGHT_END"
        echo "<p>$(html_esc "$(tr_ "$T_REP_LOWS_SPLIT" "k=$en" "c=$ec" "a=$es_a" "b=$es_b" "d=$(( ec - en ))")")</p>"
        echo "<table><tr><th>$(html_esc "$T_REP_COL_START")</th><th>$(html_esc "$T_REP_COL_DUR")</th><th>$(html_esc "$T_REP_COL_LOWEST") ($u)</th><th>$(html_esc "$T_REP_COL_FALL30") ($u)</th><th style=\"text-align:left\">$(html_esc "$T_REP_COL_NOTES3")</th></tr>"
        grep '^E|' <<<"$out" | tail -n 25 | while IFS='|' read -r k a b c f2 g; do
          local lv fl fs=- nb="" nep2 nt2 nx2
          fmt_into lv "$c"
          if [[ $f2 =~ ^-?[0-9]+$ ]]; then
            (( f2 > 0 )) && fs=- || fs=+; fl=${f2#-}; fmt_into fl "$fl"; fl="$fs$fl"; [ "$f2" = 0 ] && fl=0
          else fl="&ndash;"; fi
          if [[ $g =~ ^[0-9]{9,11}$ ]] && (( g > 0 )); then
            while IFS=, read -r nep2 _ nt2 nx2; do
              [[ $nep2 =~ ^[0-9]+$ ]] || continue
              (( nep2 >= g - 10800 && nep2 <= g )) && nb="${nb:+$nb; }$nt2 ${nx2:0:25}"
            done <<<"$nrows"
          fi
          echo "<tr><td>$a</td><td>$b</td><td>$lv</td><td>$fl</td><td style=\"text-align:left\">$(html_esc "${nb:-}")</td></tr>"
        done
        echo "</table><p class=\"muted\">$(html_esc "$T_REP_LOWS_NOTE")</p>"
      else
        echo "<p>$(html_esc "$T_REP_LOWS_NONE")</p>"
      fi
      local evf="$LOG_DIR/events.csv" evrows=""
      [ -r "$evf" ] && evrows=$(awk -F, -v t="$P_S" -v e="$P_E" '$4 == "sensor_start" && $1 + 0 >= t && (e == 0 || $1 + 0 < e) { print $2 " " $3 }' "$evf" 2>/dev/null)
      if [ "$(grep '^Z|' <<<"$out" | awk -F'|' '$4 + 0 >= 12' | wc -l | tr -d ' ')" -ge 2 ]; then
        echo "<h2>$(html_esc "$T_REP_SENSOR_TABLE")</h2><table><tr><th>$(html_esc "$T_REP_COL_START")</th><th>$(html_esc "$T_REP_COL_N")</th><th>$(html_esc "$T_REP_COL_MEAN") ($u)</th><th>$(html_esc "$T_REP_CV")</th><th>$(html_esc "$T_REP_COL_TIR")</th><th>$(html_esc "$T_REP_COL_LOW")</th><th>$(html_esc "$T_REP_COL_FIRST24") ($u)</th></tr>"
        grep '^Z|' <<<"$out" | while IFS='|' read -r k a b c d e f2 g mm nr; do
          (( c >= 12 )) || continue                                          # a sensor with a handful of readings says nothing
          local zm zf=-; printf -v zm '%.0f' "$d"; fmt_into zm "$zm"
          if [ -n "$nr" ]; then printf -v zf '%.0f' "$nr"; fmt_into zf "$zf"; else zf="&ndash;"; fi
          echo "<tr><td>$(html_esc "$(date -r "$b" '+%Y-%m-%d %H:%M' 2>/dev/null)")</td><td>$c</td><td>$zm</td><td>${e}%</td><td>${f2}%</td><td>${g}%</td><td>$zf</td></tr>"
        done
        echo "</table><p class=\"muted\">$(html_esc "$T_REP_SENSOR_NOTE")</p>"
        local scn; scn=$(grep -m1 '^SCN|' <<<"$out"); scn=${scn#SCN|}
        if [[ $scn =~ ^[0-9]+$ ]] && (( scn >= 2 )); then
          echo "<h3>$(html_esc "$(tr_ "$T_REP_SENSOR_FIRST" "u=$u")")</h3><svg viewBox=\"0 0 720 236\" xmlns=\"http://www.w3.org/2000/svg\">"
          grep '^SC|<' <<<"$out" | sed 's/^SC|//'
          echo "<text x=\"41\" y=\"16\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">$UNIT_TXT</text></svg>"
          echo "<p class=\"muted\">$(html_esc "$T_REP_SENSOR_FIRST_NOTE")</p>"
        fi
      elif [ -n "$evrows" ]; then
        echo "<h2>$(html_esc "$T_REP_SENSORS")</h2><ul>"
        while IFS= read -r line; do echo "<li>$(html_esc "$line")</li>"; done <<<"$evrows"
        echo "</ul>"
      fi
      if [ -n "$nrows" ]; then
        echo "<h2>$(html_esc "$T_REP_NOTES")</h2><table><tr><th>$(html_esc "$T_REP_COL_TIME")</th><th>$(html_esc "$T_REP_COL_NOTE")</th><th>$(html_esc "$T_REP_COL_ATNOTE") ($u)</th><th>$(html_esc "$T_REP_COL_HIGHEST2") ($u)</th><th>$(html_esc "$T_REP_COL_LOWEST2") ($u)</th></tr>"
        local ni=0 nd nt nx meals=""
        while IFS=, read -r _ nd nt nx; do
          ni=$(( ni + 1 )); local nat nhi nlo nht n2h ncur
          IFS='|' read -r _ _ nat nhi nlo nht n2h ncur <<<"$(grep -m1 "^T|$ni|" <<<"$out")"
          if [ -n "$nat" ] && [ -n "$nhi" ] && is_meal_note "$nx"; then meals="$meals$nat|$nhi|$nht|$n2h|$(html_esc "$MEAL_HIT")|$ncur"$'\n'; fi
          [ -n "$nat" ] && fmt_into nat "$nat" || nat="&ndash;"
          [ -n "$nhi" ] && fmt_into nhi "$nhi" || nhi="&ndash;"
          [ -n "$nlo" ] && fmt_into nlo "$nlo" || nlo="&ndash;"
          echo "<tr><td>$(html_esc "$nd $nt")</td><td style=\"text-align:left\">$(html_esc "$nx")</td><td>$nat</td><td>$nhi</td><td>$nlo</td></tr>"
        done <<<"$nrows"
        echo "</table>"
        # --- what the glucose did after the meals (notes holding a MEAL_WORDS word), when there are at least three of them
        local mline meal_n m_at m_hi m_rise m_hit m_n2 m_v2 mw=${MEAL_WORDS-$T_MEAL_WORDS}
        mline=$(printf '%s' "$meals" | awk -F'|' 'NF >= 3 { n++; a += $1; h += $2; if ($3 != "") { t += $3; nt++ } if ($4 != "") { v += $4; n2++ } }
          END { if (n >= 3) printf "%d|%.0f|%.0f|%.0f|%.0f|%d|%.0f\n", n, a / n, h / n, (h - a) / n, (nt ? t / nt : 0), n2, (n2 ? v / n2 : 0) }' 2>/dev/null)
        if [ -n "$mline" ]; then
          IFS='|' read -r meal_n m_at m_hi m_rise m_hit m_n2 m_v2 <<<"$mline"
          m_rise=$(( m_rise + 0 )); meal_rise_mg=$m_rise; local m_sgn=+; (( m_rise < 0 )) && { m_sgn=-; m_rise=$(( -m_rise )); }
          fmt_into m_at "$m_at"; fmt_into m_hi "$m_hi"; fmt_into m_rise "$m_rise"
          echo "<h2>$(html_esc "$T_REP_MEALS")</h2><table><tr><th></th><th>$(html_esc "$T_REP_MEALS_AVG") ($(html_esc "$(tr_ "$T_REP_MEALS_N" "n=$meal_n")"))</th></tr>"
          echo "<tr><td>$(html_esc "$T_REP_MEALS_AT") ($u)</td><td>$m_at</td></tr>"
          echo "<tr><td>$(html_esc "$T_REP_MEALS_PEAK") ($u)</td><td>$m_hi</td></tr>"
          echo "<tr><td>$(html_esc "$T_REP_MEALS_RISE") ($u)</td><td>$m_sgn$m_rise</td></tr>"
          echo "<tr><td>$(html_esc "$T_REP_MEALS_TIME")</td><td>$m_hit</td></tr>"
          if (( m_n2 > 0 )); then fmt_into m_v2 "$m_v2"; echo "<tr><td>$(html_esc "$T_REP_MEALS_2H") ($u)</td><td>$m_v2</td></tr>"; fi
          echo "</table>"
          local mcurve; mcurve=$(printf '%s' "$meals" | LC_ALL=C awk -F'|' -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" -v allname="$(html_esc "$T_REP_ALLMEALS")" "$MEAL_AWK" 2>/dev/null)
          if [ -n "$mcurve" ]; then
            echo "<h3>$(html_esc "$(tr_ "$T_REP_MEALS_CURVE" "u=$u")")</h3><svg viewBox=\"0 0 720 300\" xmlns=\"http://www.w3.org/2000/svg\">"
            printf '%s\n' "${mcurve//MC|/}"
            echo "</svg><p class=\"muted\">$(html_esc "$T_REP_MEALS_CURVE_NOTE")</p>"
          fi
          echo "<p class=\"muted\">$(html_esc "$(tr_ "$T_REP_MEALS_NOTE" "w=$mw")")</p>"
        fi
      fi
      if [ -n "$risew" ]; then
        local rr ff; fmt_into rr "${rise:-0}"; fmt_into ff "${fall#-}"
        echo "<h2>$(html_esc "$T_REP_RATES")</h2><p>$(html_esc "$(tr_ "$T_REP_RISE" "d=$rr" "u=$u" "t=$risew")")<br>$(html_esc "$(tr_ "$T_REP_FALL" "d=$ff" "u=$u" "t=$fallw")")</p>"
      fi
      # --- data quality: the longest gaps in the readings
      local ysl yn ytot; ysl=$(grep -m1 '^YS|' <<<"$out"); IFS='|' read -r _ yn ytot <<<"$ysl"
      echo "<h2>$(html_esc "$T_REP_QUALITY")</h2>"
      if [ "${yn:-0}" -gt 0 ]; then
        echo "<p>$(html_esc "$(tr_ "$T_REP_GAPS" "c=$yn" "t=$(fmt_span $(( ytot * 60 )))" "p=$(( ytot * 100 / (P_HRS * 60) ))")")</p>"
        echo "<table><tr><th>$(html_esc "$T_REP_COL_START")</th><th>$(html_esc "$T_REP_COL_LEN")</th></tr>"
        grep '^Y|' <<<"$out" | while IFS='|' read -r k a b; do echo "<tr><td>$a</td><td>$(html_esc "$(fmt_span $(( b * 60 )))")</td></tr>"; done
        echo "</table>"
      else echo "<p>$(html_esc "$T_REP_GAPS_NONE")</p>"; fi
      if [ -n "${CGM_REPORT_SUMMARY:-}" ]; then   # a few numbers for the notification of an automatic report: time in range, the one before, low episodes, mean, coverage
        printf '%s|%s|%s|%s|%s\n' "$pir" "$( [ -n "${pline:-}" ] && (( ${qcov:-0} >= 50 )) && echo "$qir" )" "$(grep -c '^E|' <<<"$out")" "${mean%.*}" "$cov" > "$CGM_REPORT_SUMMARY" 2>/dev/null
      fi
      report_analysis
      echo "<p class=\"muted disc\">$(html_esc "$T_REP_DISCLAIMER")</p>"
      report_footer
      echo "</body></html>"
    fi
  } > "$dest.tmp.$$" 2>/dev/null
  [ -n "${CGM_REPORT_BRIEF:-}" ] && brief_page "$dest.tmp.$$" "$(html_esc "$T_REP_SUMMARY")"$'\n'"$(html_esc "$T_REP_TIR")"$'\n'"$(html_esc "$T_REP_TG")"$'\n'"$(html_esc "$T_REP_PROFILE")"$'\n'"$(html_esc "$(tr_ "$T_REP_LOWS" "lo=$lo" "u=$u")")"
  if ! mv "$dest.tmp.$$" "$dest" 2>/dev/null; then rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; exit 1; fi
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open "$dest" 2>/dev/null
  exit 0
}

# brief_page FILE HEADINGS: cuts a finished report down to a one-page summary for a visit: the part before the first section, the sections whose
# heading is one of HEADINGS (one per line, already escaped) and the closing line with the disclaimer; the print style gets a tight A4 layout.
brief_page() {
  local f=$1 kept=$2
  CGM_KEEP="$kept" LC_ALL=C awk 'BEGIN { n = split(ENVIRON["CGM_KEEP"], k, "\n"); for (i = 1; i <= n; i++) ok[k[i]] = 1; on = 1 }
    /^<h2>/ { h = $0; sub(/^<h2>/, "", h); sub(/<\/h2>.*$/, "", h); on = (h in ok) }
    /<\/body><\/html>$/ || /^<p class="muted (disc|footer)">/ { print; next }
    /^<\/style>/ { print "@media print{@page{size:A4;margin:10mm}body{font-size:11px}svg{max-height:210px}h2{margin:12px 0 4px}}" }
    on { print }' "$f" > "$f.brief" 2>/dev/null && mv "$f.brief" "$f" 2>/dev/null
  return 0
}

# `script --compare PERIOD PERIOD` (Reports -> Compare two periods...): a report of the later period with the earlier one as its "previous period", so any two
# periods (months, ranges of dates) can be compared, not only a period and the one of the same length before it. `--compare ask` asks in a dialog for both,
# separated by a space (default: last month and this month).
compare_cmd() {
  local a=${1:-} b=${2:-} ans
  if [ "$a" = ask ]; then
    ans=$(note_dialog "$T_COMPARE_PROMPT" "$T_COMPARE_TITLE" "last-month month") || exit 0
    read -r a b _ <<<"$ans"
  fi
  if [ -z "$a" ] || [ -z "$b" ]; then
    echo "$T_COMPARE_BAD" >&2; osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_COMPARE_BAD" >/dev/null 2>&1; exit 1
  fi
  CGM_COMPARE_PREV=$a generate_report "$b"
}

# `script --pdf [PERIOD]` (Reports -> Save as PDF): makes the report (without opening it) and turns it into a PDF with a Chromium-based
# browser (PDF_BROWSER, or Chrome, Edge, Brave or Chromium from /Applications) running without a window; the print style of the report
# is light and compact. Without such a browser the report is opened and a notification explains how to print it to a PDF.
pdf_cmd() {
  local per=${1:-14} html out b="" prof pid i
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_REP_NOLOG" >&2; show_note "$T_REP_AUTO_TITLE" "$T_REP_NOLOG"; exit 1; fi
  clean_report_tmp
  html=$( CGM_REPORT_NO_OPEN=1 generate_report "$per" ) || exit 1
  html=${html##*$'\n'}
  [ -s "$html" ] || exit 1
  if ! grep -q '<h2>' "$html" 2>/dev/null; then echo "$T_PDF_NODATA" >&2; show_note "$T_REP_AUTO_TITLE" "$T_PDF_NODATA"; exit 1; fi    # the report says "no readings"
  find_pdf_browser; b=$PDF_BIN
  if [ -z "$b" ]; then open "$html" 2>/dev/null; show_note "$T_REP_AUTO_TITLE" "$T_PDF_NOBROWSER"; exit 0; fi
  out="${html%.html}.pdf"; rm -f "$out"
  prof=$(mktemp -d "${TMPDIR:-/tmp}/cgmpdf.XXXXXX") || exit 1
  "$b" --headless=new --disable-gpu --no-first-run --no-pdf-header-footer --user-data-dir="$prof" --print-to-pdf="$out" "file://$html" >/dev/null 2>&1 &
  pid=$!
  for (( i = 0; i < 120; i++ )); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  rm -rf "$prof"
  [ -s "$out" ] || { echo "the browser did not write $out" >&2; rm -f "$out"; open "$html" 2>/dev/null; exit 1; }
  chmod 600 "$out" 2>/dev/null
  open -R "$out" 2>/dev/null
  show_note "$T_REP_AUTO_TITLE" "$T_PDF_DONE: ${out##*/}"
  echo "$out"
  exit 0
}

