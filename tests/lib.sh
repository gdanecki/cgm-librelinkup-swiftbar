#!/bin/bash
# Test helpers: a hermetic sandbox around the plugin, fake external programs and small assertions.
#
# The plugin is run as a black box. For every test a throw-away HOME is created, the fakes from tests/fakes (curl,
# security, osascript, afplay, open, defaults) shadow the real programs, and a patched copy of the plugin is used:
# only two lines differ from the real script (the PATH export is dropped so the fakes stay first, and `NOW` can be
# fixed through NOW_FIX to simulate the clock). Everything runs under /bin/bash, i.e. bash 3.2 on macOS, like SwiftBar.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="${CGM_PLUGIN:-$ROOT/cgm-librelinkup-swiftbar.1m.sh}"
ORIG_PATH=$PATH
T_OK=0; T_FAIL=0; T_SKIP=0

# ------------------------------------------------------------------------------------------------ reporting
ok()   { T_OK=$(( T_OK + 1 )); printf '  ok   - %s\n' "$1"; }
fail() { T_FAIL=$(( T_FAIL + 1 )); printf '  FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/         /' | head -12; return 1; }
skip() { T_SKIP=$(( T_SKIP + 1 )); printf '  skip - %s\n' "$1"; }

assert_eq()           { if [ "$1" = "$2" ]; then ok "$3"; else fail "$3" "expected: $2
actual:   $1"; fi; }
assert_contains()     { if [[ $1 == *"$2"* ]]; then ok "$3"; else fail "$3" "expected to contain: $2
in: $(printf '%s' "$1" | head -c 600)"; fi; }
assert_not_contains() { if [[ $1 != *"$2"* ]]; then ok "$3"; else fail "$3" "must not contain: $2
in: $(printf '%s' "$1" | head -c 600)"; fi; }
assert_match()        { if [[ $1 =~ $2 ]]; then ok "$3"; else fail "$3" "expected to match: $2
in: $(printf '%s' "$1" | head -c 600)"; fi; }
assert_not_match()    { if [[ $1 =~ $2 ]]; then fail "$3" "must not match: $2
in: $(printf '%s' "$1" | head -c 600)"; else ok "$3"; fi; }
assert_file()         { if [ -e "$1" ]; then ok "$2"; else fail "$2" "missing file: $1"; fi; }
assert_no_file()      { if [ ! -e "$1" ]; then ok "$2"; else fail "$2" "unexpected file: $1"; fi; }
assert_line()         { local n; n=$(printf '%s\n' "$1" | sed -n "${2}p"); assert_eq "$n" "$3" "$4"; }   # assert_line TEXT N EXPECTED NAME

# ------------------------------------------------------------------------------------------------ sandbox
# sb_new: a fresh sandbox (HOME, fake programs, patched plugin, valid cached token).
sb_new() {
  SB=$(mktemp -d "${TMPDIR:-/tmp}/cgmtest.XXXXXX") || exit 2
  SB=$(cd "$SB" && pwd -P)
  H="$SB/home"; BASE="$H/.cgm-librelinkup-swiftbar"; C="$BASE/cache"
  mkdir -p "$C" "$SB/bin"
  cp -R "$ROOT/i18n" "$BASE/i18n"
  cp "$ROOT"/tests/fakes/* "$SB/bin/"; chmod +x "$SB"/bin/*
  sed -e 's#^export PATH=.*#:#' -e 's#^NOW=\$(date +%s)#NOW=${NOW_FIX:-$(date +%s)}#' "$PLUGIN" > "$SB/plugin.sh"
  if ! grep -q '^NOW=${NOW_FIX:-' "$SB/plugin.sh" || ! grep -q '^:$' "$SB/plugin.sh"; then echo "sandbox: the plugin patch did not apply" >&2; exit 2; fi
  chmod +x "$SB/plugin.sh"
  echo "tok.en-1 u" > "$C/token"
  echo 1 > "$C/started"          # the getting-started list is hidden (the tests that look at it remove this file)
}
sb_end() { [ -n "${SB:-}" ] && rm -rf "$SB"; SB=""; }

# plug [VAR=VALUE ...] [-- ARGS...]: runs the plugin with a clean environment (nothing leaks in from the
# developer's shell) and the usual test settings; the VAR=VALUE words override them and add FK_* knobs.
plug() {
  local -a envs=("HOME=$H" "PATH=$SB/bin:$ORIG_PATH" "SB=$SB" "LLU_EMAIL=x@y.z" "LANG_CODE=en" "ACCOUNT_TARGETS=0"
                "LOG_ENABLED=0" "STATS_ENABLED=0" "GMI_ENABLED=0" "CGM_REPORT_NO_OPEN=1" "LLU_CONFIG=$SB/no-such-config")
  [ -n "${TZ:-}" ] && envs+=("TZ=$TZ")        # a test run in another time zone (TZ=... tests/run.sh) makes the plugin live in it too
  local -a args=()
  while [ $# -gt 0 ]; do
    case $1 in
      --) shift; args=("$@"); break ;;
      *=*) envs+=("$1") ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  env -i "${envs[@]}" /bin/bash "$SB/plugin.sh" "${args[@]}"
}
# plug_script SCRIPT [VAR=VALUE ...]: the same for another script (e.g. install.sh) with the sandbox HOME.
plug_script() {
  local script=$1; shift
  local -a envs=("HOME=$H" "PATH=$SB/bin:$ORIG_PATH" "SB=$SB")
  local -a args=()
  while [ $# -gt 0 ]; do
    case $1 in --) shift; args=("$@"); break ;; *=*) envs+=("$1") ;; *) args+=("$1") ;; esac
    shift
  done
  env -i "${envs[@]}" /bin/bash "$script" "${args[@]}"
}
first_line() { printf '%s\n' "$1" | sed -n 1p; }
nlines() { [ -f "$1" ] && grep -c . "$1" | tr -d ' ' || echo 0; }
# settle: waits until the background jobs of the plugin are over (the alert windows are shown from background jobs, and a machine under load may start
# them late): a short pause, then as long as any of the fake programs of the sandbox is still running (at most 15 s), then a moment for the last write.
settle() {
  local i
  sleep 0.3
  for (( i = 0; i < 150; i++ )); do pgrep -f "$SB/bin/" >/dev/null 2>&1 || break; sleep 0.1; done
  sleep 0.2
}
alerts() { settle; nlines "$SB/alerts.log"; }

# wait_for FILE [SECONDS]: waits for a file written by a background job of the plugin (default 20 s).
wait_for() { local i; for (( i = 0; i < ${2:-20} * 10; i++ )); do [ -e "$1" ] && return 0; sleep 0.1; done; return 1; }

# Python is used only as an independent oracle for the statistics and the report; tests skip without it.
have_python() { command -v python3 >/dev/null 2>&1; }

# ------------------------------------------------------------------------------------------------ test files
# A test file defines functions named test_*; run_tests runs each one in the current shell inside a fresh sandbox
# CGM_TEST_SHARD=I/N runs only every N-th test (the runner splits the slowest files this way).
# (so a test may use `local` and subshells freely, but must not `exit`). finish prints the summary the runner parses.
run_tests() {
  local fn only=${CGM_TEST_ONLY:-} shard=${CGM_TEST_SHARD:-} n=0 want=0 of=1
  [[ $shard =~ ^[0-9]+/[1-9][0-9]*$ ]] && { want=${shard%/*}; of=${shard#*/}; }
  for fn in $(declare -F | awk '{print $3}' | grep '^test_'); do
    [ -n "$only" ] && [[ $fn != *$only* ]] && continue
    # CGM_TEST_SHARD=I/N (set by run.sh for files marked "# shards: N") runs every N-th test, starting with number I
    n=$((n + 1)); [ $((n % of)) -eq "$want" ] || continue
    printf '%s\n' "- ${fn#test_}"
    sb_new
    "$fn"
    sb_end
  done
}
finish() {
  printf 'RESULT ok=%s fail=%s skip=%s\n' "$T_OK" "$T_FAIL" "$T_SKIP"
  [ "$T_FAIL" -eq 0 ]
}
