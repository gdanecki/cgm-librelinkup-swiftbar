# --- GMI (estimated HbA1c) -----------------------------------------------------------------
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
  local last=0 lock="$GMI_FILE.lock"
  [ -r "$GMI_FILE" ] && read -r last < "$GMI_FILE"
  [[ $last =~ ^[0-9]+$ ]] && (( NOW - last < 3600 )) && return 0
  ensure_dir "${GMI_FILE%/*}"
  if ! ( set -C; : > "$lock" ) 2>/dev/null; then
    [ -n "$(find "$lock" -mmin +5 2>/dev/null)" ] && rm -f "$lock"       # a job that died: forget its lock
    return 0
  fi
  ( gmi_compute; rm -f "$lock" ) </dev/null >/dev/null 2>&1 &
  return 0
}

# print_gmi: the GMI submenu for 14/30/90-day windows; the header shows the first reliable value.
print_gmi() {
  local d n line mean g cov best_g="" best_d="" rows="" disp
  (( GMI_ENABLED )) && [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 0
  gmi_refresh
  [ -r "$GMI_FILE" ] || { echo "$T_GMI_CALC | $NOOP"; return 0; }
  for d in 14 30 90; do printf -v "gm_$d" %s ""; printf -v "gg_$d" %s ""; printf -v "gc_$d" %s 0; done
  { read -r line   # first line: computation time
    while IFS='|' read -r d mean g cov; do
      [[ $d =~ ^(14|30|90)$ && $mean =~ ^[0-9]{1,4}$ && $g =~ ^[0-9]{1,2}\.[0-9]$ && $cov =~ ^[0-9]{1,3}$ ]] || continue
      printf -v "gm_$d" %s "$mean"; printf -v "gg_$d" %s "$g"; printf -v "gc_$d" %s "$cov"
    done; } < "$GMI_FILE"
  for d in 14 30 90; do
    n=gg_$d; g=${!n}; n=gc_$d; cov=${!n}; n=gm_$d; mean=${!n}   # indirect reference, no eval
    if [ -n "$g" ] && (( cov >= GMI_MIN_COVERAGE )); then
      [ -n "$best_g" ] || { best_g=$g; best_d=$d; }
      fmt_into disp "$mean"
      rows="$rows--$(tr_ "$T_GMI_ROW" "d=$d" "g=$g" "m=$disp" "u=$UNIT_TXT" "c=$cov") | $NOOP"$'\n'
    else
      rows="$rows--$(tr_ "$T_GMI_LOW" "d=$d" "c=$cov") | $NOOP"$'\n'
    fi
  done
  if [ -n "$best_g" ]; then echo "$(tr_ "$T_GMI_TITLE" "g=$best_g" "d=$best_d") | $NOOP"
  else echo "$T_GMI_NONE | $NOOP"; fi
  printf '%s' "$rows"
  # The last row opens the ADA page about A1C in the browser (what it is and how to interpret it).
  echo "--$T_GMI_NOTE | href=https://diabetes.org/about-diabetes/a1c"
}

