#!/bin/bash
# Runs the whole test-suite (or the files / test names given):
#   tests/run.sh                    every tests/t_*.sh, several files at a time
#   tests/run.sh basic alerts       only tests/t_basic.sh and tests/t_alerts.sh
#   tests/run.sh -j 1               one file at a time (default: the number of CPUs, at most 8, or CGM_TEST_JOBS=N)
#   CGM_TEST_ONLY=snooze tests/run.sh alerts    only the tests whose name contains "snooze"
#   (files marked "# shards: N" in their header are split into N parts that run side by side)
#   CGM_TEST_TIMES=1 tests/run.sh   also prints how long every file took
# Exit status 0 = everything passed. Each file runs in its own /bin/bash process (bash 3.2 on macOS, like SwiftBar) and in
# its own throw-away sandboxes, so files can safely run side by side; their output is printed in file order afterwards.
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

ncpu=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)
[[ $ncpu =~ ^[0-9]+$ ]] || ncpu=4
[ "$ncpu" -gt 8 ] && ncpu=8
jobs_max=${CGM_TEST_JOBS:-$ncpu}
names=()
while [ $# -gt 0 ]; do
  case $1 in
    -j) shift; jobs_max=${1:-$ncpu} ;;
    -j*) jobs_max=${1#-j} ;;
    *) names+=("$1") ;;
  esac
  shift
done
[[ $jobs_max =~ ^[1-9][0-9]*$ ]] || jobs_max=$ncpu

files=()
if [ ${#names[@]} -gt 0 ]; then for n in "${names[@]}"; do files+=("tests/t_${n#t_}.sh"); done
else for f in tests/t_*.sh; do files+=("$f"); done; fi
for f in "${files[@]}"; do [ -f "$f" ] || { echo "no such test file: $f" >&2; exit 2; }; done

# a file may ask to be split into N parts that run side by side ("# shards: N" in its header); the slowest start first
jobs=()   # "file|shard"
for f in "${files[@]}"; do
  sh=$(sed -n 's/^# shards: \([1-9][0-9]*\)$/\1/p' "$f" | head -1)
  if [ -n "$sh" ] && [ -z "${CGM_TEST_ONLY:-}" ]; then for ((k = 0; k < sh; k++)); do jobs+=("$f|$k/$sh"); done
  else jobs+=("$f|"); fi
done

work=$(mktemp -d "${TMPDIR:-/tmp}/cgmrun.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT

# start the files, at most $jobs_max at a time (bash 3.2 has no `wait -n`, so finished jobs are found by polling)
pids=()
for i in "${!jobs[@]}"; do
  while :; do
    alive=()
    for p in ${pids[@]+"${pids[@]}"}; do kill -0 "$p" 2>/dev/null && alive+=("$p"); done
    pids=(${alive[@]+"${alive[@]}"})
    [ ${#pids[@]} -lt "$jobs_max" ] && break
    sleep 0.2
  done
  ( t0=$(date +%s); CGM_TEST_SHARD=${jobs[$i]#*|} /bin/bash "${jobs[$i]%|*}" > "$work/$i.out" 2>&1; echo $? > "$work/$i.rc"; echo $(( $(date +%s) - t0 )) > "$work/$i.sec" ) &
  pids+=($!)
done
wait

total_ok=0; total_fail=0; total_skip=0; failed_files=()
for i in "${!jobs[@]}"; do
  f=${jobs[$i]%|*}
  s=${jobs[$i]#*|}; echo "== ${f#tests/t_}${s:+ [part $s]}${CGM_TEST_TIMES:+  ($(cat "$work/$i.sec" 2>/dev/null) s)}"
  out=$(cat "$work/$i.out"); rc=$(cat "$work/$i.rc" 2>/dev/null)
  printf '%s\n' "$out" | grep -v '^RESULT '
  res=$(printf '%s\n' "$out" | grep '^RESULT ' | tail -1)
  ok=${res#*ok=}; ok=${ok%% *}; fl=${res#*fail=}; fl=${fl%% *}; sk=${res#*skip=}; sk=${sk%% *}
  [[ $ok =~ ^[0-9]+$ ]] || { ok=0; fl=1; sk=0; echo "  FAIL - the test file did not finish (exit status ${rc:-?})"; }
  total_ok=$(( total_ok + ok )); total_fail=$(( total_fail + fl )); total_skip=$(( total_skip + sk ))
  [ "$fl" -gt 0 ] && failed_files+=("${f#tests/t_}")
done
echo
echo "passed: $total_ok   failed: $total_fail   skipped: $total_skip"
[ "$total_fail" -eq 0 ] || { echo "failed in: ${failed_files[*]}"; exit 1; }
