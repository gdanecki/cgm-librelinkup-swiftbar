# --- Report ---
# Report: the period, the metadata for the footer, the clean-up and the browser for the PDF.

# report_head TITLE: the start of a page of the reports: the document type, the style sheet (light, dark or both, as REPORT_THEME says) and the heading.
report_head() {
  local cs="light dark"; [ "$REPORT_THEME" = light ] && cs=light; [ "$REPORT_THEME" = dark ] && cs=dark
  echo "<!DOCTYPE html><html data-theme=\"$REPORT_THEME\"><head><meta charset=\"utf-8\"><meta name=\"color-scheme\" content=\"$cs\">"
  echo "<title>$(html_esc "$1")</title>"
  echo "<style>"; report_css; echo "</style></head><body>"
  echo "<h1>$(html_esc "$1")</h1>"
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
