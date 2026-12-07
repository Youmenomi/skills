#!/bin/bash
# disk-cases.sh — script-layer cases 118 and 119 of tests/loop/CASES.md, automated. 118: LOOP_DISK_MIN
# (check's disk=, a round refused with exit 78 before any worker starts, the free space in a no-JSON
# summary). 119: each round's LOOP_SCRATCH (removed after CONTINUE, kept otherwise, old ones pruned to
# LOOP_SCRATCH_KEEP) and LOOP_LOG_DAYS (old logs/review files removed, summaries kept). The worker is
# tests/loop/fake-claude.sh; nothing calls claude. Exit 0 = all passed.
#
#   tests/loop/disk-cases.sh             # about 20 seconds
#   tests/loop/sandbox.sh --clean        # afterwards, removes the sandbox it made
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
TS=$(date +%Y%m%d-%H%M%S)
NAME=disk-$TS
SB=$REPO/.sandbox/$NAME
unset LOOP_DISK_MIN LOOP_SCRATCH_KEEP LOOP_LOG_DAYS LOOP_QUEUE_RES LOOP_PROFILE CLAUDE_CODE_SESSION_ID
export LOOP_QUEUE_MODE=off CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1
# keep the working copy's BUILD (sandbox.sh writes a new one, which would stale every other sandbox's marker)
BUILDF=$REPO/skills/autoloop/assets/BUILD; OLDBUILD=$(cat "$BUILDF" 2>/dev/null)
"$REPO/tests/loop/sandbox.sh" "$NAME" >/dev/null || { echo "sandbox failed"; exit 1; }
if [ -n "$OLDBUILD" ]; then
  echo "$OLDBUILD" > "$BUILDF"
  perl -pi -e 's/"build":"[^"]*"/"build":"'"$OLDBUILD"'"/' "$SB/.autoloop/install.json"
  git -C "$SB" -c user.name=t -c user.email=t@l commit -qam "keep BUILD"
fi
cd "$SB" || exit 1
RR=.claude/skills/autoloop/assets/run-round.sh
FAIL=0; PASS=0
ok()   { PASS=$(( PASS + 1 )); echo "  ok   $1"; }
bad()  { FAIL=$(( FAIL + 1 )); echo "  FAIL $1"; echo "$OUT" | sed 's/^/       | /'; }
want() { if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }
has()  { grep -qF -- "$1" <<< "$OUT"; }
field() { bash $RR check | grep -oE "(^| )$1=(\[[^]]*\]|[^ ]+)" | sed "s/^ //; s/^$1=//"; }
round() { OUT=$(bash $RR implement --model m --effort low 2>&1); RC=$?; sleep 1; }   # one fake round; the sleep keeps log names apart
newest_sum() { ls -1 .autoloop/logs/*.summary 2>/dev/null | sort | tail -1; }
SF=$SB/.scratch-path

echo "== 118 disk: check, refusal, no-JSON summary"
OUT=$(field disk)
want "default 5G: disk=ok:<free>" "[[ \"\$OUT\" =~ ^ok:[0-9.]+[MG]\$ ]]"
OUT=$(LOOP_DISK_MIN=0 field disk);         want "LOOP_DISK_MIN=0: disk=off" "[ \"\$OUT\" = off ]"
OUT=$(LOOP_DISK_MIN=lots field disk);      want "a value it cannot read: disk=invalid(lots)" "[ \"\$OUT\" = 'invalid(lots)' ]"
OUT=$(LOOP_DISK_MIN=9999999G field disk);  want "more than the disk has: disk=low:<free><<min>" "[[ \"\$OUT\" =~ ^low:[0-9.]+[MG]\<[0-9.]+G\$ ]]"
OUT=$(LOOP_DISK_MIN=1 field disk);         want "a bare number is gigabytes (1 → ok)" "[[ \"\$OUT\" == ok:* ]]"
N0=$(ls .autoloop/logs/*.summary 2>/dev/null | wc -l)
OUT=$(LOOP_DISK_MIN=9999999G FAKE_CLAUDE_SCRATCH=$SF bash $RR implement --model m --effort low 2>&1); RC=$?
want "low disk: exit 78 with a DISK: line" "[ $RC = 78 ] && has 'DISK: only'"
want "low disk: no worker started, no summary, no round.pid" "[ ! -e '$SF' ] && [ ! -e .autoloop/round.pid ] && [ \$(ls .autoloop/logs/*.summary 2>/dev/null | wc -l) = $N0 ]"
OUT=$(LOOP_DISK_MIN=lots bash $RR implement --model m --effort low 2>&1); RC=$?
want "bad LOOP_DISK_MIN: exit 2" "[ $RC = 2 ] && has 'LOOP_DISK_MIN'"
FAKE_CLAUDE_NOJSON=1 round; OUT=$(cat "$(newest_sum)")
want "worker printed nothing: the summary says how much disk was free" "has 'ERROR (no JSON;' && has '; disk=ok:'"
sleep 1

echo "== 119 scratch and old logs"
rm -rf .autoloop/scratch
FAKE_CLAUDE_SCRATCH=$SF round; S=$(cat "$SF" 2>/dev/null)
want "the worker gets LOOP_SCRATCH under .autoloop/scratch/<ts>-implement" "[[ \"\$S\" == $SB/.autoloop/scratch/*-implement ]]"
want "CONTINUE: the scratch directory is removed" "[ $RC = 0 ] && [ -n \"\$S\" ] && [ ! -e \"\$S\" ]"
FAKE_CLAUDE_STATUS=ERROR FAKE_CLAUDE_SCRATCH=$SF round; S=$(cat "$SF")
want "ERROR: kept with what the worker wrote" "[ -f \"\$S/shot.png\" ]"
KEPT=$S
FAKE_CLAUDE_STATUS=ASK_USER round
want "a stop that wrote nothing there: the empty directory is removed" "[ \$(ls -1 .autoloop/scratch | wc -l) = 1 ]"
mkdir -p .autoloop/scratch/20000101-000001-implement .autoloop/scratch/20000101-000002-implement .autoloop/scratch/20000101-000003-decide
LOOP_SCRATCH_KEEP=2 FAKE_CLAUDE_SCRATCH=$SF round
OUT=$(ls -1 .autoloop/scratch)
want "next round's start keeps the newest LOOP_SCRATCH_KEEP=2 of the old ones" "[ \"\$OUT\" = \"\$(printf '%s\n' 20000101-000003-decide \"\${KEPT##*/}\")\" ]"
mkdir -p .autoloop/review
for f in .autoloop/logs/19990101-000000-implement.json .autoloop/logs/19990101-000000-implement.summary .autoloop/logs/19990101-000000-implement.tail.txt .autoloop/review/old.diff; do
  echo x > "$f"; touch -t 199901010000 "$f"; done
LOOP_LOG_DAYS=0 round
want "LOOP_LOG_DAYS=0: nothing removed" "[ -f .autoloop/logs/19990101-000000-implement.json ] && [ -f .autoloop/review/old.diff ]"
round
want "older than 30 days: json, tail and review files removed" "[ ! -e .autoloop/logs/19990101-000000-implement.json ] && [ ! -e .autoloop/logs/19990101-000000-implement.tail.txt ] && [ ! -e .autoloop/review/old.diff ]"
want "summaries stay" "[ -f .autoloop/logs/19990101-000000-implement.summary ]"
want "this round's own logs stay" "[ -f \"\$(newest_sum)\" ] && [ -f \"\$(newest_sum | sed 's/summary\$/json/')\" ]"
OUT=$(LOOP_SCRATCH_KEEP=x bash $RR implement --model m --effort low 2>&1); RC=$?
want "bad LOOP_SCRATCH_KEEP: exit 2" "[ $RC = 2 ]"
OUT=$(bash $RR settings)
want "settings lists the three keys" "has 'LOOP_DISK_MIN' && has 'LOOP_SCRATCH_KEEP' && has 'LOOP_LOG_DAYS'"

echo
echo "passed=$PASS failed=$FAIL   (sandbox $SB; tests/loop/sandbox.sh --clean removes it)"
[ "$FAIL" = 0 ]
