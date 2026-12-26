#!/bin/bash
# install.sh: install, upgrade, symlink mode, uninstall and its safety checks (all inside the sandbox HOME).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

INSTALL="$ROOT/install.sh"
inst() { plug_script "$INSTALL" "$@" </dev/null 2>&1; }
P() { echo "$H/SwiftBar"; }

test_fresh_install() {
  rm -rf "$BASE"
  local out; out=$(inst --email me@example.com --yes --no-password)
  assert_contains "$out" "installed $(P)/cgm-librelinkup-swiftbar.1m.sh" "plugin copied to the default folder"
  assert_eq "$(stat -f %Lp "$(P)/cgm-librelinkup-swiftbar.1m.sh")" "755" "and made executable"
  assert_eq "$(stat -f %Lp "$BASE")" "700" "private working directory"
  assert_eq "$(stat -f %Lp "$BASE/config")" "600" "private config"
  assert_eq "$(grep '^LLU_EMAIL=' "$BASE/config")" "LLU_EMAIL=me@example.com" "e-mail written into the config"
  assert_eq "$(ls "$BASE/i18n" | tr '\n' ' ')" "de.lang en.lang es.lang pl.lang " "translations installed outside the plugin folder"
  assert_eq "$(ls "$(P)" | tr '\n' ' ')" "cgm-librelinkup-swiftbar.1m.sh " "only the plugin is in the plugin folder"
  assert_no_file "$SB/security.log" "the Keychain is not touched with --no-password"
}

test_upgrade_keeps_the_config() {
  rm -rf "$BASE"; inst --email me@example.com --yes --no-password >/dev/null
  echo "LLU_EMAIL=keep@me.com" > "$BASE/config"; touch "$BASE/i18n/stale.lang"; echo old > "$(P)/cgm-librelinkup-swiftbar.1m.sh"
  local out; out=$(inst --yes)
  assert_contains "$out" "kept the existing config" "says so"
  assert_eq "$(cat "$BASE/config")" "LLU_EMAIL=keep@me.com" "config untouched"
  assert_eq "$(head -1 "$(P)/cgm-librelinkup-swiftbar.1m.sh")" "#!/bin/bash" "script replaced"
  assert_no_file "$BASE/i18n/stale.lang" "translations replaced"
  assert_contains "$out" 'security add-generic-password -s librelinkup -a "keep@me.com" -w' "non-interactive: a hint for the Keychain, not a prompt"
  assert_not_contains "$(cat "$SB/security.log" 2>/dev/null)" "add-generic-password" "nothing was stored"
}

test_symlink_mode() {
  rm -rf "$BASE"
  inst --symlink --yes --no-password >/dev/null
  assert_eq "$(readlink "$(P)/cgm-librelinkup-swiftbar.1m.sh")" "$ROOT/cgm-librelinkup-swiftbar.1m.sh" "a link to the clone"
  assert_no_file "$BASE/i18n" "translations are read from the clone"
}

test_bad_input_is_refused() {
  rm -rf "$BASE"
  assert_contains "$(inst --email 'bad;rm -rf' --yes --no-password)" "does not look like an e-mail" "invalid e-mail"
  assert_eq "$(grep '^LLU_EMAIL=' "$BASE/config")" "LLU_EMAIL=" "…it is left empty"
  assert_contains "$(inst --plugin-dir '/tmp/x;touch /tmp/cgm-pwn6' --yes)" "unsupported characters" "unsafe plugin folder"
  assert_no_file /tmp/cgm-pwn6 "and nothing ran"
  assert_contains "$(inst CGM_HOME="$H" --yes)" "unsafe working directory" "CGM_HOME = HOME is refused"
  assert_contains "$(inst --bogus)" "unknown option" "unknown option"
}

test_uninstall_keeps_data_by_default() {
  rm -rf "$BASE"; inst --email me@example.com --yes --no-password >/dev/null
  local out; out=$(inst --uninstall)
  assert_no_file "$(P)/cgm-librelinkup-swiftbar.1m.sh" "plugin removed"
  assert_file "$BASE/config" "data kept without --purge (and without a terminal to ask)"
  assert_contains "$out" "kept $BASE" "says so"
}

test_purge_removes_only_what_the_plugin_owns() {
  rm -rf "$BASE"; inst --email me@example.com --yes --no-password >/dev/null
  touch "$H/keepme"
  inst --uninstall --purge >/dev/null
  assert_no_file "$BASE" "working directory removed"
  assert_file "$H/keepme" "other files untouched"
  assert_contains "$(cat "$SB/security.log")" "delete-generic-password -s librelinkup -a me@example.com" "the Keychain item is removed"
  mkdir -p "$SB/other/cache"; touch "$SB/other/important.txt" "$SB/other/config"
  inst CGM_HOME="$SB/other" --uninstall --purge >/dev/null
  assert_eq "$(ls "$SB/other")" "important.txt" "a CGM_HOME with foreign files only loses the plugin's own entries"
}

test_help() {
  assert_contains "$(inst --help)" "--uninstall" "usage text"
}

run_tests
finish
