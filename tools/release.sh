#!/bin/bash
# Makes a release: the steps that were done by hand every time, in one place, stopping at the first thing that is wrong.
#   tools/release.sh VERSION [--codename "Name"] [--message "title of the commit"] [--skip-tests] [--skip-images] [--no-push]
# What it does, in this order:
#   1. checks: the branch is main, VERSION (x.y.z) is newer than the current one and has no tag yet, [Unreleased] in CHANGELOG.md is not empty
#   2. bumps the version in src/000-header.sh and docs/menu.md, turns [Unreleased] into the section of VERSION (with the codename, when one is given) and updates the compare links
#   3. builds the script (tools/build.sh), makes the sample report and the pictures again from synthetic data (tools/make-docs-images.sh; the real menu.png is kept; needs Chrome)
#   4. runs ShellCheck and the whole test suite; every test has to pass
#   5. commits (as you; no co-author line), tags vVERSION, pushes main with the tag and makes the GitHub release from the CHANGELOG section (gh)
# --skip-tests / --skip-images leave out step 4's tests / step 3's pictures (for a try-out); --no-push stops after the tag, so nothing leaves the machine.
# Pushing needs an SSH key the usual way; with a key agent that is not the default one: SSH_AUTH_SOCK=/path/to/agent.sock tools/release.sh 1.2.3
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2
REPO_URL="https://github.com/gdanecki/cgm-librelinkup-swiftbar"

die() { echo "release: $*" >&2; exit 1; }
step() { echo "== $*"; }

NEW="" CODENAME="" MESSAGE="" SKIP_TESTS=0 SKIP_IMAGES=0 NO_PUSH=0
while [ $# -gt 0 ]; do
  case $1 in
    --codename) CODENAME=${2:-}; shift 2 || die "--codename needs a name" ;;
    --message) MESSAGE=${2:-}; shift 2 || die "--message needs a text" ;;
    --skip-tests) SKIP_TESTS=1; shift ;;
    --skip-images) SKIP_IMAGES=1; shift ;;
    --no-push) NO_PUSH=1; shift ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $1" ;;
    *) [ -z "$NEW" ] || die "one version only"; NEW=$1; shift ;;
  esac
done
[[ $NEW =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: tools/release.sh VERSION (like 1.38.0) [options]; see --help"

# --- 1. checks
step "checks"
OLD=$(sed -n 's/^VERSION="\([0-9.]*\)".*/\1/p' src/000-header.sh | head -1)
[[ $OLD =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "cannot read the current version from src/000-header.sh"
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || die "not on the main branch"
[ "$(printf '%s\n%s\n' "$OLD" "$NEW" | sort -V | tail -1)" = "$NEW" ] && [ "$OLD" != "$NEW" ] || die "$NEW is not newer than $OLD"
git rev-parse -q --verify "refs/tags/v$NEW" >/dev/null && die "the tag v$NEW exists already"
UNRELEASED=$(awk '/^## \[Unreleased\]/{f=1; next} /^## \[/{f=0} f' CHANGELOG.md | grep -c '[^[:space:]]')
(( UNRELEASED > 0 )) || die "[Unreleased] in CHANGELOG.md is empty: there is nothing to release"
[ -n "$(git status --porcelain)" ] || die "nothing changed since the last commit"

# --- 2. the version
step "version $OLD -> $NEW"
TODAY=$(date +%Y-%m-%d)
OLD_RE=${OLD//./\\.}
sed -i '' "s#<xbar.version>v$OLD_RE<#<xbar.version>v$NEW<#; s#^VERSION=\"$OLD_RE\"#VERSION=\"$NEW\"#" src/000-header.sh
sed -i '' "s#(v$OLD_RE)#(v$NEW)#" docs/menu.md
if [ -n "$CODENAME" ]; then sed -i '' "s#<xbar.codename>.*</xbar.codename>#<xbar.codename>$CODENAME</xbar.codename>#" src/000-header.sh; fi
HEAD_LINE="## [$NEW] - $TODAY"; [ -n "$CODENAME" ] && HEAD_LINE="$HEAD_LINE - \"$CODENAME\""
LINKS_OLD="[Unreleased]: $REPO_URL/compare/v$OLD...HEAD"
grep -qF "$LINKS_OLD" CHANGELOG.md || die "CHANGELOG.md has no '$LINKS_OLD' line at the bottom"
HEAD_LINE="$HEAD_LINE" NEW="$NEW" OLD="$OLD" REPO_URL="$REPO_URL" python3 - <<'PY' || die "could not edit CHANGELOG.md"
import os
p = 'CHANGELOG.md'
s = open(p, encoding='utf-8').read()
new, old, repo = os.environ['NEW'], os.environ['OLD'], os.environ['REPO_URL']
s = s.replace('## [Unreleased]\n', '## [Unreleased]\n\n' + os.environ['HEAD_LINE'] + '\n', 1)
s = s.replace('[Unreleased]: %s/compare/v%s...HEAD\n' % (repo, old),
              '[Unreleased]: %s/compare/v%s...HEAD\n[%s]: %s/compare/v%s...v%s\n' % (repo, new, new, repo, old, new), 1)
open(p, 'w', encoding='utf-8').write(s)
PY

# --- 3. the script and the pictures
step "build"
tools/build.sh >/dev/null || die "tools/build.sh failed"
if (( SKIP_IMAGES )); then echo "(pictures skipped)"
else
  step "sample report and pictures (the real menu.png stays)"
  KEEP=$(mktemp "${TMPDIR:-/tmp}/menu-png.XXXXXX") || die "no temporary file"
  cp docs/images/menu.png "$KEEP"
  tools/make-docs-images.sh >/dev/null 2>&1; rc=$?
  cp "$KEEP" docs/images/menu.png; rm -f "$KEEP"
  (( rc == 0 )) || die "tools/make-docs-images.sh failed (Chrome? use --skip-images to leave the pictures)"
fi

# --- 4. ShellCheck and the tests
step "ShellCheck"
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -S style cgm-librelinkup-swiftbar.1m.sh install.sh tools/*.sh || die "ShellCheck found something in the plugin or the tools"
  shellcheck -S warning tests/*.sh || die "ShellCheck found something in the tests"
else echo "(shellcheck is not installed: skipped)"; fi
if (( SKIP_TESTS )); then echo "(tests skipped)"
else
  step "tests (a few minutes)"
  OUT=$(mktemp "${TMPDIR:-/tmp}/tests.XXXXXX") || die "no temporary file"
  tests/run.sh > "$OUT" 2>&1
  tail -n 3 "$OUT"
  grep -q '^passed: [0-9]*   failed: 0 ' "$OUT" || die "tests failed (the output is in $OUT)"
  rm -f "$OUT"
fi
tools/build.sh --check >/dev/null || die "the script is not what src/ and i18n/en.lang give"

# --- 5. commit, tag, push, release
step "commit and tag v$NEW"
[ -n "$MESSAGE" ] || MESSAGE="Release $NEW"
TITLE="Release $NEW"; [ -n "$CODENAME" ] && TITLE="$TITLE \"$CODENAME\""
git add -A
git commit -q -m "$TITLE: $MESSAGE" || die "git commit failed"
git tag -a "v$NEW" -m "v$NEW" || die "git tag failed"
if (( NO_PUSH )); then echo "done without pushing (--no-push): git push origin main --follow-tags, then gh release create v$NEW"; exit 0; fi
step "push"
git push origin main --follow-tags || die "git push failed; the commit and the tag are made, push again by hand (SSH_AUTH_SOCK?) and run gh release create v$NEW"
step "GitHub release"
NOTES=$(mktemp "${TMPDIR:-/tmp}/notes.XXXXXX") || die "no temporary file"
awk -v h="## [$NEW]" 'index($0, h) == 1 { f = 1; next } /^## \[/ { f = 0 } f' CHANGELOG.md > "$NOTES"
RTITLE="v$NEW"; [ -n "$CODENAME" ] && RTITLE="v$NEW \"$CODENAME\""
if command -v gh >/dev/null 2>&1; then
  gh release create "v$NEW" --verify-tag --title "$RTITLE" --notes-file "$NOTES" --latest || die "gh release create failed (the notes are in $NOTES)"
else echo "gh is not installed: make the release by hand; the notes are in $NOTES"; exit 0; fi
rm -f "$NOTES"
echo "released v$NEW"
