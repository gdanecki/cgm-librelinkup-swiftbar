# --- first-run setup ---------------------------------------------------------------------------------------------
# `script --setup` (Tools -> Setup, and the first thing the "no e-mail" screen offers): asks, in a few dialogs, for the e-mail address, the server region,
# the unit, the language and whether to alert about high glucose, writes the answers to the config file (the other lines and comments of the file stay as they
# are) and, when the Keychain has no password yet, opens Terminal at the secure prompt of `security`. The password is never typed into a dialog or put in an
# argument: it is asked for by `security` itself. Nothing is written when a dialog is cancelled.
# ask_choice PROMPT DEFAULT ITEM...: the item chosen in a list dialog; fails when it is cancelled.
ask_choice() {
  local prompt=$1 def=$2; shift 2
  osascript -e 'on run argv' -e 'set r to choose from list (items 4 thru -1 of argv) with prompt (item 1 of argv) with title (item 3 of argv) default items {item 2 of argv} without multiple selections allowed' \
    -e 'if r is false then error number -128' -e 'return item 1 of r' -e 'end run' "$prompt" "$def" "$T_SETUP_TITLE" "$@" 2>/dev/null
}
# config_set KEY VALUE: sets KEY=VALUE in the config file: replaces the first line of that key, drops further ones, adds the line at the end when there was
# none; comments and the other keys stay. The file is written to a temporary file and moved into place.
config_set() {
  local key=$1 val=$2 line done=0 tmp="$CONF.tmp.$$"
  [[ $key =~ ^[A-Z_]+$ && $val =~ ^[A-Za-z0-9._@+%-]*$ ]] || return 1
  ensure_dir "${CONF%/*}" || return 1
  {
    if [ -r "$CONF" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        if [[ $line =~ ^[[:space:]]*${key}[[:space:]]*= ]]; then
          (( done )) || printf '%s=%s\n' "$key" "$val"
          done=1
        else printf '%s\n' "$line"; fi
      done < "$CONF"
    else printf '# LibreLinkUp plugin settings (written by the setup; see config.example in the repository for every setting)\n'; fi
    (( done )) || printf '%s=%s\n' "$key" "$val"
  } > "$tmp" 2>/dev/null
  if ! mv "$tmp" "$CONF" 2>/dev/null; then rm -f "$tmp"; return 1; fi
}
# `script --toggle KEY` (Tools -> Settings): flips a yes/no setting of the config file (only the ones listed here: MENUBAR_CHART, ALERT_STUCK_ON) and ends; the menu refreshes itself.
toggle_cmd() {
  case $1 in
    MENUBAR_CHART) config_set MENUBAR_CHART $(( 1 - MENUBAR_CHART )) || { echo "cannot write $CONF" >&2; exit 1; }; exit 0 ;;
    ALERT_STUCK_ON) config_set ALERT_STUCK_ON $(( 1 - ALERT_STUCK_ON )) || { echo "cannot write $CONF" >&2; exit 1; }; exit 0 ;;
  esac
  echo "usage: --toggle MENUBAR_CHART|ALERT_STUCK_ON" >&2; exit 1
}
setup_cmd() {
  local email region unit lang high yes langs l cur_lang="${LANG_CODE:-}" cur_unit="mg/dL" cur_high="$T_SETUP_NO" pwd_q
  [ "$GLUCOSE_UNIT" = mmol ] && cur_unit="mmol/L"
  (( ALERT_HIGH_ON )) && cur_high=$T_SETUP_YES
  email=$(note_dialog "$T_SETUP_EMAIL" "$T_SETUP_TITLE" "$EMAIL") || exit 0
  email=${email//[[:space:]]/}
  if ! [[ $email =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]]; then
    osascript -e 'on run argv' -e 'display alert (item 1 of argv) as warning' -e 'end run' "$T_SETUP_BADMAIL" >/dev/null 2>&1; echo "$T_SETUP_BADMAIL" >&2; exit 1
  fi
  region=$(ask_choice "$T_SETUP_REGION" "$REGION" eu eu2 de fr us ca au ap jp ae la) || exit 0
  [[ $region =~ ^(eu|eu2|de|fr|us|ca|au|ap|jp|ae|la)$ ]] || exit 1
  unit=$(ask_choice "$T_SETUP_UNIT" "$cur_unit" "mg/dL" "mmol/L") || exit 0
  langs=("$T_SETUP_AUTO")
  if [ -n "$I18N_DIR" ]; then for l in "$I18N_DIR"/*.lang; do l=${l##*/}; l=${l%.lang}; [[ $l =~ ^[a-z]{2,3}$ ]] && langs+=("$l"); done; fi
  lang=$(ask_choice "$T_SETUP_LANG" "${cur_lang:-$T_SETUP_AUTO}" "${langs[@]}") || exit 0
  [ "$lang" = "$T_SETUP_AUTO" ] && lang=""
  [[ $lang =~ ^[a-z]{0,3}$ ]] || exit 1
  high=$(ask_choice "$T_SETUP_HIGH" "$cur_high" "$T_SETUP_YES" "$T_SETUP_NO") || exit 0
  yes=0; [ "$high" = "$T_SETUP_YES" ] && yes=1
  if [ "$unit" = "mmol/L" ]; then unit=mmol; else unit=mgdl; fi
  if ! { config_set LLU_EMAIL "$email" && config_set LLU_REGION "$region" && config_set GLUCOSE_UNIT "$unit" \
         && config_set LANG_CODE "$lang" && config_set ALERT_HIGH_ON "$yes"; }; then echo "cannot write $CONF" >&2; exit 1; fi
  if ! security find-generic-password -s librelinkup -a "$email" >/dev/null 2>&1; then
    pwd_q=$(ask_choice "$(tr_ "$T_SETUP_PASSWORD" "e=$email")" "$T_SETUP_YES" "$T_SETUP_YES" "$T_SETUP_NO") || exit 0
    if [ "$pwd_q" = "$T_SETUP_YES" ]; then
      osascript -e 'on run argv' -e 'tell application "Terminal"' -e 'activate' -e 'do script (item 1 of argv)' -e 'end tell' -e 'end run' \
        "security add-generic-password -U -s librelinkup -a $email -w" >/dev/null 2>&1
    fi
  fi
  exit 0
}

