#!/bin/bash
# Every translation (i18n/*.lang) works in the menu, in an alert, in a report and in --doctor: texts come from the file, the presets of the Notes menu are recognised
# as a meal / insulin / exercise (the symbols), no raw key name leaks out, and Settings lists all of them.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# the words each language is expected to show: code, Settings, a Notes preset for a meal, for insulin, for exercise, the title of a low alert, the title of a report
LANGS=(
  "pl|Ustawienia|Posiłek|Insulina|Wysiłek|Niska glikemia|Raport glikemii"
  "de|Einstellungen|Mahlzeit|Insulin|Sport|Niedrige Glukose|Glukosebericht"
  "es|Ajustes|Comida|Insulina|Ejercicio|Glucosa baja|Informe de glucosa"
)
T0=$(( $(date +%s) - 7200 ))

test_the_menu_in_every_language() {
  local row code settings meal ins ex low rep out
  for row in "${LANGS[@]}"; do
    IFS='|' read -r code settings meal ins ex low rep <<<"$row"
    out=$(plug FK_NO_RENDER=1 LOG_ENABLED=1 LANG_CODE=$code)
    assert_contains "$out" "$settings | shell=/usr/bin/true" "$code: the Settings menu has its name"
    assert_contains "$out" "🍎 $meal" "$code: the preset '$meal' is a meal (the apple)"
    assert_contains "$out" "💉 $ins" "$code: '$ins' is insulin (the syringe)"
    assert_contains "$out" "💪 $ex" "$code: '$ex' is exercise (the arm)"
    assert_not_match "$out" '(^|[^A-Z_])T_[A-Z][A-Z0-9_]+' "$code: no raw key name in the menu"
    assert_not_contains "$out" "Settings | shell" "$code: and nothing of the English menu left"
  done
}

test_settings_lists_every_language() {
  local out
  out=$(plug FK_NO_RENDER=1 LANG_CODE=de)
  assert_contains "$out" "--Sprache: Deutsch | shell=/usr/bin/true" "the list is named in the language in use, with its name"
  assert_contains "$out" "----■ Deutsch | shell=$SB/plugin.sh param1=--set param2=LANG_CODE param3=de" "German, checked"
  assert_contains "$out" "----□ Español | shell=$SB/plugin.sh param1=--set param2=LANG_CODE param3=es" "Spanish"
  assert_contains "$out" "----□ Polski | shell=" "Polish"
  assert_contains "$out" "----□ English | shell=" "and English: four languages in all"
  assert_contains "$(plug FK_NO_RENDER=1 LANG_CODE=es)" "--Idioma: Español |" "Spanish names the list in Spanish"
}

test_an_alert_in_every_language() {
  local row code settings meal ins ex low rep
  for row in "${LANGS[@]}"; do
    IFS='|' read -r code settings meal ins ex low rep <<<"$row"
    rm -f "$SB/alerts.log" "$C"/alert.*
    plug NOW_FIX=$T0 FK_VAL=60 LANG_CODE=$code >/dev/null; settle
    assert_contains "$(cat "$SB/alerts.log" 2>/dev/null)" "alert $low | 60 mg/dL" "$code: the low alert has its title"
  done
}

test_a_report_in_every_language() {
  have_python || { skip "reports (python3 not available)"; return; }
  python3 "$ROOT/tests/oracle/gen_pattern.py" "$BASE/log" flat 5 >/dev/null 2>&1
  local row code settings meal ins ex low rep html
  for row in "${LANGS[@]}"; do
    IFS='|' read -r code settings meal ins ex low rep <<<"$row"
    html=$(plug LOG_ENABLED=1 LANG_CODE=$code -- --report 7 >/dev/null; cat "$BASE/report/report-7d.html")
    assert_contains "$html" "<h1>$rep" "$code: the report has its title"
    assert_not_match "$html" '(^|[^A-Z_])T_[A-Z][A-Z0-9_]+( |<)' "$code: no raw key name in the report"
    assert_not_contains "$html" "Glucose report" "$code: nothing of the English title left"
  done
}

test_doctor_in_every_language() {
  mkdir -p "$BASE/log"; echo "LLU_EMAIL=x@y.z" > "$SB/conf"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=de LLU_CONFIG="$SB/conf" -- --doctor 2>&1)" "Diagnose, " "German: the report is in German"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=es LLU_CONFIG="$SB/conf" -- --doctor 2>&1)" "diagnóstico, " "Spanish: the report is in Spanish"
  assert_contains "$(plug LOG_ENABLED=1 LANG_CODE=de LLU_CONFIG="$SB/conf" -- --doctor 2>&1)" "OK    " "and the status words stay as they are (OK, WARN, FAIL, INFO)"
}

run_tests
finish
