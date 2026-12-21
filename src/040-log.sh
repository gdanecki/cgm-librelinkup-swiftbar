# --- Data ---
# Data: the log of the readings (one CSV per day) and the filling of gaps from the server history.

# Default: $BASE/log (outside the plugin folder).
# init_log_dir: LOG_DIR is empty while logging is off, otherwise the configured folder or the default.
init_log_dir() {
  (( LOG_ENABLED )) || LOG_DIR=""
  [ -z "$LOG_DIR" ] && (( LOG_ENABLED )) && LOG_DIR="$BASE/log"
  return 0
}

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

# backfill_log CUR: fills the log with points from the server history (graph, about 12 h every 15 min) when
# at least LOG_BACKFILL_MIN minutes have passed since the last write (e.g. the Mac was off). Without a last-write marker
# it does so only when the log directory has no files yet (first run).
# Points go to the daily files in time order. jq computes local time (strflocaltime).
bf_re='^([0-9]{9,11})\|([0-9]{4}-[0-9]{2}-[0-9]{2})\|([0-9]{2}:[0-9]{2})\|([0-9]{2}-[0-9]{2}-[0-9]{4})\|([0-9]{1,4})$'

backfill_log() {
  local cur=$1 prev="" line f
  [ -n "$LOG_DIR" ] && (( LOG_BACKFILL_MIN > 0 )) && [[ ${pid:-} =~ ^[A-Za-z0-9-]{8,64}$ ]] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  if [[ $prev =~ ^[0-9]+$ ]]; then
    (( cur - prev >= LOG_BACKFILL_MIN * 60 )) || return 0
  else
    prev=0
    compgen -G "$LOG_DIR/*.log" >/dev/null && return 0
  fi
  api_get "/llu/connections/$pid/graph" && [ "$HTTP_CODE" = 200 ] || return 0
  ensure_dir "$LOG_DIR" || return 0
  while IFS= read -r line; do
    [[ $line =~ $bf_re ]] || continue
    f="$LOG_DIR/${BASH_REMATCH[4]}.log"
    {
      log_prepare "$f"
      echo "${BASH_REMATCH[2]},${BASH_REMATCH[3]},${BASH_REMATCH[5]},,${BASH_REMATCH[1]}" >> "$f"
    } 2>/dev/null
  done < <(LC_ALL=C jq -r --argjson prev "$prev" --argjson cur "$cur" '
      [ .data.graphData[]? | select(.ValueInMgPerDl | type == "number")
        | (try (.FactoryTimestamp | strptime("%m/%d/%Y %I:%M:%S %p") | mktime) catch null) as $e
        | select($e != null and $e > $prev and $e < $cur - 30)
        | {e: $e, v: (.ValueInMgPerDl | floor)} ]
      | sort_by(.e)[]
      | [.e, (.e | strflocaltime("%Y-%m-%d")), (.e | strflocaltime("%H:%M")), (.e | strflocaltime("%d-%m-%Y")), .v]
      | join("|")' <<<"$HTTP_BODY" 2>/dev/null)
}
