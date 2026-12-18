#!/bin/bash
# Installer / uninstaller for cgm-librelinkup-swiftbar.
#
#   ./install.sh [options]              install or upgrade
#   ./install.sh --uninstall [options]  remove the plugin (asks before deleting data)
#
# Options:
#   --plugin-dir DIR   SwiftBar plugin folder (default: read from SwiftBar's preferences, else ~/SwiftBar)
#   --symlink          link the script from this clone instead of copying it (then i18n/ is found in the clone)
#   --email ADDRESS    LibreLinkUp account e-mail to put into the config (asked for when omitted)
#   --no-password      do not offer to store the password in the Keychain
#   --purge            with --uninstall: delete the working directory and the Keychain item without asking
#   --yes              answer "yes" to questions (non-interactive use)
#   -h, --help         show this help
#
# What it does: copies the script into the plugin folder (executable), copies i18n/ to the working directory
# ~/.cgm-librelinkup-swiftbar (SwiftBar treats every file in its plugin folder as a plugin, so translations must
# live outside it), creates the config from config.example when there is none, and can store the password in the
# macOS Keychain. An existing config, cache and logs are never touched when installing or upgrading.

set -u

SCRIPT_NAME="cgm-librelinkup-swiftbar.1m.sh"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${CGM_HOME:-$HOME/.cgm-librelinkup-swiftbar}"
KEYCHAIN_SERVICE="librelinkup"
[[ $BASE == /* && $BASE != / && $BASE != "$HOME" ]] || { echo "error: unsafe working directory: $BASE" >&2; exit 1; }

plugin_dir=""; use_symlink=0; email=""; offer_password=1; purge=0; assume_yes=0; uninstall=0

die()  { echo "error: $*" >&2; exit 1; }
info() { echo "==> $*"; }
warn() { echo "warning: $*" >&2; }

usage() { sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# ask QUESTION [default y|n]: returns 0 for yes. Non-interactive runs use --yes or the default.
ask() {
  local q=$1 def=${2:-n} reply
  if (( assume_yes )); then return 0; fi
  if [ ! -t 0 ]; then [ "$def" = y ]; return; fi
  read -r -p "$q [$([ "$def" = y ] && echo Y/n || echo y/N)] " reply
  case ${reply:-$def} in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

while [ $# -gt 0 ]; do
  case $1 in
    --plugin-dir) [ $# -ge 2 ] || die "--plugin-dir needs a value"; plugin_dir=$2; shift ;;
    --symlink)    use_symlink=1 ;;
    --email)      [ $# -ge 2 ] || die "--email needs a value"; email=$2; shift ;;
    --no-password) offer_password=0 ;;
    --uninstall)  uninstall=1 ;;
    --purge)      purge=1 ;;
    --yes|-y)     assume_yes=1 ;;
    -h|--help)    usage; exit 0 ;;
    *) die "unknown option: $1 (try --help)" ;;
  esac
  shift
done

[ "$(uname -s)" = Darwin ] || die "this plugin needs macOS (Keychain, SwiftBar)"

# Resolve the plugin folder: option, then SwiftBar's own preference, then ~/SwiftBar.
if [ -z "$plugin_dir" ]; then
  plugin_dir=$(defaults read com.ameba.SwiftBar PluginDirectory 2>/dev/null || true)
  [ -n "$plugin_dir" ] || plugin_dir="$HOME/SwiftBar"
fi
# The path is used in messages and commands: refuse anything unusual.
[[ $plugin_dir =~ ^[A-Za-z0-9._/~+@\ -]+$ ]] || die "unsupported characters in plugin folder: $plugin_dir"
plugin_dir=${plugin_dir/#\~/$HOME}
target="$plugin_dir/$SCRIPT_NAME"

valid_email() { [[ $1 =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]]; }

# configured_email: the LLU_EMAIL currently in the config file (empty when missing).
configured_email() {
  [ -r "$BASE/config" ] || return 0
  sed -n 's/^[[:space:]]*LLU_EMAIL[[:space:]]*=[[:space:]]*//p' "$BASE/config" | head -n1 | tr -d '"'"'"
}

# ---------------------------------------------------------------------------------------------- uninstall
if (( uninstall )); then
  info "Uninstalling from $plugin_dir"
  if [ -e "$target" ] || [ -L "$target" ]; then rm -f "$target" && info "removed $target"
  else info "no plugin file at $target"; fi

  em=$(configured_email)
  if [ -d "$BASE" ]; then
    if (( purge )) || ask "Delete the working directory $BASE (config, token, logs)?" n; then
      # Remove only what the plugin creates, never the directory wholesale (CGM_HOME could point anywhere).
      rm -rf "$BASE/config" "$BASE/cache" "$BASE/log" "$BASE/i18n"; rmdir "$BASE" 2>/dev/null
      info "removed the plugin data from $BASE"
      if [ -n "$em" ] && valid_email "$em"; then
        if (( purge )) || ask "Delete the Keychain item for $em?" n; then
          if security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$em" >/dev/null 2>&1; then info "removed the Keychain item"
          else info "no Keychain item found for $em"; fi
        fi
      fi
    else
      info "kept $BASE"
    fi
  fi
  echo "Done. Choose 'Refresh All' in SwiftBar."
  exit 0
fi

# ------------------------------------------------------------------------------------------------ install
[ -f "$SRC_DIR/$SCRIPT_NAME" ] || die "$SCRIPT_NAME not found next to install.sh"
[ -d "$SRC_DIR/i18n" ] || die "i18n/ not found next to install.sh"
command -v jq >/dev/null 2>&1 || [ -x /opt/homebrew/bin/jq ] || [ -x /usr/local/bin/jq ] \
  || warn "jq is not installed; the plugin needs it (brew install jq)"
[ -d /Applications/SwiftBar.app ] || [ -d "$HOME/Applications/SwiftBar.app" ] \
  || warn "SwiftBar not found in /Applications (brew install --cask swiftbar)"

info "Plugin folder: $plugin_dir"
mkdir -p "$plugin_dir" || die "cannot create $plugin_dir"

if (( use_symlink )); then
  ln -sf "$SRC_DIR/$SCRIPT_NAME" "$target" || die "cannot link into $plugin_dir"
  chmod +x "$SRC_DIR/$SCRIPT_NAME"
  info "linked $target -> $SRC_DIR/$SCRIPT_NAME"
else
  [ -L "$target" ] && rm -f "$target"          # replace an old symlink with a real file
  cp "$SRC_DIR/$SCRIPT_NAME" "$target" || die "cannot copy the script"
  chmod +x "$target"
  info "installed $target"
fi

# Working directory: private, with translations. Upgrading replaces the translations only.
( umask 077; mkdir -p "$BASE" "$BASE/cache" "$BASE/log" ) || die "cannot create $BASE"
chmod 700 "$BASE"
if (( use_symlink )); then
  info "translations are read from the clone ($SRC_DIR/i18n)"
else
  rm -rf "$BASE/i18n" && cp -R "$SRC_DIR/i18n" "$BASE/i18n" && info "installed translations to $BASE/i18n"
fi

# Config: create from the template on first install, keep an existing one.
if [ ! -e "$BASE/config" ]; then
  if [ -z "$email" ] && [ -t 0 ] && (( ! assume_yes )); then
    read -r -p "LibreLinkUp account e-mail (leave empty to edit the config later): " email
  fi
  if [ -n "$email" ] && ! valid_email "$email"; then warn "'$email' does not look like an e-mail address; leaving it empty"; email=""; fi
  ( umask 077; cp "$SRC_DIR/config.example" "$BASE/config" ) || die "cannot create the config"
  # Put the e-mail in (or comment out the example value so the plugin shows its hint).
  if [ -n "$email" ]; then
    sed -i '' "s|^LLU_EMAIL=.*|LLU_EMAIL=$email|" "$BASE/config"
  else
    sed -i '' "s|^LLU_EMAIL=.*|LLU_EMAIL=|" "$BASE/config"
  fi
  chmod 600 "$BASE/config"
  info "created $BASE/config"
else
  info "kept the existing config ($BASE/config)"
  [ -z "$email" ] && email=$(configured_email)
fi

# Password: offer to store it in the Keychain (the prompt hides the typing, nothing lands in shell history).
if (( offer_password )) && [ -n "$email" ] && valid_email "$email"; then
  if security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$email" >/dev/null 2>&1; then
    info "a Keychain password for $email already exists"
  elif [ -t 0 ] && ask "Store the LibreLinkUp password for $email in the Keychain now?" y; then
    if security add-generic-password -s "$KEYCHAIN_SERVICE" -a "$email" -w; then info "password stored"
    else warn "could not store the password; do it later (see README)"; fi
  else
    echo "    Later: security add-generic-password -s $KEYCHAIN_SERVICE -a \"$email\" -w"
  fi
fi

echo
echo "Done. Choose 'Refresh All' in SwiftBar."
[ -n "$email" ] || echo "Set LLU_EMAIL in $BASE/config first."
