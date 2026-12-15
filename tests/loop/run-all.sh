#!/bin/bash
# run-all.sh — every script-layer suite of tests/loop (fake claude, no request is sent, no login needed).
# tools/release.sh runs it before a release and CI runs it on every push; exit 0 only when all pass.
#   tests/loop/run-all.sh            all suites, one after another (about 10 minutes; slot and stall are the long ones)
#   tests/loop/run-all.sh next gates only those suites
# Each suite's full output goes to .sandbox/run-all-<ts>/<suite>.log; a failing suite's FAIL lines are printed.
# Real-worker cases (CASES.md 工作者層、session 層) are not here: they need a login and cost money.
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
SUITES=${*:-gates next disk rounds stall slot}
OUT=$REPO/.sandbox/run-all-$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"
failed=""
for s in $SUITES; do
  f=$REPO/tests/loop/$s-cases.sh
  [ -f "$f" ] || { echo "run-all: no suite $s ($f)"; failed="$failed $s"; continue; }
  t0=$(date +%s)
  bash "$f" > "$OUT/$s.log" 2>&1; rc=$?
  secs=$(( $(date +%s) - t0 ))
  if [ "$rc" = 0 ]; then
    echo "ok    $s (${secs}s) $(tail -1 "$OUT/$s.log" | cut -c1-60)"
  else
    echo "FAIL  $s (${secs}s, exit $rc) — $OUT/$s.log"; grep -E '^ *FAIL' "$OUT/$s.log" | head -20 | sed 's/^/      /'
    failed="$failed $s"
  fi
done
[ -z "$failed" ] && { echo "run-all: all passed"; exit 0; }
echo "run-all: failed:$failed"; exit 1
