#!/bin/bash
# slot-cases.sh — script-layer cases 74–78 and 89 of tests/loop/CASES.md (the machine slot), automated.
# Builds its own sandboxes (.sandbox/slot-<ts>-{a,b,c,d}) and a private LOOP_MACHINE_DIR, runs
# rounds with the fake worker (tests/loop/fake-claude.sh, so nothing calls claude and nothing costs),
# and checks the summaries, `check` output and the holder/waiter records. Exit 0 = all passed.
#
#   tests/loop/slot-cases.sh            # ~2 minutes
#   tests/loop/sandbox.sh --clean       # afterwards, removes the sandboxes it made
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
RR=$REPO/skills/autoloop/assets/run-round.sh
export CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh
TS=$(date +%Y%m%d-%H%M%S)
export LOOP_MACHINE_DIR=$REPO/.sandbox/slot-$TS-machine
unset CLAUDE_CODE_SESSION_ID LOOP_QUEUE_MODE LOOP_GATE_EXCLUSIVE   # check would call ctx-usage.sh / mode must come from the case
OUT=$LOOP_MACHINE_DIR/out; mkdir -p "$OUT"
FAIL=0; PASS=0
ok()   { PASS=$(( PASS + 1 )); echo "  ok   $1"; }
bad()  { FAIL=$(( FAIL + 1 )); echo "  FAIL $1"; }
want() { if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }   # want "<label>" "<test expression>"

# --- sandboxes ---------------------------------------------------------------------
sb() { echo "$REPO/.sandbox/slot-$TS-$1"; }   # sandbox dir of a|b|c|d (bash 3.2: no associative arrays)
# sandbox.sh rewrites BUILD each time, which would make every other sandbox's marker stale (and stop a
# /autoloop run being tested there): keep the BUILD that was there before and align our markers with it.
OLDBUILD=$(cat "$REPO/skills/autoloop/assets/BUILD" 2>/dev/null)
for n in a b c d; do
  "$REPO/tests/loop/sandbox.sh" "slot-$TS-$n" >/dev/null || { echo "sandbox $n failed"; exit 1; }
done
[ -n "$OLDBUILD" ] && echo "$OLDBUILD" > "$REPO/skills/autoloop/assets/BUILD"
B=$(cat "$REPO/skills/autoloop/assets/BUILD")
for n in a b c d; do
  perl -pi -e 's/"build":"[^"]*"/"build":"'"$B"'"/' "$(sb $n)/.autoloop/install.json"
  git -C "$(sb $n)" -c user.name=t -c user.email=t@l commit -qam "build" 2>/dev/null
done

# round <name> <sleep> [args…]: an implement round in sandbox <name>, in the background, every output
# line stamped with the epoch second → $OUT/<label>.out; the run-round pid in $PID.
LABEL=""
round() {
  local n=$1 s=$2; shift 2; local lbl=${LABEL:-$n}
  FAKE_CLAUDE_SLEEP=$s LOOP_ROOT=$(sb $n) bash "$RR" implement --model fake --effort low "$@" \
    > >(while IFS= read -r l; do echo "$(date +%s) $l"; done > "$OUT/$lbl.out") 2>&1 &
  PID=$!
}
chk() { LOOP_ROOT=$(sb $1) bash "$RR" check 2>/dev/null; }
field() { sed -nE "s/.* $2=([^ ]*).*/\1/p" "$OUT/$1.out" | tail -1; }           # value of key=value in the summary line
started_at() { grep ' round started:' "$OUT/$1.out" | head -1 | cut -d' ' -f1; }
summary() { grep ' LOOP-STATUS:' "$OUT/$1.out" | tail -1; }
ended_at() { summary "$1" | cut -d' ' -f1; }
# fin <label…>: the stamping writer behind each round is asynchronous; wait (≤5 s) until its summary line is on disk
fin() { local l i; for l in "$@"; do for i in $(seq 50); do grep -q ' LOOP-STATUS:' "$OUT/$l.out" 2>/dev/null && break; sleep 0.1; done; done; }
leftover() { ls -A "$LOOP_MACHINE_DIR/holders" "$LOOP_MACHINE_DIR/waiting" | grep -v '^$' | grep -v ':$' | grep -v '^total'; }   # empty = nothing left
sum_ok() { summary "$1" | grep -q "LOOP-STATUS: CONTINUE"; }
machine_of() { chk "$1" | sed -nE 's/.*machine=\[([^]]*)\].*/\1/p' | sed -E 's/ gate:[^ ]*//'; }   # (the gate: field is case 103's, in gates-cases.sh)
alive_holders() { local f c=0; for f in "$LOOP_MACHINE_DIR"/holders/*; do [ -f "$f" ] && kill -0 "${f##*/}" 2>/dev/null && c=$(( c + 1 )); done; echo $c; }
pkill_fake() { pkill -9 -f "fake-claude.sh" 2>/dev/null; }   # stray fake workers (an orphan from a kill -9 case)
# no_wait <label>: the round took the slot at once — no QUEUED line, and queued= at most 1 s (the perl spawns between T0 and the
# acquisition can straddle a second boundary on a loaded machine, so 0s is not guaranteed without any waiting)
no_wait() { local q; q=$(field "$1" queued); q=${q%s}; ! grep -q " QUEUED:" "$OUT/$1.out" && [ "${q:-99}" -le 1 ]; }

echo "74 exclusive rounds queue (mode from the [獨占] tag on the PLAN item)"
for n in a b; do perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 [獨占] — TODO/' "$(sb $n)/docs/progress/PLAN.md"; done
round a 8; PA=$PID; sleep 1.5
round b 2; PB=$PID; sleep 1.5
M=$(machine_of b)
want "check shows the holder and one waiter" "[[ '$M' == 'mode:exclusive held:slot-$TS-a/exclusive/0min waiting:1' ]]"
want "waiter's own round.pid is set while it waits" "[ -f '$(sb b)/.autoloop/round.pid' ]"
wait $PA; RA=$?; wait $PB; RB=$?; fin a b
want "both rounds exit 0" "[ $RA = 0 ] && [ $RB = 0 ]"
want "a ran at once (no QUEUED line, queued≤1s)" "no_wait a"
want "b printed QUEUED with the holder (waiting counts its own ticket)" "grep -q 'QUEUED: waiting for the machine slot (mode=exclusive; held:slot-$TS-a/exclusive/0min waiting:1)' '$OUT/b.out'"
QB=$(field b queued); QB=${QB%s}
want "b waited for a (queued≈6–16s incl. a's sweep and the 5 s poll: $QB)" "[ '${QB:-0}' -ge 4 ] && [ '${QB:-0}' -le 18 ]"
want "b started only after a's summary" "[ $(started_at b) -ge $(ended_at a) ]"
want "started line carries slot= and queued=" "grep -q 'slot=exclusive queued=' '$OUT/b.out'"
want "summaries say CONTINUE" "sum_ok a && sum_ok b"
want "no holder or waiter left" "[ -z \"\$(leftover)\" ]"
want "check afterwards: held:none waiting:0" "[[ '$(machine_of a)' == 'mode:exclusive held:none waiting:0' ]]"
for n in a b; do git -C "$(sb $n)" checkout -q -- docs/progress/PLAN.md; done

echo "75 shared rounds run together; a waiting exclusive round is not starved"
round a 10 --mode shared; PA=$PID; sleep 1
round b 10 --mode shared; PB=$PID; sleep 1.5
M=$(machine_of c)
want "two shared holders at once" "[[ '$M' == *'held:slot-$TS-a/shared/0min slot-$TS-b/shared/0min waiting:0'* ]]"
round c 3 --mode exclusive; PC=$PID; sleep 1.5
want "exclusive waits (waiting:1)" "[[ '$(machine_of c)' == *'waiting:1'* ]]"
round d 2 --mode shared; PD=$PID; sleep 1.5
want "a later shared round queues behind it (waiting:2)" "[[ '$(machine_of d)' == *'waiting:2'* ]]"
wait $PA $PB $PC $PD; fin a b c d
want "b did not wait for a (no QUEUED line, queued≤1s)" "no_wait b"
want "c started after a and b ended" "[ $(started_at c) -ge $(ended_at a) ] && [ $(started_at c) -ge $(ended_at b) ]"
want "d started only after c ended (ticket order, no overtaking)" "[ $(started_at d) -ge $(ended_at c) ]"
want "all four CONTINUE" "sum_ok a && sum_ok b && sum_ok c && sum_ok d"
want "nothing left behind" "[ -z \"\$(leftover)\" ]"

echo "76 a dead holder frees the slot; a killed waiter leaves nothing"
round a 30 --mode exclusive; PA=$PID; sleep 1.5
round b 2; PB=$PID; sleep 1.5
kill -9 $PA; wait $PA 2>/dev/null
wait $PB; RB=$?; fin b
QB=$(field b queued); QB=${QB%s}
want "b took over within one poll of the kill (queued=$QB)" "[ $RB = 0 ] && [ '${QB:-99}' -le 9 ]"
want "a's stale holder record was removed by b, nothing left" "[ -z \"\$(leftover)\" ] && [[ '$(machine_of a)' == 'mode:shared held:none waiting:0' ]]"
want "a's orphaned fake worker did not keep the slot" "pgrep -f fake-claude.sh >/dev/null"
pkill_fake; rm -f "$(sb a)/.autoloop/round.pid"
round a 8 --mode exclusive; PA=$PID; sleep 1.5
round b 2; PB=$PID; sleep 1.5
kill -TERM $PB; wait $PB; RB=$?; fin b
want "killed waiter exits 130 with an INTERRUPTED summary, no worker" "[ $RB = 130 ] && grep -q 'INTERRUPTED — run-round was stopped while waiting for the machine slot' '$OUT/b.out' && ! grep -q 'round started' '$OUT/b.out'"
want "its waiter record and round.pid are gone (a still holds)" "[ -z \"\$(ls -A '$LOOP_MACHINE_DIR/waiting')\" ] && [ ! -f '$(sb b)/.autoloop/round.pid' ] && [ $(alive_holders) = 1 ]"
want "no Terminated notice from the killed wait" "! grep -q 'Terminated' '$OUT/b.out'"
want "its summary file was written" "ls '$(sb b)'/.autoloop/logs/*-implement.summary >/dev/null 2>&1 && grep -q 'queued=' \"\$(ls -t '$(sb b)'/.autoloop/logs/*-implement.summary | head -1)\""
wait $PA; fin a
want "a unaffected" "sum_ok a"
round a 12 --mode exclusive; PA=$PID; sleep 1.5
LABEL=b-stop round b 2; PB=$PID; sleep 1.5
touch "$(sb b)/STOP"; wait $PB; RB=$?; fin b-stop
want "STOP during the wait: exit 0, STOPPED summary, no worker, while a still runs" "[ $RB = 0 ] && grep -q 'LOOP-STATUS: STOPPED — STOP (by=user) appeared while waiting for the machine slot; worker not started' '$OUT/b-stop.out' && ! grep -q 'round started' '$OUT/b-stop.out' && [ -f '$(sb a)/.autoloop/round.pid' ]"
want "it left no waiter record or round.pid; STOP untouched" "[ -z \"\$(ls -A '$LOOP_MACHINE_DIR/waiting')\" ] && [ ! -f '$(sb b)/.autoloop/round.pid' ] && [ -f '$(sb b)/STOP' ]"
rm -f "$(sb b)/STOP"; wait $PA; fin a

echo "77 mode resolution (default shared), off, invalid, unusable dir, hold after the wait"
want "default mode shared (nothing configured)" "[[ '$(machine_of a)' == mode:shared* ]]"
want "LOOP_QUEUE_MODE=exclusive" "[[ '$(LOOP_QUEUE_MODE=exclusive machine_of a)' == mode:exclusive* ]]"
perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 [共用] — TODO/' "$(sb a)/docs/progress/PLAN.md"
want "PLAN tag [共用] overrides env exclusive" "[[ '$(LOOP_QUEUE_MODE=exclusive machine_of a)' == mode:shared* ]]"
perl -pi -e 's/ \[共用\] — TODO$/ [exclusive] — TODO/' "$(sb a)/docs/progress/PLAN.md"
want "PLAN tag [exclusive] overrides env shared" "[[ '$(LOOP_QUEUE_MODE=shared machine_of a)' == mode:exclusive* ]]"
perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 — BLOCKED/' "$(sb a)/docs/progress/PLAN.md"
want "tag is read from the item that will run (T-01 BLOCKED → T-02 untagged → env)" "[[ '$(LOOP_QUEUE_MODE=exclusive machine_of a)' == mode:exclusive* ]] && chk a | grep -q 'next=T-02'"
# status on the line below the heading (some repos keep it there): heading without a status word, `- 狀態：TODO` under it
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 [獨占]\n\n- 狀態：TODO/' "$(sb a)/docs/progress/PLAN.md"
want "status line below the heading: next=T-01, tag on the heading seen" "chk a | grep -q 'next=T-01 ' && [[ '$(machine_of a)' == mode:exclusive* ]]"
perl -pi -e 's/^- 狀態：TODO$/- 狀態：DONE/' "$(sb a)/docs/progress/PLAN.md"
want "status line DONE: next moves to T-02 (heading status), mode shared" "chk a | grep -q 'next=T-02 ' && [[ '$(machine_of a)' == mode:shared* ]]"
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
# the `- 獨占：` field (repos whose validator takes the whole heading as the ID): heading untagged
perl -pi -e 's/^(### T-01 .* — TODO)$/$1\n- 獨占：是/' "$(sb a)/docs/progress/PLAN.md"
want "field - 獨占：是 → exclusive" "[[ '$(machine_of a)' == mode:exclusive* ]] && chk a | grep -q 'next=T-01 '"
perl -pi -e 's/^- 獨占：是$/- 獨占：否/' "$(sb a)/docs/progress/PLAN.md"
want "field - 獨占：否 → shared" "[[ '$(machine_of a)' == mode:shared* ]]"
perl -pi -e 's/^- 獨占：否$/- 獨占：是/; s/^### T-01 (.*) — TODO$/### T-01 $1 [共用] — TODO/' "$(sb a)/docs/progress/PLAN.md"
want "heading tag wins over the field" "[[ '$(machine_of a)' == mode:shared* ]]"
# a status word inside the ID is not the status: OPS-X-BLOCKED with `- 狀態：TODO` below is the next item
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01-BLOCKED $1\n\n- 狀態：TODO\n- 獨占：是/' "$(sb a)/docs/progress/PLAN.md"
want "ID ending in -BLOCKED, status line TODO: next is that item, mode from its field" "chk a | grep -q 'next=T-01-BLOCKED ' && [[ '$(machine_of a)' == mode:exclusive* ]]"
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01-DONE $1 — TODO/' "$(sb a)/docs/progress/PLAN.md"
want "ID ending in -DONE, heading status TODO: next is that item" "chk a | grep -q 'next=T-01-DONE '"
perl -pi -e 's/^### T-01-DONE (.*) — TODO$/### T-01-TODO $1 — BLOCKED/' "$(sb a)/docs/progress/PLAN.md"
want "ID ending in -TODO, heading status BLOCKED: skipped, next=T-02" "chk a | grep -q 'next=T-02 '"
# NEEDS-USER file absent → open=[missing]; README.md in the log dir is not a slice record
mv "$(sb a)/docs/progress/NEEDS-USER.md" "$(sb a)/docs/progress/NEEDS-USER.md.off"
want "no NEEDS-USER file: open=[missing], no ids, resolved=0" "chk a | grep -q 'open=\[missing\] new-ids=\[\] resolved=0 '"
mv "$(sb a)/docs/progress/NEEDS-USER.md.off" "$(sb a)/docs/progress/NEEDS-USER.md"
want "NEEDS-USER back: open counts again" "chk a | grep -q 'open=\[new:0 waiting:0 halt:0\] '"
mkdir -p "$(sb a)/docs/progress/log"; touch "$(sb a)/docs/progress/log/README.md"
want "README.md in the log dir is skipped: recent=[none]" "chk a | grep -q 'recent=\[none\] '"
rm -f "$(sb a)/docs/progress/log/README.md"
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
want "invalid value in check" "[[ '$(LOOP_QUEUE_MODE=bogus machine_of a)' == 'mode:invalid(bogus)'* ]]"
LOOP_ROOT=$(sb a) LOOP_QUEUE_MODE=bogus bash "$RR" implement --model fake --effort low > "$OUT/bogus.out" 2>&1; RC=$?
want "invalid value: implement exits 2, round.pid removed" "[ $RC = 2 ] && grep -q 'bad queue mode' '$OUT/bogus.out' && [ ! -f '$(sb a)/.autoloop/round.pid' ]"
LOOP_ROOT=$(sb a) LOOP_MACHINE_DIR=/dev/null/x bash "$RR" implement --model fake --effort low > "$OUT/nodir.out" 2>&1; RC=$?
want "unusable dir: exits 2 with a hint, round.pid removed" "[ $RC = 2 ] && grep -q 'machine slot dir not usable' '$OUT/nodir.out' && [ ! -f '$(sb a)/.autoloop/round.pid' ]"
round a 12 --mode exclusive; PA=$PID; sleep 1.5
LABEL=b-off round b 2 --mode off; PB=$PID; sleep 1.5
want "off: runs beside an exclusive holder, takes no record" "grep -q 'slot=off queued=0s' '$OUT/b-off.out' && [ $(alive_holders) = 1 ] && [[ '$(LOOP_QUEUE_MODE=off machine_of b)' == 'mode:off held:slot-$TS-a/exclusive/0min waiting:0' ]]"
wait $PB; fin b-off
LABEL=c-hold round c 2; PC=$PID; sleep 1.5
echo '{"by":"resolve","session":"sess-1"}' > "$(sb c)/.autoloop/hold"
wait $PC; RC=$?; sleep 0.5
want "hold placed during the wait: exits 76 within one poll, while a still runs, no worker" "[ $RC = 76 ] && [ -f '$(sb a)/.autoloop/round.pid' ] && grep -q 'HOLD: .*waited [0-9]*s for the machine slot' '$OUT/c-hold.out' && ! grep -q 'round started' '$OUT/c-hold.out'"
wait $PA; fin a
want "and left no holder, waiter or round.pid" "[ -z \"\$(leftover)\" ] && [ ! -f '$(sb c)/.autoloop/round.pid' ]"
rm -f "$(sb c)/.autoloop/hold"
round a 6 --mode exclusive; PA=$PID; sleep 1.5
FAKE_CLAUDE_SLEEP=2 LOOP_ROOT=$(sb b) bash "$RR" decide --model fake --effort low > "$OUT/decide.out" 2>&1 &
PB=$!; for i in $(seq 50); do grep -q "round started" "$OUT/decide.out" 2>/dev/null && break; sleep 0.1; done   # the decide start line is written directly (no stamping writer); allow a slow start
want "decide takes no slot: starts beside the exclusive holder, slot=none" "grep -q 'slot=none queued=0s' '$OUT/decide.out' && [ $(alive_holders) = 1 ]"
wait $PA $PB; fin a; sleep 0.5
want "decide summary has queued=0s and CONTINUE" "grep -q 'queued=0s' '$OUT/decide.out' && grep -q 'LOOP-STATUS: CONTINUE' '$OUT/decide.out'"

echo "78 strict first come, first served; tickets of dead or reused pids are dropped"
round a 14 --mode exclusive; PA=$PID; sleep 1.5
round b 2 --mode exclusive; PB=$PID; sleep 1.5      # b, c, d register 1.5 s apart: their 5 s polls are out of phase,
round c 2 --mode exclusive; PC=$PID; sleep 1.5      # so without tickets c or d could win the slot when a ends
round d 2 --mode exclusive; PD=$PID; sleep 1.5
want "three live tickets" "[[ '$(machine_of a)' == *'waiting:3'* ]]"
wait $PA $PB $PC $PD; fin a b c d
want "b, c, d started in registration order, each after the previous ended" "[ $(started_at b) -ge $(ended_at a) ] && [ $(started_at c) -ge $(ended_at b) ] && [ $(started_at d) -ge $(ended_at c) ]"
want "all CONTINUE, nothing left" "sum_ok a && sum_ok b && sum_ok c && sum_ok d && [ -z \"\$(leftover)\" ]"
sleep 1000 & SL=$!   # a live pid that is not a runner (reused-pid stand-in)
printf 'repo=x\nmode=exclusive\npid=%s\nsince=1\n' "$SL" > "$LOOP_MACHINE_DIR/waiting/$SL"
printf 'repo=x\nmode=exclusive\npid=999999\nsince=1\n' > "$LOOP_MACHINE_DIR/waiting/999999"
want "check counts neither as waiting" "[[ '$(machine_of a)' == 'mode:shared held:none waiting:0' ]]"
LABEL=a-stale round a 2; PA=$PID; wait $PA; RA=$?; fin a-stale
want "a (shared, default) round is not blocked by them and drops both" "[ $RA = 0 ] && grep -q 'slot=shared queued=' '$OUT/a-stale.out' && no_wait a-stale && [ ! -f '$LOOP_MACHINE_DIR/waiting/$SL' ] && [ ! -f '$LOOP_MACHINE_DIR/waiting/999999' ]"
kill $SL 2>/dev/null; wait $SL 2>/dev/null

echo "89 named resources: [獨占:手機] locks only the phone, the machine stays shared"
res_of() { chk "$1" | sed -nE 's/.* res=\[([^]]*)\].*/\1/p'; }
res_left() { ls -A "$LOOP_MACHINE_DIR"/res/*/holders "$LOOP_MACHINE_DIR"/res/*/waiting 2>/dev/null | grep -v '^$' | grep -v ':$'; }   # empty = nothing left
PLA=$(sb a)/docs/progress/PLAN.md
want "untagged item: res=[none]" "[[ '$(res_of a)' == none ]]"
perl -CSD -Mutf8 -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 [獨占:手機] — TODO/' "$PLA"
want "[獨占:手機] → machine shared, res 手機" "[[ '$(machine_of a)' == mode:shared* ]] && [[ '$(res_of a)' == '手機 held:none waiting:0' ]]"
want "mode off drops the resources" "[[ '$(LOOP_QUEUE_MODE=off res_of a)' == none ]]"
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
perl -CSD -Mutf8 -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 [獨占] [exclusive:Sim,phone] — TODO/' "$PLA"
want "[獨占] [exclusive:Sim,phone] → exclusive, phone and sim (sorted, lowercased)" "[[ '$(machine_of a)' == mode:exclusive* ]] && [[ '$(res_of a)' == 'phone held:none waiting:0 | sim held:none waiting:0' ]]"
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
perl -CSD -Mutf8 -pi -e 's/^(### T-01 .* — TODO)$/$1\n- 獨占：模擬器、手機（實機測試）/' "$PLA"
want "field - 獨占：模擬器、手機（…） → shared, both, the note is not a name" "[[ '$(machine_of a)' == mode:shared* ]] && [[ '$(res_of a)' == '手機 held:none waiting:0 | 模擬器 held:none waiting:0' ]]"
perl -CSD -Mutf8 -pi -e 's/^- 獨占：.*$/- 獨占：整機、手機/' "$PLA"
want "field - 獨占：整機、手機 → exclusive and 手機" "[[ '$(machine_of a)' == mode:exclusive* ]] && [[ '$(res_of a)' == '手機 held:none waiting:0' ]]"
perl -CSD -Mutf8 -pi -e 's/^- 獨占：.*$/- 獨占：是（量 FPS）/' "$PLA"
want "field - 獨占：是（…） keeps its old meaning: exclusive, no resource" "[[ '$(machine_of a)' == mode:exclusive* ]] && [[ '$(res_of a)' == none ]]"
git -C "$(sb a)" checkout -q -- docs/progress/PLAN.md
want "LOOP_QUEUE_RES for an untagged item" "[[ '$(LOOP_QUEUE_RES=手機 res_of a)' == '手機 held:none waiting:0' ]]"
want "invalid name in check" "[[ '$(LOOP_QUEUE_RES=../x res_of a)' == 'invalid(../x)' ]]"
LOOP_ROOT=$(sb a) LOOP_QUEUE_RES=../x bash "$RR" implement --model fake --effort low > "$OUT/badres.out" 2>&1; RC=$?
want "invalid name: implement exits 2, round.pid removed, nothing created" "[ $RC = 2 ] && grep -q 'bad resource name' '$OUT/badres.out' && [ ! -f '$(sb a)/.autoloop/round.pid' ] && [ ! -e '$LOOP_MACHINE_DIR/res/../x' ]"
# a holds the phone; b waits for it; c (no resource) shares the machine with a at once
LABEL=a-ph FAKE_CLAUDE_FDS=$OUT/a-ph.fds round a 8 --res 手機; PA=$PID; sleep 1.5
LABEL=b-ph round b 2 --res 手機; PB=$PID; sleep 1.5
LABEL=c-ph round c 2; PC=$PID; sleep 1.5
want "check: a holds 手機, b waits in its line; the machine has a and c, nobody waiting" "[[ '$(LOOP_QUEUE_RES=手機 res_of b)' == '手機 held:slot-$TS-a/exclusive/0min waiting:1' ]] && [[ '$(machine_of c)' == *'slot-$TS-a/shared/0min slot-$TS-c/shared/0min waiting:0' ]]"
wait $PA $PB $PC; fin a-ph b-ph c-ph
want "c did not wait (no QUEUED line)" "no_wait c-ph"
want "b printed QUEUED for the resource and started after a ended" "grep -q 'QUEUED: waiting for resource 手機 (held:slot-$TS-a/exclusive/0min waiting:1)' '$OUT/b-ph.out' && [ $(started_at b-ph) -ge $(ended_at a-ph) ]"
want "start line carries res=; all CONTINUE" "grep -q 'slot=shared queued=0s res=手機 ' '$OUT/a-ph.out' && sum_ok a-ph && sum_ok b-ph && sum_ok c-ph"
want "the worker got LOOP_MACHINE_RES and no lock fd (9–17)" "grep -qx 'res=手機' '$OUT/a-ph.fds' && ! grep -qxE '9|1[0-7]' '$OUT/a-ph.fds'"
want "nothing left in the machine or resource lines" "[ -z \"\$(leftover)\" ] && [ -z \"\$(res_left)\" ]"
# a phone round waiting for the phone holds no machine slot: an exclusive round arriving later is not blocked by it
LABEL=a-ph2 round a 8 --res 手機; PA=$PID; sleep 1.5
LABEL=b-ph2 round b 2 --res 手機; PB=$PID; sleep 1.5
LABEL=c-ex round c 2 --mode exclusive; PC=$PID; sleep 1.5
wait $PA $PB $PC; fin a-ph2 b-ph2 c-ex
want "exclusive c ran right after a (before b, which waited for the phone, then for c's machine slot)" "[ $(started_at c-ex) -ge $(ended_at a-ph2) ] && [ $(started_at b-ph2) -ge $(ended_at c-ex) ] && sum_ok b-ph2 && sum_ok c-ex"
want "nothing left" "[ -z \"\$(leftover)\" ] && [ -z \"\$(res_left)\" ]"
# kill / STOP while waiting for a resource; a dead holder frees it
LABEL=a-ph3 round a 12 --res 手機; PA=$PID; sleep 1.5
LABEL=b-ph3 round b 2 --res 手機; PB=$PID; sleep 1.5
kill -TERM $PB; wait $PB; RB=$?; fin b-ph3
want "killed resource waiter: 130, INTERRUPTED names the resource, its ticket gone" "[ $RB = 130 ] && grep -q 'INTERRUPTED — run-round was stopped while waiting for resource 手機' '$OUT/b-ph3.out' && [ -z \"\$(ls -A '$LOOP_MACHINE_DIR/res/手機/waiting')\" ]"
LABEL=b-ph4 round b 2 --res 手機; PB=$PID; sleep 1.5
touch "$(sb b)/STOP"; wait $PB; RB=$?; fin b-ph4; rm -f "$(sb b)/STOP"
want "STOP while waiting for the resource: STOPPED names it, no worker" "[ $RB = 0 ] && grep -q 'STOPPED — STOP (by=user) appeared while waiting for resource 手機; worker not started' '$OUT/b-ph4.out' && ! grep -q 'round started' '$OUT/b-ph4.out'"
LABEL=b-ph5 round b 2 --res 手機; PB=$PID; sleep 1.5
kill -9 $PA; wait $PA 2>/dev/null
wait $PB; RB=$?; fin b-ph5
QB=$(field b-ph5 queued); QB=${QB%s}
want "a dead phone holder frees the phone within one poll (queued=$QB)" "[ $RB = 0 ] && [ '${QB:-99}' -le 9 ] && sum_ok b-ph5"
want "its stale records were removed" "[ -z \"\$(leftover)\" ] && [ -z \"\$(res_left)\" ]"
pkill_fake; rm -f "$(sb a)/.autoloop/round.pid"

echo
echo "passed=$PASS failed=$FAIL   (outputs in $OUT; tests/loop/sandbox.sh --clean removes the sandboxes)"
[ "$FAIL" = 0 ]
