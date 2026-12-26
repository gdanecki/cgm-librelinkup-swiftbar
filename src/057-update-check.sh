# --- Data ---
# Update check: with UPDATE_CHECK_ON (off by default) the plugin asks GitHub once a day which release is the newest, so the menu can say that there is one. The only request
# is a plain GET of the public release page of the project: no e-mail address, no token, nothing about you.

UPDATE_URL="https://api.github.com/repos/gdanecki/cgm-librelinkup-swiftbar/releases/latest"
UPDATE_FILE="$CACHE_DIR/update"            # the newest version that was seen, e.g. 1.38.0

# update_fetch: asks GitHub and, when the answer is a version number, writes it to cache/update (in the background, see auto_update_check).
update_fetch() {
  local body tag
  body=$(curl -sS --max-time 15 -A "cgm-librelinkup-swiftbar" -H "Accept: application/vnd.github+json" "$UPDATE_URL" 2>/dev/null) || return 1
  tag=$(jq -r '.tag_name // empty' <<<"$body" 2>/dev/null)
  tag=${tag#v}
  [[ $tag =~ $ver_re ]] || return 1
  ensure_dir "${UPDATE_FILE%/*}" || return 1
  if ! { printf '%s\n' "$tag" > "$UPDATE_FILE.tmp.$$" && mv "$UPDATE_FILE.tmp.$$" "$UPDATE_FILE"; } 2>/dev/null; then rm -f "$UPDATE_FILE.tmp.$$"; return 1; fi
}

# auto_update_check: once a day (cache/update.check holds the time), a background job asks; the refresh does not wait for the answer.
auto_update_check() {
  (( UPDATE_CHECK_ON )) || return 0
  local f="$CACHE_DIR/update.check" last=0
  state_load "$f" last
  (( NOW - last >= 86400 )) || return 0
  state_save "$f" "$NOW"
  ( update_fetch ) </dev/null >/dev/null 2>&1 &
  return 0
}

# update_newer: prints the newest version when it is newer than this one (nothing otherwise, and nothing while the check is off).
update_newer() {
  local v=""
  (( UPDATE_CHECK_ON )) && [ -r "$UPDATE_FILE" ] || return 0
  read -r v < "$UPDATE_FILE"
  [[ $v =~ $ver_re ]] && ver_gt "$v" "$VERSION" && printf '%s' "$v"
  return 0
}
