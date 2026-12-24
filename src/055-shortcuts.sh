# --- Data ---
# Shortcuts: the fresh reading as a file for other programs and, when a name is given, as the input of a macOS Shortcut
# (which can log it in Apple Health, switch a light, speak it ...).

LATEST_FILE="$BASE/latest.json"

# export_latest: with SHORTCUT_ON, once for every fresh reading: writes latest.json (the value in mg/dL and in the user's unit, the trend, the time) and,
# when SHORTCUT_NAME is set, runs that Shortcut with the file as its input (`shortcuts run NAME --input-path FILE`) in the background, so the
# refresh does not wait for it. The name is validated when the settings are read (no leading dash, no control characters) and passed as one argument.
# cache/shortcut holds the last reading handed over; the Shortcut is run once more only for a newer one.
export_latest() {
  (( SHORTCUT_ON )) && [ -n "${epoch:-}" ] || return 0
  local last iso names tn
  state_load "$CACHE_DIR/shortcut" last
  (( epoch > last )) || return 0
  names=(unknown falling_fast falling stable rising rising_fast)
  tn=${names[trend]:-unknown}
  iso=$(date -r "$epoch" '+%Y-%m-%dT%H:%M:%S%z')
  ensure_dir "$BASE" || return 0
  if ! { printf '{"mg_dl":%d,"value":"%s","unit":"%s","trend":"%s","arrow":"%s","time":"%s","epoch":%d}\n' \
           "$val" "$vtxt" "$UNIT_TXT" "$tn" "$arrow" "$iso" "$epoch" > "$LATEST_FILE.tmp.$$" \
         && mv "$LATEST_FILE.tmp.$$" "$LATEST_FILE"; } 2>/dev/null; then
    rm -f "$LATEST_FILE.tmp.$$"; return 0
  fi
  state_save "$CACHE_DIR/shortcut" "$epoch"
  if [ -n "$SHORTCUT_NAME" ] && command -v shortcuts >/dev/null 2>&1; then
    ( shortcuts run "$SHORTCUT_NAME" --input-path "$LATEST_FILE" ) </dev/null >/dev/null 2>&1 &
  fi
  return 0
}
