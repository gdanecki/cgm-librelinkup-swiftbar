#!/bin/bash
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <xbar.title>Continuous Glucose Monitoring</xbar.title>
# <xbar.version>v1.36.1</xbar.version>
# <xbar.codename>Christopher Pike</xbar.codename>
# <xbar.author>Grzegorz Danecki</xbar.author>
# <xbar.author.github>gdanecki</xbar.author.github>
# <xbar.desc>CGM Level in the menu bar</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <xbar.abouturl>https://github.com/gdanecki/cgm-librelinkup-swiftbar</xbar.abouturl>

# shellcheck disable=SC2154
# (SC2154: many variables are assigned indirectly, through `printf -v` and `${!name}`, which shellcheck cannot follow)

# This file is BUILT: edit the pieces in src/ (and the English texts in i18n/en.lang), then run tools/build.sh and commit the result with them.

# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Grzegorz Danecki

# SwiftBar often runs plugins with a minimal PATH (so Homebrew's jq would not be found).
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# The script runs every minute, so it avoids needless processes (fork/exec): wherever possible it uses
# bash built-ins instead of dirname/sed/tail/cat/rm etc.
VERSION="1.36.1"          # keep in sync with xbar.version above and the top section of CHANGELOG.md
SELF="${BASH_SOURCE[0]}"  # path SwiftBar used to start us (needed for the report menu action)
umask 077                 # every file we create is private (token, cache, log)
NOW=$(date +%s)

# ensure_dir DIR: creates the directory only when it is missing (no process is spawned in the common case).
ensure_dir() { [ -d "$1" ] || mkdir -p "$1" 2>/dev/null; }

# The small state files of the cache (the time of the last alert, the snooze, the run of one and the same value, ...) hold numbers on one line.
# state_load FILE VAR...: reads them into the variables, in that order; the variables are all 0, and the status is 1, when the file is missing or anything in it
# is not a whole number (a damaged or a foreign file is never believed).
state_load() {
  local _sl_f=$1 _sl_v _sl_ok=1       # (names that a caller's variable can hardly have: the variables are set by name, in the caller's scope)
  shift
  for _sl_v in "$@"; do printf -v "$_sl_v" %s ""; done
  [ -r "$_sl_f" ] && read -r "$@" < "$_sl_f"
  for _sl_v in "$@"; do [[ ${!_sl_v} =~ ^[0-9]+$ ]] || _sl_ok=0; done
  (( _sl_ok )) && return 0
  for _sl_v in "$@"; do printf -v "$_sl_v" %s 0; done
  return 1
}
# state_save FILE VALUE...: writes the values on one line, separated by spaces (the folder is made if it is missing); the status is the one of the write.
state_save() {
  local _ss_f=$1
  shift
  ensure_dir "${_ss_f%/*}"
  echo "$*" > "$_ss_f" 2>/dev/null
}

# show_note TITLE MESSAGE: a system notification (the text goes in as an argument, never into the AppleScript code).
show_note() {
  osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' "$1" "$2" >/dev/null 2>&1
}
