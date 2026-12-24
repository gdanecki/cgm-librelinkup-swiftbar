# --- Report ---
# Report: the other outputs of a report (the PDF) and the CSV export.

# `script --pdf [PERIOD]` (Reports -> Save as PDF): makes the report (without opening it) and turns it into a PDF with a Chromium-based
# browser (PDF_BROWSER, or Chrome, Edge, Brave or Chromium from /Applications) running without a window; the print style of the report
# is light and compact. Without such a browser the report is opened and a notification explains how to print it to a PDF.
pdf_cmd() {
  local per=${1:-14} html out b="" prof pid i
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_REP_NOLOG" >&2; show_note "$T_REP_AUTO_TITLE" "$T_REP_NOLOG"; return 1; fi
  clean_report_tmp
  html=$( CGM_REPORT_NO_OPEN=1 generate_report "$per" ) || return 1
  html=${html##*$'\n'}
  [ -s "$html" ] || return 1
  if ! grep -q '<h2>' "$html" 2>/dev/null; then echo "$T_PDF_NODATA" >&2; show_note "$T_REP_AUTO_TITLE" "$T_PDF_NODATA"; return 1; fi    # the report says "no readings"
  find_pdf_browser; b=$PDF_BIN
  if [ -z "$b" ]; then open "$html" 2>/dev/null; show_note "$T_REP_AUTO_TITLE" "$T_PDF_NOBROWSER"; return 0; fi
  out="${html%.html}.pdf"; rm -f "$out"
  prof=$(mktemp -d "${TMPDIR:-/tmp}/cgmpdf.XXXXXX") || return 1
  "$b" --headless=new --disable-gpu --no-first-run --no-pdf-header-footer --user-data-dir="$prof" --print-to-pdf="$out" "file://$html" >/dev/null 2>&1 &
  pid=$!
  for (( i = 0; i < 120; i++ )); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  rm -rf "$prof"
  [ -s "$out" ] || { echo "the browser did not write $out" >&2; rm -f "$out"; open "$html" 2>/dev/null; return 1; }
  chmod 600 "$out" 2>/dev/null
  open -R "$out" 2>/dev/null
  show_note "$T_REP_AUTO_TITLE" "$T_PDF_DONE: ${out##*/}"
  echo "$out"
  return 0
}

# `script --export [DAYS|all]` (Tools -> Export CSV): writes the readings of the last DAYS days (default 30) or of
# all log files as one tidy CSV (sorted, duplicates dropped, always in mg/dL plus a mmol/L column when that is the
# display unit) to $BASE/export/ and reveals it in Finder.
generate_export() {
  local arg=${1:-30} days=0 t0="0000-00-00 00:00" dest f out
  local -a files=()
  case $arg in
    all) ;;
    *) [[ $arg =~ ^[0-9]{1,4}$ ]] && (( 10#$arg >= 1 && 10#$arg <= 3650 )) || arg=30
       days=$(( 10#$arg )); t0=$(date -r $(( NOW - days * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || return 1 ;;
  esac
  if [ -z "$LOG_DIR" ] || [ ! -d "$LOG_DIR" ]; then echo "$T_EXPORT_NOLOG" >&2; return 1; fi
  if (( days > 0 )); then
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -$(( days + 2 )) 2>/dev/null)
  else
    while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' 2>/dev/null)
  fi
  (( ${#files[@]} )) || { echo "no log files" >&2; return 1; }
  ensure_dir "$BASE/export" || return 1
  clean_report_tmp
  dest="$BASE/export/glucose-$([ "$days" -gt 0 ] && echo "${days}d" || echo all).csv"
  cat "${files[@]}" | sort -t, -k1,1 -k2,2 -k5,5n | awk -F, -v thr="$t0" -v thre="$(( days > 0 ? NOW - days * 86400 : 0 ))" -v mmol="$([ "$GLUCOSE_UNIT" = mmol ] && echo 1 || echo 0)" '
    BEGIN { print "date,time,glucose_mg_dl,trend,epoch" (mmol ? ",glucose_mmol_l" : "") }
    $1 == "date" { next }
    { key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0
      id = (ep ? "e" ep : "k" key); if (id == lastkey || (ep ? ep < thre : key < thr)) next; lastkey = id
      v = $3 + 0; if (v <= 0) next
      printf "%s,%s,%d,%s,%s%s\n", $1, $2, v, $4, (ep ? ep : ""), (mmol ? sprintf(",%.1f", v / 18.0182) : "") }' > "$dest.tmp.$$" 2>/dev/null
  if ! mv "$dest.tmp.$$" "$dest" 2>/dev/null; then rm -f "$dest.tmp.$$"; echo "cannot write $dest" >&2; return 1; fi
  echo "$dest"
  [ -n "${CGM_REPORT_NO_OPEN:-}" ] || open -R "$dest" 2>/dev/null
  return 0
}
