#!/bin/bash
# tools/release.sh, tried on a throw-away copy of the working tree (nothing is pushed, no tests are run inside, no Chrome is needed).
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# repo: a copy of the working tree as a git repository on main with everything committed, and one line under [Unreleased]
repo() {
  R="$SB/repo"; rm -rf "$R"; mkdir -p "$R"
  ( cd "$ROOT" && git ls-files -co --exclude-standard | tar cf - -T - 2>/dev/null ) | tar xf - -C "$R"
  python3 - "$R/CHANGELOG.md" <<'PY'
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
i = s.index('## [Unreleased]\n') + len('## [Unreleased]\n')
j = s.index('\n## [', i)
s = s[:i] + '\n### Added\n- A line for the test.\n' + s[j:]
open(p, 'w', encoding='utf-8').write(s)
PY
  ( cd "$R" && export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t \
    && git init -q -b main && git add -A && git commit -q -m base )
  echo "a change that is not committed yet" > "$R/change.txt"
}
rel() { ( cd "$R" && export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t && tools/release.sh "$@" 2>&1 ); }

test_a_release_is_made_without_pushing() {
  have_python || { skip "release script (python3 not available)"; return; }
  repo
  local old out; old=$(sed -n 's/^VERSION="\([0-9.]*\)".*/\1/p' "$R/src/000-header.sh" | head -1)
  out=$(rel 99.1.0 --codename "Test Name" --message "a try" --skip-tests --skip-images --no-push); assert_eq "$?" "0" "it finishes"
  assert_contains "$out" "done without pushing" "and says that nothing was pushed"
  assert_contains "$(cd "$R" && git tag)" "v99.1.0" "the tag"
  assert_eq "$(cd "$R" && git log -1 --format=%s)" 'Release 99.1.0 "Test Name": a try' "the commit has the title, the codename and the message"
  assert_eq "$(cd "$R" && git log -1 --format=%b | grep -c .)" "0" "and no co-author line"
  assert_contains "$(grep xbar.version "$R/src/000-header.sh")" "v99.1.0" "the version in the header"
  assert_contains "$(grep '^VERSION=' "$R/src/000-header.sh")" '"99.1.0"' "and in VERSION"
  assert_contains "$(grep xbar.codename "$R/src/000-header.sh")" "Test Name" "the codename"
  assert_match "$(grep -c 'v99.1.0' "$R/cgm-librelinkup-swiftbar.1m.sh")" '^[1-9]' "the script was built (it has the new version)"
  assert_contains "$(grep 'About / documentation\|About / doc' "$R/docs/menu.md")" "(v99.1.0)" "the sample menu in the docs shows the new version"
  assert_contains "$(cd "$R" && sed -n '/^## \[99.1.0\]/p' CHANGELOG.md)" '- '"$(date +%Y-%m-%d)"' - "Test Name"' "the section of the version, with the date and the codename"
  assert_contains "$(grep '^\[99.1.0\]' "$R/CHANGELOG.md")" "compare/v$old...v99.1.0" "its compare link"
  assert_contains "$(grep '^\[Unreleased\]' "$R/CHANGELOG.md")" "compare/v99.1.0...HEAD" "and the link of Unreleased moves"
  assert_eq "$(cd "$R" && git status --porcelain | wc -l | tr -d ' ')" "0" "nothing is left uncommitted"
  assert_eq "$(cd "$R" && tools/build.sh --check >/dev/null 2>&1; echo $?)" "0" "the built script is the one that src/ gives"
  assert_not_contains "$(cat "$R/CHANGELOG.md")" "## [Unreleased]
## [99" "[Unreleased] is a heading of its own, followed by the new section"
}

test_it_refuses_what_is_wrong() {
  have_python || { skip "release script (python3 not available)"; return; }
  repo
  local old out; old=$(sed -n 's/^VERSION="\([0-9.]*\)".*/\1/p' "$R/src/000-header.sh" | head -1)
  out=$(rel 1.2 --skip-tests --skip-images --no-push); assert_eq "$?" "1" "a version that is not x.y.z..."
  assert_contains "$out" "usage: tools/release.sh VERSION" "...is refused, with the use"
  out=$(rel "$old" --skip-tests --skip-images --no-push); assert_contains "$out" "is not newer than $old" "the same version is refused"
  out=$(rel 0.0.1 --skip-tests --skip-images --no-push); assert_contains "$out" "is not newer than" "an older one too"
  ( cd "$R" && git tag v99.2.0 )
  out=$(rel 99.2.0 --skip-tests --skip-images --no-push); assert_contains "$out" "tag v99.2.0 exists already" "a tag that exists is refused"
  ( cd "$R" && git checkout -q -b other )
  out=$(rel 99.3.0 --skip-tests --skip-images --no-push); assert_contains "$out" "not on the main branch" "another branch is refused"
  ( cd "$R" && git checkout -q main && rm -f change.txt )
  out=$(rel 99.3.0 --skip-tests --skip-images --no-push); assert_contains "$out" "nothing changed since the last commit" "no change at all"
  echo again > "$R/change.txt"
  python3 - "$R/CHANGELOG.md" <<'PY'
import sys
p = sys.argv[1]; s = open(p, encoding='utf-8').read()
i = s.index('## [Unreleased]\n') + len('## [Unreleased]\n')
j = s.index('\n## [', i)
s = s[:i] + '\n' + s[j:]
open(p, 'w', encoding='utf-8').write(s)
PY
  out=$(rel 99.3.0 --skip-tests --skip-images --no-push); assert_contains "$out" "[Unreleased] in CHANGELOG.md is empty" "an empty [Unreleased] is refused"
  assert_not_contains "$(cd "$R" && git tag)" "v99.3.0" "and no tag was made by any of the refusals"
  out=$(rel --help); assert_contains "$out" "--skip-tests" "--help lists the options"
}

run_tests
finish
