#!/bin/bash
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <xbar.title>Continuous Glucose Monitoring</xbar.title>
# <xbar.version>v1.26.0</xbar.version>
# <xbar.codename>Jonathan Archer</xbar.codename>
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
VERSION="1.26.0"          # keep in sync with xbar.version above and the top section of CHANGELOG.md
SELF="${BASH_SOURCE[0]}"  # path SwiftBar used to start us (needed for the report menu action)
umask 077                 # every file we create is private (token, cache, log)
NOW=$(date +%s)

# ensure_dir DIR: creates the directory only when it is missing (no process is spawned in the common case).
ensure_dir() { [ -d "$1" ] || mkdir -p "$1" 2>/dev/null; }

