#!/bin/bash
# The repository itself: syntax, versions, translations, documentation and a few pure functions.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SCRIPT="$ROOT/cgm-librelinkup-swiftbar.1m.sh"

test_all_scripts_parse_under_bash_3_2() {
  local f
  for f in "$SCRIPT" "$ROOT/install.sh" "$ROOT/tools/build.sh" "$ROOT/tests/run.sh" "$ROOT"/tests/t_*.sh "$ROOT/tests/lib.sh" "$ROOT"/tests/fakes/*; do
    case $(head -1 "$f") in "#!/bin/bash"*) ;; "#!/bin/sh"*) continue ;; *) continue ;; esac
    if /bin/bash -n "$f" 2>"$SB/err"; then ok "bash -n ${f#$ROOT/}"; else fail "bash -n ${f#$ROOT/}" "$(cat "$SB/err")"; fi
  done
  assert_eq "$(/bin/bash -c 'echo ${BASH_VERSINFO[0]}')" "3" "the tests run under bash 3.x (the macOS /bin/bash SwiftBar uses)"
}

test_scripts_are_executable() {
  local f
  for f in cgm-librelinkup-swiftbar.1m.sh install.sh tools/build.sh tests/run.sh; do
    if [ -x "$ROOT/$f" ]; then ok "$f is executable"; else fail "$f is not executable"; fi
  done
}

test_versions_agree() {
  local hdr var log
  hdr=$(sed -n 's/^# <xbar.version>v\(.*\)<\/xbar.version>/\1/p' "$SCRIPT")
  var=$(sed -n 's/^VERSION="\([^"]*\)".*/\1/p' "$SCRIPT")
  log=$(sed -n 's/^## \[\([0-9][0-9.]*\)\].*/\1/p' "$ROOT/CHANGELOG.md" | head -1)
  assert_eq "$var" "$hdr" "VERSION equals xbar.version ($hdr)"
  assert_eq "$log" "$hdr" "the newest CHANGELOG section equals it too"
  assert_contains "$(cat "$ROOT/CHANGELOG.md")" "[$hdr]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/" "that section has a compare link"
  assert_contains "$(cat "$ROOT/CHANGELOG.md")" "[Unreleased]: https://github.com/gdanecki/cgm-librelinkup-swiftbar/compare/v$hdr...HEAD" "Unreleased compares from it"
  assert_contains "$(cat "$ROOT/docs/menu.md")" "(v$hdr)" "the sample menu in the docs shows this version"
}

test_translations_are_complete() {
  local en f l
  en=$(grep -o '^T_[A-Z0-9_]*' "$ROOT/i18n/en.lang" | sort)
  for f in "$ROOT"/i18n/*.lang; do
    l=${f##*/}; [ "$l" = en.lang ] && continue
    assert_eq "$(grep -o '^T_[A-Z0-9_]*' "$f" | sort)" "$en" "en.lang and $l define the same keys ($(printf '%s\n' "$en" | wc -l | tr -d ' '))"
  done
  local used undefined unused k
  used=$(grep -oE '\$\{?T_[A-Z0-9_]+' "$SCRIPT" | tr -d '${' | sort -u)
  undefined=""; for k in $used; do printf '%s\n' "$en" | grep -qx "$k" || undefined="$undefined $k"; done
  assert_eq "$undefined" "" "every T_ key the script uses is defined"
  unused=""; for k in $en; do printf '%s\n' "$used" | grep -qx "$k" || unused="$unused $k"; done
  assert_eq "$unused" "" "every defined key is used somewhere (no dead texts)"
  assert_eq "$(grep -c '[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]' "$ROOT/i18n/en.lang")" "0" "en.lang has no Polish characters"
}

test_the_script_is_built_from_src() {
  "$ROOT/tools/build.sh" --check >"$SB/out" 2>&1; assert_eq "$?" "0" "the plugin script is what src/ and i18n/en.lang give: $(head -1 "$SB/out") (run tools/build.sh after editing them)"
  assert_eq "$(ls "$ROOT"/src/[0-9][0-9][0-9]-*.sh | wc -l | tr -d ' ')" "$(ls "$ROOT"/src/*.sh | wc -l | tr -d ' ')" "every file in src/ is a numbered piece (NNN-name.sh), so none is left out of the build"
  local p n=0
  for p in "$ROOT"/src/*.sh; do [ -s "$p" ] && n=$((n + 1)); done
  assert_eq "$n" "$(ls "$ROOT"/src/*.sh | wc -l | tr -d ' ')" "and none is empty"
  assert_eq "$(grep -c '^# BEGIN EMBEDDED en.lang' "$ROOT"/src/*.sh | awk -F: '{ s += $2 } END { print s }')" "1" "the English texts have their one place in src/"
  assert_contains "$(sed -n 1,20p "$SCRIPT")" "This file is BUILT" "the built script says it is built"
}

test_script_comments_are_english() {
  assert_eq "$(grep -c '[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]' "$SCRIPT")" "0" "no Polish characters in the plugin script"
  assert_eq "$(grep -c '[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]' "$ROOT/install.sh")" "0" "…nor in install.sh"
}

test_no_personal_data_in_the_repository() {
  local hits; hits=$(cd "$ROOT" && grep -rIl 'danecki\.pl' . --exclude-dir=.git --exclude-dir=.github 2>/dev/null | grep -v '^./CHANGELOG.md$' || true)
  assert_eq "$hits" "" "the maintainer's address is not in any file"
}

test_translations_have_the_same_placeholders() {
  local k a b bad f l
  for f in "$ROOT"/i18n/*.lang; do
    l=${f##*/}; [ "$l" = en.lang ] && continue
    bad=""
    while IFS= read -r k; do
      a=$(grep -m1 "^$k=" "$ROOT/i18n/en.lang" | grep -o '{[a-z0-9]*}' | sort | tr '\n' ' ')
      b=$(grep -m1 "^$k=" "$f" | grep -o '{[a-z0-9]*}' | sort | tr '\n' ' ')
      [ "$a" = "$b" ] || bad="$bad $k"
    done < <(grep -o '^T_[A-Z0-9_]*' "$ROOT/i18n/en.lang")
    assert_eq "$bad" "" "every text has the same {placeholders} in English and in $l"
  done
}

test_translations_are_translated() {
  local k same dup f l
  # a text equal to the English one is a copy that was never translated, except these (names, numbers, words that are the same in the languages)
  local ok=" T_OFFLINE T_ALERT_MSG T_SPAN_M T_TOOL_NOTE_PRESET T_DR_H_SYSTEM T_DR_H_SWIFTBAR T_DR_H_PLUGIN T_DR_H_SERVER T_DR_H_LOGS T_INFO T_LANG_NAME T_REP_WD_SHORT T_TOOL_TRAINING T_GMI_TITLE T_SPAN_DH T_SPAN_HM T_SETUP_NO T_DR_SCRIPT "
  for f in "$ROOT"/i18n/*.lang; do
    l=${f##*/}; [ "$l" = en.lang ] && continue
    same=""
    while IFS= read -r k; do
      [[ $ok == *" $k "* ]] && continue
      [ "$(grep -m1 "^$k=" "$ROOT/i18n/en.lang")" = "$(grep -m1 "^$k=" "$f")" ] && same="$same $k"
    done < <(grep -o '^T_[A-Z0-9_]*' "$f")
    assert_eq "$same" "" "no text of $l is a copy of the English one"
    # two entries of the menu with one name are two things that cannot be told apart: the English names differ, so the other ones must too
    dup=$(grep -E '^T_(TOOL_[A-Z0-9_]+|NOTES|ALERTS|REPORTS|TOOLS|INFO|START_[A-Z_]+|SOUND_[A-Z]+)=' "$f" | cut -d= -f2- | sort | uniq -d | tr '\n' ' ')
    assert_eq "$dup" "" "no two entries of the $l menu have the same name"
    assert_match "$(grep -m1 '^T_LANG_NAME=' "$f")" '^T_LANG_NAME="[^"|]+"$' "$l names its language (T_LANG_NAME), for the list in Settings"
    assert_eq "$(grep -c '|' "$f")" "0" "$l has no | in any text (it would start the parameters of a menu line)"
  done
}

test_every_menu_entry_is_in_the_menu_doc() {
  local k v missing=""
  while IFS='=' read -r k v; do
    v=${v#\"}; v=${v%\"}
    [[ $v == *"{"* ]] && continue                     # an entry with a number in it (Last {n} days, ...): its text is not fixed
    grep -qF -- "$v" "$ROOT/docs/menu.md" || missing="$missing [$k: $v]"
  done < <(grep -E '^T_(TOOL_[A-Z0-9_]+|NOTES|ALERTS|REPORTS|TOOLS|INFO|START_[A-Z_]+|SOUND_[A-Z]+)=' "$ROOT/i18n/en.lang")
  assert_eq "$missing" "" "every entry of the menu is named in docs/menu.md (a new one needs a line there)"
}

test_every_setting_is_documented() {
  local keys k missing_doc="" missing_ex=""
  keys=$(awk "/^SETTINGS_TABLE='/{t=1; next} t&&/^'/{exit} t&&NF{print \$2}" "$SCRIPT")
  assert_match "$(printf '%s\n' $keys | wc -l | tr -d ' ')" '^[3-9][0-9]$' "the list of settings was found in the script (not an empty list that checks nothing)"
  for k in $keys; do
    grep -q "\`$k\`" "$ROOT/docs/configuration.md" || missing_doc="$missing_doc $k"
    grep -q "$k" "$ROOT/config.example" || missing_ex="$missing_ex $k"
  done
  assert_eq "$missing_doc" "" "docs/configuration.md mentions every setting"
  assert_eq "$missing_ex" "" "config.example has every setting"
}

test_the_example_config_is_valid() {
  cp "$ROOT/config.example" "$SB/conf"
  # no LLU_EMAIL in the environment: the address must come from the file
  local out; out=$(plug_script "$SB/plugin.sh" LLU_CONFIG="$SB/conf" ACCOUNT_TARGETS=0)
  assert_not_contains "$out" "Configuration warnings" "config.example produces no warnings"
  assert_eq "$(first_line "$out")" "120 →" "and works (the e-mail comes from the file)"
}

test_documentation_links_resolve() {
  have_python || { skip "documentation links (python3 not available)"; return; }
  local res; res=$(cd "$ROOT" && python3 - <<'PY'
import re, os
bad = []
for f in ['README.md', 'CHANGELOG.md'] + ['docs/' + x for x in sorted(os.listdir('docs')) if x.endswith('.md')]:
    s = open(f).read(); base = os.path.dirname(f)
    for m in re.finditer(r'\]\(([^)#\s]*)(#[^)]*)?\)', s):
        t, anc = m.group(1), (m.group(2) or '')[1:]
        if t.startswith(('http', 'mailto')):
            continue
        p = os.path.normpath(os.path.join(base, t)) if t else f
        if not os.path.exists(p):
            bad.append(f + ' -> ' + t); continue
        if anc and p.endswith('.md'):
            heads = [re.sub(r'[^a-z0-9 -]', '', h.lower()).replace(' ', '-') for h in re.findall(r'^#+ (.+)$', open(p).read(), re.M)]
            if anc not in heads:
                bad.append(f + ' -> ' + t + '#' + anc)
print('\n'.join(bad))
PY
)
  local rc=$?
  assert_eq "$rc" "0" "the link checker itself ran without crashing (a crash used to look like 'no broken links')"
  assert_eq "$res" "" "every relative link and anchor in README, CHANGELOG and docs/ exists"
}

# parse_fts (the FactoryTimestamp parser) is compared with `date` for many instants, including leap days and noon/midnight.
test_timestamp_parser_matches_date() {
  sed -n '/^parse_fts() {/,/^}/p' "$SCRIPT" > "$SB/pf.sh"
  . "$SB/pf.sh"
  local bad=0 n=0 ep off e f f2
  for ep in 0 951782400 951868800 1000000000 1078012800 1709210400 1709251199 1735689599 1767225600 1797408733 2000000000 4102444799 1583020800; do
    for off in 0 1 3601 43200 43201 86399; do
      e=$(( ep + off )); f=$(LC_ALL=C date -u -r $e '+%m/%d/%Y %I:%M:%S %p'); f2=$(printf '%s' "$f" | sed 's#^0##; s# 0# #')
      for t in "$f" "$f2"; do n=$(( n + 1 )); epoch=""; parse_fts "$t" && [ "$epoch" = "$e" ] || bad=$(( bad + 1 )); done
    done
  done
  assert_eq "$bad" "0" "$n timestamps parse to the same epoch as date -u"
  local x
  for x in "" garbage "13/01/2026 1:00:00 AM" "01/01/2026 13:00:00 PM" '$(touch /tmp/cgm-pwn9)' "1/1/2026 0:00:00 AM" "02/30/2026 10:00:00 AM x"; do
    epoch=""; parse_fts "$x" && bad=$(( bad + 1 ))
  done
  assert_eq "$bad" "0" "malformed timestamps are rejected"
  assert_no_file /tmp/cgm-pwn9 "and nothing in them is evaluated"
}

test_documentation_images_exist_and_are_not_huge() {
  local img n=0
  for img in "$ROOT"/docs/images/*.png; do
    n=$(( n + 1 ))
    [ -s "$img" ] || fail "empty image $img"
    local limit=600000; [ "$(basename "$img")" = report.png ] && limit=1200000          # the whole report on one picture
    assert_eq "$(( $(wc -c < "$img") < limit ? 1 : 0 ))" "1" "$(basename "$img") is under $(( limit / 1000 )) KB"
  done
  assert_eq "$(( n >= 2 ? 1 : 0 ))" "1" "the documentation images are in docs/images ($n found)"
}

# --- the file can be sourced: it defines everything and runs nothing --------------------------------------------------
# src_run SNIPPET: sources the (patched) plugin in a clean environment, then runs the snippet in the same shell.
src_run() {
  env -i HOME="$H" PATH="$SB/bin:$ORIG_PATH" SB="$SB" LLU_EMAIL=x@y.z LANG_CODE=en ACCOUNT_TARGETS=0 LOG_ENABLED=0 \
      LLU_CONFIG="$SB/no-such-config" /bin/bash -c '. "$1"; shift; eval "$1"' _ "$SB/plugin.sh" "$1"
}

test_sourcing_runs_no_refresh() {
  local out; out=$(src_run 'echo "main is $(type -t main)"')
  assert_eq "$out" "main is function" "sourcing prints nothing of its own and defines main"
  assert_no_file "$SB/curl.log" "no request was made"
  assert_no_file "$C/last" "and nothing was cached"
  assert_eq "$(env -i HOME="$H" PATH="$SB/bin:$ORIG_PATH" SB="$SB" LLU_EMAIL=x@y.z LANG_CODE=en LLU_CONFIG="$SB/no-such-config" /bin/bash "$SB/plugin.sh" | head -1)" "120 →" "run as a script it still does the whole refresh"
}

test_functions_can_be_called_one_by_one() {
  assert_eq "$(src_run 'fmt_into v 180; echo "$v"')" "180" "fmt_into in mg/dL"
  assert_eq "$(src_run 'GLUCOSE_UNIT=mmol; fmt_into v 180; echo "$v"')" "10.0" "fmt_into in mmol/L"
  assert_eq "$(src_run 'tr_ "{a} and {b}" a=1 b=two')" "1 and two" "tr_ substitutes placeholders"
  assert_eq "$(src_run 'ver_gt 4.16.1 4.16.0 && echo newer; ver_gt 4.2.0 4.16.0 || echo older')" "newer
older" "ver_gt compares versions numerically"
  assert_eq "$(src_run 'html_esc "<a & b>"')" "&lt;a &amp; b&gt;" "html_esc"
  assert_eq "$(src_run 'is_meal_note "Big LUNCH" && echo yes; is_meal_note "walk" || echo no')" "yes
no" "is_meal_note is case-insensitive"
  assert_eq "$(src_run 'fmt_span 93600')" "1 d 2 h" "fmt_span"
  assert_eq "$(src_run 'note_preset_ok "Meal" && echo ok; note_preset_ok "a|b" || echo bad')" "ok
bad" "note_preset_ok refuses a pipe"
}

test_state_files_are_read_and_written_by_two_helpers() {
  local d="$SB/state"; mkdir -p "$d"
  printf '1797000000 42 7\n' > "$d/ok"; printf '1797000000 abc 7\n' > "$d/bad"; printf '12 34 56 78\n' > "$d/long"; : > "$d/empty"
  assert_eq "$(src_run 'state_load "'"$d"'/ok" a b c; echo "$a|$b|$c"; state_load "'"$d"'/ok" a b c && echo ok')" "1797000000|42|7
ok" "state_load reads the numbers of one line into the variables"
  assert_eq "$(src_run 'state_load "'"$d"'/bad" a b c || echo "failed $a|$b|$c"')" "failed 0|0|0" "a word that is not a number: all of them are 0 and it fails"
  assert_eq "$(src_run 'state_load "'"$d"'/missing" a b || echo "failed $a|$b"')" "failed 0|0" "a missing file: the same"
  assert_eq "$(src_run 'state_load "'"$d"'/empty" a || echo "failed $a"')" "failed 0" "an empty file: the same"
  assert_eq "$(src_run 'state_load "'"$d"'/long" a b c || echo "failed $a|$b|$c"')" "failed 0|0|0" "more numbers than variables: the last one would hold the rest, so it fails"
  assert_eq "$(src_run 'f=1; v=2; ok=3; state_load "'"$d"'/ok" f v ok; echo "$f|$v|$ok"')" "1797000000|42|7" "the variables may be called f, v or ok: the helper's own names do not get in the way"
  assert_eq "$(src_run 'state_save "'"$d"'/new/dir/f" 5 6 7 && cat "'"$d"'/new/dir/f"')" "5 6 7" "state_save writes the values on one line and makes the folder"
  assert_eq "$(src_run 'state_save "'"$d"'/roundtrip" 9 8; state_load "'"$d"'/roundtrip" x y; echo "$x|$y"')" "9|8" "and state_load reads them back"
}

test_the_sample_report_is_self_contained_and_synthetic() {
  local h="$ROOT/docs/examples/report-7d.html" p="$ROOT/docs/examples/report-7d.pdf"
  assert_file "$h" "the sample report page"
  assert_file "$p" "and its PDF"
  assert_eq "$(head -c 5 "$p")" "%PDF-" "the PDF is a PDF"
  assert_eq "$(( $(wc -c < "$h") < 400000 && $(wc -c < "$p") < 900000 ))" "1" "neither is huge"
  assert_contains "$(cat "$h")" "<h2>Heat map" "the page has the new sections"
  assert_not_contains "$(sed -e 's#http://www.w3.org/2000/svg##g' -e 's#<a href="https://github.com/gdanecki/cgm-librelinkup-swiftbar">https://github.com/gdanecki/cgm-librelinkup-swiftbar</a>##' "$h")" "http" "it loads nothing from the internet (the only address is the link to the project in the footer)"
  assert_not_contains "$(cat "$h")" "<script src" "and loads no script"
  assert_not_contains "$(cat "$h")" "<link" "nor a style sheet or anything else"
  assert_eq "$(grep -c '<script>' "$h")" "1" "its one script is the few inline lines that light up a note and its text"
}

test_the_modes_return_a_status_instead_of_ending_the_script() {
  local d="$SB/modes"; mkdir -p "$d"
  assert_eq "$(src_run 'training_cmd abc 2>/dev/null; echo "back rc=$?"')" "back rc=1" "a mode that fails hands its status to its caller (the caller decides to exit)"
  assert_eq "$(src_run 'snooze_cmd 5 2>/dev/null; echo "back rc=$?"')" "back rc=0" "and one that works too"
  assert_eq "$(src_run 'snooze_cmd off; echo "back rc=$?"')" "back rc=0" "(off)"
  assert_eq "$(src_run 'toggle_cmd NOPE 2>/dev/null; echo "back rc=$?"')" "back rc=1" "toggle_cmd"
  assert_eq "$(src_run 'note_cmd --undo 2>/dev/null; echo "back rc=$?"')" "back rc=1" "note_cmd (logging is off in this sandbox)"
  assert_eq "$(src_run 'generate_export abc 2>/dev/null; echo "back rc=$?"')" "back rc=1" "generate_export"
  assert_eq "$(src_run 'generate_report 7 2>/dev/null; echo "back rc=$?"')" "back rc=1" "generate_report (no log)"
  assert_eq "$(src_run 'pdf_cmd 7 2>/dev/null; echo "back rc=$?"')" "back rc=1" "pdf_cmd (no log)"
  assert_eq "$(src_run 'printf "%s" "$(note_clean " a, b ")"; note_add 1 "" || echo " no"')" "a; b no" "note_clean and note_add"
  assert_eq "$(src_run 'dispatch_mode --nothing; echo "went on rc=$?"')" "went on rc=0" "dispatch_mode goes on when there is no mode (the normal refresh)"
  assert_eq "$(src_run 'dispatch_mode --snooze off; echo "NOT REACHED"')" "" "and ends the script when a mode has run"
}

run_tests
finish
