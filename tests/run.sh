#!/bin/bash
# Runs the whole test-suite (or the files / test names given):
#   tests/run.sh                    every tests/t_*.sh
#   tests/run.sh basic alerts       only tests/t_basic.sh and tests/t_alerts.sh
#   CGM_TEST_ONLY=snooze tests/run.sh alerts    only the tests whose name contains "snooze"
# Exit status 0 = everything passed. Each file runs in its own /bin/bash process (bash 3.2 on macOS, like SwiftBar).
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
files=()
if [ $# -gt 0 ]; then for n in "$@"; do files+=("tests/t_${n#t_}.sh"); done
else for f in tests/t_*.sh; do files+=("$f"); done; fi

total_ok=0; total_fail=0; total_skip=0; failed_files=()
for f in "${files[@]}"; do
  [ -f "$f" ] || { echo "no such test file: $f" >&2; exit 2; }
  echo "== ${f#tests/t_}"
  out=$(/bin/bash "$f" 2>&1); rc=$?
  printf '%s\n' "$out" | grep -v '^RESULT '
  res=$(printf '%s\n' "$out" | grep '^RESULT ' | tail -1)
  ok=${res#*ok=}; ok=${ok%% *}; fl=${res#*fail=}; fl=${fl%% *}; sk=${res#*skip=}; sk=${sk%% *}
  [[ $ok =~ ^[0-9]+$ ]] || { ok=0; fl=1; sk=0; echo "  FAIL - the test file did not finish (exit status $rc)"; }
  total_ok=$(( total_ok + ok )); total_fail=$(( total_fail + fl )); total_skip=$(( total_skip + sk ))
  [ "$fl" -gt 0 ] && failed_files+=("${f#tests/t_}")
done
echo
echo "passed: $total_ok   failed: $total_fail   skipped: $total_skip"
[ "$total_fail" -eq 0 ] || { echo "failed in: ${failed_files[*]}"; exit 1; }
