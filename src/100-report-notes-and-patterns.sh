# auto_reports: with REPORT_AUTO on, saves a report of the week on Sunday evening (from 18:00) and, in the first days of a month, a report of the
# month that has just ended, into report/archive (named after the week or the month), and says so in a notification. It checks at
# most once an hour (cache/report.check) and writes a marker before it starts, so nothing is made twice; the report is built by a
# background job, so the refresh is not slowed down.
auto_reports() {
  (( REPORT_AUTO )) && [ -n "$LOG_DIR" ] || return 0
  local f="$CACHE_DIR/report.check" last=0 dow hr week month pm py pmm
  [ -r "$f" ] && read -r last < "$f"; [[ $last =~ ^[0-9]+$ ]] || last=0
  (( NOW - last >= 3600 )) || return 0
  ensure_dir "$CACHE_DIR"; echo "$NOW" > "$f" 2>/dev/null
  read -r dow hr week month < <(date -r "$NOW" '+%u %H %G-W%V %Y-%m')
  if (( dow == 7 && 10#$hr >= 18 )) && [ "$(cat "$CACHE_DIR/report.week" 2>/dev/null)" != "$week" ]; then
    echo "$week" > "$CACHE_DIR/report.week" 2>/dev/null
    ( ( CGM_REPORT_SUMMARY="$CACHE_DIR/report.summary" CGM_REPORT_OUT="$BASE/report/archive/report-$week.html" CGM_REPORT_NO_OPEN=1 generate_report 7 ) >/dev/null 2>&1
      [ -s "$BASE/report/archive/report-$week.html" ] && show_note "$T_REP_AUTO_TITLE" "$(week_summary_text "$week")" ) </dev/null >/dev/null 2>&1 &
  fi
  py=${month%-*}; pmm=$(( 10#${month#*-} - 1 )); (( pmm == 0 )) && { pmm=12; py=$(( py - 1 )); }
  pm=$(printf '%04d-%02d' "$py" "$pmm")
  if [ "$(cat "$CACHE_DIR/report.month" 2>/dev/null)" != "$pm" ] && compgen -G "$LOG_DIR/??-${pm#*-}-${pm%-*}.log" >/dev/null; then
    echo "$pm" > "$CACHE_DIR/report.month" 2>/dev/null
    ( ( CGM_REPORT_OUT="$BASE/report/archive/report-$pm.html" CGM_REPORT_NO_OPEN=1 generate_report "$pm" ) >/dev/null 2>&1
      [ -s "$BASE/report/archive/report-$pm.html" ] && show_note "$T_REP_AUTO_TITLE" "$(tr_ "$T_REP_AUTO_MONTH" "m=$pm")" ) </dev/null >/dev/null 2>&1 &
  fi
  return 0
}
# week_summary_text WEEK: the text of the notification about the weekly report: the time in range and its change from the week before, the low episodes
# and the mean, from the numbers the report left in cache/report.summary (just the plain message when there are none or the week had little data).
week_summary_text() {
  local f="$CACHE_DIR/report.summary" tir qir lows mean cov chg="" m
  if [ -r "$f" ]; then IFS='|' read -r tir qir lows mean cov < "$f"; rm -f "$f"; fi
  if [[ ${tir:-} =~ ^[0-9]+$ && ${lows:-} =~ ^[0-9]+$ && ${mean:-} =~ ^[0-9]+$ && ${cov:-} =~ ^[0-9]+$ ]] && (( cov >= 50 )); then
    if [[ $qir =~ ^[0-9]+$ ]]; then
      m=$(( tir - qir )); (( m > 0 )) && m="+$m"
      chg=$(tr_ "$T_REP_AUTO_CHANGE" "d=$m")
    fi
    fmt_into mean "$mean"
    tr_ "$T_REP_AUTO_WEEK_SUM" "w=$1" "t=$tir" "c=$chg" "n=$lows" "m=$mean" "u=$UNIT_TXT"
  else tr_ "$T_REP_AUTO_WEEK" "w=$1"; fi
}
# show_note TITLE MESSAGE: a system notification (the text goes in as an argument, never into the AppleScript code).
show_note() {
  osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null 2>&1
}

# note_in_list TEXT LIST: succeeds when the note contains one of the words of LIST (";"-separated), ignoring case.
note_in_list() {
  local -a words=(); local w r=1 IFS=';'
  read -ra words <<<"$2"
  shopt -s nocasematch
  for w in "${words[@]}"; do
    w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && { r=0; break; }
  done
  shopt -u nocasematch
  return $r
}
# profile_marks NOTES: SVG ticks for the notes of the period under the daily profile, by time of day: one row for meals (MEAL_WORDS), one for activity
# (ACTIVITY_WORDS) and one for doses (DOSE_WORDS); the legend names the rows that have a tick. Prints nothing when no note belongs to a row. The notes
# are only shown, never evaluated.
profile_marks() {
  local nd nt nx hh mm x10 xs t row_meal="" row_act="" row_dose="" leg="" lx=46 aw=${ACTIVITY_WORDS-$T_ACTIVITY_WORDS} dw=${DOSE_WORDS-$T_DOSE_WORDS}
  [ -n "$1" ] || return 0
  while IFS=, read -r _ nd nt nx; do
    [[ $nt =~ ^([0-9]{2}):([0-9]{2})$ ]] || continue
    hh=$(( 10#${BASH_REMATCH[1]} )); mm=$(( 10#${BASH_REMATCH[2]} ))
    (( hh < 24 && mm < 60 )) || continue
    x10=$(( 460 + 6620 * (hh * 60 + mm) / 1440 )); xs="${x10%?}.${x10: -1}"
    t=$(html_esc "$nd $nt $nx")
    if is_meal_note "$nx"; then row_meal="$row_meal<line x1=\"$xs\" y1=\"298\" x2=\"$xs\" y2=\"304\" stroke=\"#d35400\" stroke-width=\"3\" stroke-opacity=\"0.6\"><title>$t</title></line>"$'\n'; fi
    if note_in_list "$nx" "$aw"; then row_act="$row_act<line x1=\"$xs\" y1=\"306\" x2=\"$xs\" y2=\"312\" stroke=\"#0b6fa4\" stroke-width=\"3\" stroke-opacity=\"0.6\"><title>$t</title></line>"$'\n'; fi
    if note_in_list "$nx" "$dw"; then row_dose="$row_dose<line x1=\"$xs\" y1=\"314\" x2=\"$xs\" y2=\"320\" stroke=\"#8e44ad\" stroke-width=\"3\" stroke-opacity=\"0.6\"><title>$t</title></line>"$'\n'; fi
  done <<<"$1"
  [ -n "$row_meal$row_act$row_dose" ] || return 0
  printf '%s%s%s' "$row_meal" "$row_act" "$row_dose"
  if [ -n "$row_meal" ]; then leg="$leg<line x1=\"$lx\" y1=\"336\" x2=\"$((lx + 14))\" y2=\"336\" stroke=\"#d35400\" stroke-width=\"3\"/><text x=\"$((lx + 19))\" y=\"340\" font-size=\"11\" fill=\"#444\">$(html_esc "$T_REP_MARK_MEAL")</text>"$'\n'; lx=$(( lx + 120 )); fi
  if [ -n "$row_act" ]; then leg="$leg<line x1=\"$lx\" y1=\"336\" x2=\"$((lx + 14))\" y2=\"336\" stroke=\"#0b6fa4\" stroke-width=\"3\"/><text x=\"$((lx + 19))\" y=\"340\" font-size=\"11\" fill=\"#444\">$(html_esc "$T_REP_MARK_ACTIVITY")</text>"$'\n'; lx=$(( lx + 120 )); fi
  if [ -n "$row_dose" ]; then leg="$leg<line x1=\"$lx\" y1=\"336\" x2=\"$((lx + 14))\" y2=\"336\" stroke=\"#8e44ad\" stroke-width=\"3\"/><text x=\"$((lx + 19))\" y=\"340\" font-size=\"11\" fill=\"#444\">$(html_esc "$T_REP_MARK_DOSE")</text>"$'\n'; fi
  printf '%s' "$leg"
  return 0
}

# is_meal_note TEXT: succeeds when the note contains one of the MEAL_WORDS (";"-separated, default from the translation),
# ignoring case (letters outside ASCII only where the system locale knows their case, so list both spellings if in doubt).
is_meal_note() {
  local -a words=(); local w r=1 IFS=';'
  read -ra words <<<"${MEAL_WORDS-$T_MEAL_WORDS}"
  shopt -s nocasematch
  for w in "${words[@]}"; do
    w=${w#"${w%%[![:space:]]*}"}; w=${w%"${w##*[![:space:]]}"}
    [ -n "$w" ] && [[ $1 == *"$w"* ]] && { r=0; MEAL_HIT=$w; break; }
  done
  shopt -u nocasematch
  return $r
}

# note_words NOTES: "N|epoch|word" for every note (the first word of its text, lower case; notes without a usable word are skipped).
# The rows are "epoch,date,time,text".
note_words() {
  awk -F, '$1 ~ /^[0-9]+$/ { split($4, tk, /[ \t]+/); w = tolower(tk[1]); sub(/[.,;:!?]+$/, "", w)
           if (length(w) >= 3 && length(w) <= 20 && w !~ /[|]/) print "N|" $1 "|" w "|" NR }' <<<"$1"
}
# pattern_note_lows NOTES OUT: "episodes word count": the word that starts the most notes written within 3 hours before a low episode
pattern_note_lows() {
  { note_words "$1"; grep '^E|' <<<"$2" | awk -F'|' '$6 ~ /^[0-9]+$/ && $6 > 0 { print "E|" $6 }'; } |
    awk -F'|' '$1 == "N" { nn++; ne[nn] = $2; nwd[nn] = $3 }
               $1 == "E" { te++; for (i = 1; i <= nn; i++) if (ne[i] <= $2 && $2 - ne[i] <= 10800 && !((nwd[i], te) in sn)) { sn[nwd[i], te] = 1; cnt[nwd[i]]++ } }
               END { for (w in cnt) if (cnt[w] > m || (cnt[w] == m && w < bw)) { m = cnt[w]; bw = w } print te + 0, (m > 0 ? bw : "-"), m + 0 }'
}
# pattern_note_rise NOTES OUT: "notes word rise": the word whose notes (at least 3) were followed by the biggest mean rise (the highest reading within
# 3 hours minus the reading at the note, in mg/dL)
pattern_note_rise() {
  { note_words "$1" | awk -F'|' '{ print "W|" $4 "|" $3 }'; grep '^T|' <<<"$2" | awk -F'|' '{ print "T|" $2 "|" $3 "|" $4 }'; } |
    awk -F'|' '$1 == "W" { wd[$2] = $3 }
               $1 == "T" && $3 ~ /^[0-9.]+$/ && $4 ~ /^[0-9.]+$/ && ($2 in wd) { c[wd[$2]]++; r[wd[$2]] += $4 - $3 }
               END { for (w in c) if (c[w] >= 3 && r[w] / c[w] > m) { m = r[w] / c[w]; bw = w; bc = c[w] } printf "%d %s %d\n", bc + 0, (bc > 0 ? bw : "-"), m + 0.5 }'
}

