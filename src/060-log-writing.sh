# Default: $BASE/log (outside the plugin folder).
# init_log_dir: LOG_DIR is empty while logging is off, otherwise the configured folder or the default.
init_log_dir() {
  (( LOG_ENABLED )) || LOG_DIR=""
  [ -z "$LOG_DIR" ] && (( LOG_ENABLED )) && LOG_DIR="$BASE/log"
  return 0
}
init_log_dir

# Appends a reading to dd-mm-yyyy.log (CSV, one file per day): date, time (local time of the measurement),
# value in mg/dL, the trend code (the API's TrendArrow: 1 = falling fast ... 3 = steady ... 5 = rising fast;
# empty when unknown, e.g. for points filled in from the server history) and the UTC epoch of the measurement.
# The local date and time are for humans; the epoch identifies the reading unambiguously, which matters when the
# clocks go back (the same local hour happens twice) or the time zone changes. The same reading is never written
# twice (the epoch of the last write is remembered). The time fields (d_iso, t_hm, d_file) are set by the main
# flow with a single `date` call.
LOG_STATE="$CACHE_DIR/logged"
LOG_HEADER="date,time,value_mg_dl,trend,epoch"
# log_prepare FILE: makes sure FILE starts with the current header. A file from before the trend column (header
# "date,time,value_mg_dl") or from before the epoch column (".../trend") is upgraded once; the old rows get empty
# fields, and every consumer falls back to date and time for rows without an epoch.
log_prepare() {
  local first="" pad=""
  if [ -s "$1" ]; then
    read -r first < "$1"
    case $first in
      "date,time,value_mg_dl")       pad=",," ;;
      "date,time,value_mg_dl,trend") pad="," ;;
    esac
    if [ -n "$pad" ]; then
      if awk -v h="$LOG_HEADER" -v pad="$pad" 'NR == 1 { print h; next } { print $0 pad }' "$1" > "$1.tmp.$$" 2>/dev/null; then
        mv "$1.tmp.$$" "$1" 2>/dev/null || rm -f "$1.tmp.$$"
      else rm -f "$1.tmp.$$"; fi
    fi
  else
    echo "$LOG_HEADER" > "$1"
  fi
}
log_reading() {
  local epoch=$1 value=$2 file="$LOG_DIR/$d_file.log" prev="" tcode=""
  [ -n "$LOG_DIR" ] && [ -n "$d_file" ] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  [ "$prev" = "$epoch" ] && return 0
  ensure_dir "$LOG_DIR" || return 0
  # Parallel runs (a manual refresh landing on the scheduled one) all see the same "not logged yet" state, so
  # the claim on a reading is an atomic file creation: the run that creates cache/logged.<epoch> writes the
  # row, the others skip it. (noclobber makes `>` fail when the file exists; no external process is needed.)
  ( set -C; : > "$CACHE_DIR/logged.$epoch" ) 2>/dev/null || return 0
  [[ $prev =~ ^[0-9]+$ ]] && rm -f "$CACHE_DIR/logged.$prev"    # claims of older readings are not needed any more
  (( trend >= 1 && trend <= 5 )) && tcode=$trend
  {
    log_prepare "$file"
    echo "$d_iso,$t_hm,$value,$tcode,$epoch" >> "$file" && echo "$epoch" > "$LOG_STATE"
  } 2>/dev/null
  return 0
}

