#!/bin/bash
# The daily summary: one notification in the evening, from the log of the day.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

ep_of() { date -j -f '%Y-%m-%d %H:%M:%S' "$1:00" +%s; }

# day_log: 100 readings of 2026-12-20: 80 in range, 10 at 60 mg/dL in one run, 10 at 200 (the readings of the runs themselves, 120, are logged too)
day_log() {
  local i v e0 f="$BASE/log/20-12-2026.log"
  mkdir -p "$BASE/log"; e0=$(ep_of '2026-12-20 08:00')
  echo "date,time,value_mg_dl,trend,epoch" > "$f"
  for (( i = 0; i < 100; i++ )); do
    v=120; (( i >= 30 && i < 40 )) && v=60; (( i >= 60 && i < 70 )) && v=200
    echo "2026-12-20,08:$(printf '%02d' $(( i % 60 ))),$v,3,$(( e0 + i * 60 ))" >> "$f"
  done
}
notes() { local n; settle; n=$(grep -c ' notification Daily summary' "$SB/alerts.log" 2>/dev/null); echo "${n:-0}"; }

test_the_summary() {
  day_log
  local ev; ev=$(ep_of '2026-12-20 21:30')
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 NOW_FIX=$ev >/dev/null
  assert_eq "$(notes)" "0" "off by default: no summary"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 NOW_FIX="$(ep_of '2026-12-20 20:30')" >/dev/null
  assert_eq "$(notes)" "0" "before 21:00: not yet"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 NOW_FIX=$ev >/dev/null
  assert_eq "$(notes)" "1" "from 21:00: the summary"
  assert_contains "$(settle; cat "$SB/alerts.log")" "Daily summary | In range 81%, lowest 60, highest 200 mg/dL, lows: 1" "the time in range, the extremes and the lows"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 NOW_FIX=$((ev + 60)) >/dev/null
  assert_eq "$(notes)" "1" "once a day"
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 DAILY_SUMMARY_HOUR=22 NOW_FIX="$(ep_of '2026-12-21 21:30')" >/dev/null
  assert_eq "$(notes)" "1" "DAILY_SUMMARY_HOUR moves it (21:30 is before 22:00)..."
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 NOW_FIX="$(ep_of '2026-12-21 21:30')" >/dev/null
  assert_eq "$(notes)" "1" "...and a day with just one reading gets none"
}

test_mmol_and_polish() {
  day_log
  plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 GLUCOSE_UNIT=mmol LANG_CODE=pl NOW_FIX="$(ep_of '2026-12-20 21:30')" >/dev/null
  assert_contains "$(settle; cat "$SB/alerts.log")" "Podsumowanie dnia | W zakresie 80%, najniższy 3.3, najwyższy 11.1 mmol/L, niskie: 1" "in the unit and the language"
}

test_the_switch_in_the_menu() {
  assert_contains "$(plug FK_NO_RENDER=1)" "----□ Daily summary | shell=$SB/plugin.sh param1=--toggle param2=DAILY_SUMMARY_ON" "an unchecked entry in Tools -> Settings"
  plug LLU_CONFIG="$SB/conf" -- --toggle DAILY_SUMMARY_ON; assert_contains "$(cat "$SB/conf")" "DAILY_SUMMARY_ON=1" "the toggle switches it on"
  assert_contains "$(plug LOG_ENABLED=1 LOG_BACKFILL_MIN=0 DAILY_SUMMARY_ON=1 DAILY_SUMMARY_HOUR=25)" "invalid value of DAILY_SUMMARY_HOUR" "an hour that does not exist is reported"
}

run_tests
finish
