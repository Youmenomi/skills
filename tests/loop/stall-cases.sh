#!/bin/bash
# stall-cases.sh — script-layer cases 94–97, 124 of tests/loop/CASES.md (stall tail file, wait heartbeat,
# check's waits=, decide --stalled, the BASH-SHELL line), automated. Builds its own sandboxes (.sandbox/stall-<ts>-{a,b,c,d}),
# runs rounds with the fake worker (tests/loop/fake-claude.sh: nothing calls claude, nothing costs) and a
# private CLAUDE_CONFIG_DIR for the fake transcripts. Exit 0 = all passed.
#
#   tests/loop/stall-cases.sh           # ~2 minutes (the stall check samples every ~30 s)
#   tests/loop/sandbox.sh --clean       # afterwards, removes the sandboxes it made
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
RR=$REPO/skills/autoloop/assets/run-round.sh
export CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh
TS=$(date +%Y%m%d-%H%M%S)
OUT=$REPO/.sandbox/stall-$TS-out; mkdir -p "$OUT"
export CLAUDE_CONFIG_DIR=$OUT/claude-config
export LOOP_QUEUE_MODE=off   # the machine slot has its own cases (slot-cases.sh)
unset CLAUDE_CODE_SESSION_ID CLAUDE_CODE_SHELL LOOP_STALL LOOP_WAIT_MAX LOOP_LOAD_WAIT LOOP_CTX_WINDOW LOOP_WORKER_CTX
FAIL=0; PASS=0
ok()   { PASS=$(( PASS + 1 )); echo "  ok   $1"; }
bad()  { FAIL=$(( FAIL + 1 )); echo "  FAIL $1"; }
want() { if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }   # want "<label>" "<test expression>"

sb() { echo "$REPO/.sandbox/stall-$TS-$1"; }
# keep the BUILD that was there before (see slot-cases.sh) and align the sandboxes' markers with it
OLDBUILD=$(cat "$REPO/skills/autoloop/assets/BUILD" 2>/dev/null)
for n in a b c d e; do "$REPO/tests/loop/sandbox.sh" "stall-$TS-$n" >/dev/null || { echo "sandbox $n failed"; exit 1; }; done
[ -n "$OLDBUILD" ] && echo "$OLDBUILD" > "$REPO/skills/autoloop/assets/BUILD"
B=$(cat "$REPO/skills/autoloop/assets/BUILD")
for n in a b c d e; do
  perl -pi -e 's/"build":"[^"]*"/"build":"'"$B"'"/' "$(sb $n)/.autoloop/install.json"
  git -C "$(sb $n)" -c user.name=t -c user.email=t@l commit -qam "build" 2>/dev/null
done
summary() { grep 'LOOP-STATUS:' "$OUT/$1.out" | tail -1; }
has() { grep -qF -- "$2" "$1"; }

echo "94–95 three rounds at once: stalled in a gate / waiting with a heartbeat / heartbeat past LOOP_WAIT_MAX"
T0=$(date +%s)
( cd "$(sb a)" && FAKE_CLAUDE_TRANSCRIPT=1 FAKE_CLAUDE_DIRTY=1 FAKE_CLAUDE_SLEEP=300 LOOP_ROOT=$(sb a) \
    bash "$RR" implement --model fake --effort low --stall 30 > "$OUT/a.out" 2>&1; echo $? > "$OUT/a.rc"; date +%s > "$OUT/a.end" ) &
( cd "$(sb b)" && FAKE_CLAUDE_BEAT=5 FAKE_CLAUDE_SLEEP=100 LOOP_ROOT=$(sb b) \
    bash "$RR" implement --model fake --effort low --stall 30 --wait-max 200 > "$OUT/b.out" 2>&1; echo $? > "$OUT/b.rc" ) &
( cd "$(sb c)" && FAKE_CLAUDE_BEAT=5 FAKE_CLAUDE_SLEEP=300 LOOP_ROOT=$(sb c) \
    bash "$RR" implement --model fake --effort low --stall 30 --wait-max 60 > "$OUT/c.out" 2>&1; echo $? > "$OUT/c.rc"; date +%s > "$OUT/c.end" ) &

echo "96 check: waits= and the warning (while the rounds run)"
ck() { LOOP_ROOT=$(sb d) bash "$RR" check 2>/dev/null; }
O=$(LOOP_LOAD_WAIT=1800 LOOP_STALL=1800 ck)
want "LOOP_LOAD_WAIT=1800, LOOP_STALL=1800 → waits lists it" "grep -qF 'waits=[LOOP_LOAD_WAIT=1800≥stall:1800]' <<< \"\$O\""
want "… and a warn: line names LOOP_WAIT_BEAT" "grep -q '^warn: wait limit at or above the stall window: LOOP_LOAD_WAIT=1800' <<< \"\$O\" && grep -qF 'LOOP_WAIT_BEAT' <<< \"\$O\""
O=$(LOOP_LOAD_WAIT=600 ck)
want "a wait below the stall window → waits=[ok], no warn" "grep -qF 'waits=[ok]' <<< \"\$O\" && ! grep -q '^warn:' <<< \"\$O\""
perl -MJSON::PP -0777 -i -pe 'my $j = decode_json($_); $j->{LOOP_PHONE_WAIT_MS} = "9000000"; $j->{LOOP_STALL} = "600"; $_ = JSON::PP->new->canonical->pretty->encode($j)' "$(sb d)/.autoloop.json"
O=$(ck)
want ".autoloop.json is read; _MS in ms; past LOOP_WAIT_MAX says wait-max" "grep -qF 'waits=[LOOP_PHONE_WAIT_MS=9000≥wait-max:7200]' <<< \"\$O\""
O=$(LOOP_WAIT_MAX=10000 ck)
want "the process env wins over the file" "grep -qF 'waits=[LOOP_PHONE_WAIT_MS=9000≥stall:600]' <<< \"\$O\""
echo '{"LOOP_STALL":"10000","LOOP_WAIT_MAX":"20000"}' > "$(sb d)/.autoloop/local.json"
O=$(ck)
want ".autoloop/local.json wins over .autoloop.json" "grep -qF 'waits=[ok]' <<< \"\$O\""
rm -f "$(sb d)/.autoloop/local.json"; git -C "$(sb d)" checkout -q -- .autoloop.json

echo "97 decide --stalled"
LOOP_ROOT=$(sb d) bash "$RR" decide --model fake --effort low --stalled 20990101-000000-implement > "$OUT/d1.out" 2>&1; R=$?
want "no tail file → exit 2" "[ $R = 2 ] && has '$OUT/d1.out' 'no tail file'"
LOOP_ROOT=$(sb d) bash "$RR" implement --model fake --effort low --stalled x > "$OUT/d2.out" 2>&1; R=$?
want "--stalled on implement → exit 2" "[ $R = 2 ] && has '$OUT/d2.out' 'decide rounds only'"
mkdir -p "$(sb d)/.autoloop/logs"; echo "stalled: test" > "$(sb d)/.autoloop/logs/20990101-000000-implement.tail.txt"
FAKE_CLAUDE_PROMPT=$OUT/d3.prompt FAKE_CLAUDE_SLEEP=1 SHELL=/bin/zsh LOOP_ROOT=$(sb d) bash "$RR" decide --model fake --effort low --stalled 20990101-000000-implement > "$OUT/d3.out" 2>&1; R=$?
want "decide --stalled runs (exit 0, CONTINUE, item=-)" "[ $R = 0 ] && grep -q 'item=- .*LOOP-STATUS: CONTINUE' '$OUT/d3.out'"
want "prompt is decide.md with STALLED-CASE: <abs tail path> as its last line" \
  "head -1 '$OUT/d3.prompt' | grep -q '決策輪' && [ \"\$(tail -1 '$OUT/d3.prompt')\" = 'STALLED-CASE: $(sb d)/.autoloop/logs/20990101-000000-implement.tail.txt' ]"
FAKE_CLAUDE_PROMPT=$OUT/d4.prompt FAKE_CLAUDE_SLEEP=1 SHELL=/bin/bash LOOP_ROOT=$(sb d) bash "$RR" decide --model fake --effort low > "$OUT/d4.out" 2>&1
want "a plain decide round has no STALLED-CASE line at the end" "! tail -1 '$OUT/d4.prompt' | grep -q '^STALLED-CASE:'"
echo "124 the worker is told its Bash tool's shell"
want "SHELL=/bin/zsh → a BASH-SHELL: zsh line naming word splitting and the script rule, before STALLED-CASE" \
  "grep -q '^BASH-SHELL: zsh — .*不會照空白拆成多個字.*「背景程序與腳本」' '$OUT/d3.prompt' && [ \"\$(grep -n '^BASH-SHELL:' '$OUT/d3.prompt' | cut -d: -f1)\" -lt \"\$(grep -n '^STALLED-CASE:' '$OUT/d3.prompt' | cut -d: -f1)\" ]"
want "… and the started line says shell=zsh" "grep -q 'round started: .* shell=zsh session=' '$OUT/d3.out'"
want "SHELL=/bin/bash → BASH-SHELL: bash as the last line, started line shell=bash" "[ \"\$(tail -1 '$OUT/d4.prompt')\" = 'BASH-SHELL: bash' ] && grep -q ' shell=bash session=' '$OUT/d4.out'"
FAKE_CLAUDE_PROMPT=$OUT/d5.prompt FAKE_CLAUDE_SLEEP=1 SHELL=/bin/zsh CLAUDE_CODE_SHELL=/bin/bash LOOP_ROOT=$(sb d) bash "$RR" decide --model fake --effort low > "$OUT/d5.out" 2>&1
want "CLAUDE_CODE_SHELL wins over SHELL" "grep -qx 'BASH-SHELL: bash' '$OUT/d5.prompt' && grep -q ' shell=bash session=' '$OUT/d5.out'"
FAKE_CLAUDE_PROMPT=$OUT/d6.prompt FAKE_CLAUDE_SLEEP=1 SHELL=/usr/local/bin/fish LOOP_ROOT=$(sb d) bash "$RR" decide --model fake --effort low > "$OUT/d6.out" 2>&1
want "another shell → BASH-SHELL: unknown (SHELL=…) telling it to check, shell=unknown" "grep -qF 'BASH-SHELL: unknown (SHELL=/usr/local/bin/fish) — 先跑 \`ps -p \$\$ -o comm=\`' '$OUT/d6.prompt' && grep -q ' shell=unknown session=' '$OUT/d6.out'"

wait
echo "94 stalled in a gate: summary and tail file say where"
A=$(summary a); TA=$(ls "$(sb a)"/.autoloop/logs/*-implement.tail.txt 2>/dev/null | head -1)
EA=$(( $(cat "$OUT/a.end") - T0 ))
want "exit 124 after ~60–80 s ($EA s)" "[ \"\$(cat '$OUT/a.rc')\" = 124 ] && [ $EA -ge 55 ] && [ $EA -le 90 ]"
want "summary: STALLED (no progress for 30s; …)" "grep -q 'LOOP-STATUS: STALLED (no progress for 30s; killed after' <<< \"\$A\""
want "summary names the gate call still running" "grep -qF 'last: Bash \"bash scripts/gate.sh slice\" (no result, running ' <<< \"\$A\""
want "summary carries load= and the tail path, and item=T-01" "grep -q 'load=[0-9]' <<< \"\$A\" && grep -q 'tail=.autoloop/logs/.*-implement.tail.txt)' <<< \"\$A\" && grep -q ' item=T-01 ' <<< \"\$A\""
want "tail file exists" "[ -f '$TA' ]"
want "tail: reason, item, load, machine, heartbeat none" "has '$TA' 'stalled: no progress for 30s' && has '$TA' 'item: T-01' && grep -q '^load (1m 5m 15m) at the kill: [0-9]' '$TA' && has '$TA' 'machine at the kill: slot=off' && has '$TA' 'wait heartbeat (LOOP_WAIT_BEAT): none'"
want "tail: the returned Read and the unfinished Bash (its result written at the kill does not count)" "grep -q '\[main\] Read: docs/progress/PLAN.md — returned' '$TA' && grep -q '\[main\] Bash: bash scripts/gate.sh slice — no result, running [0-9]*s at the kill' '$TA'"
want "tail: the worker's process tree (the sleep 300 it sat in)" "grep -A30 '^worker processes at the kill' '$TA' | grep -q 'sleep 300'"
want "tail: git status after the kill shows the half-done file" "grep -A5 '^git status --porcelain' '$TA' | grep -q '?? half.txt'"
want "no beat file or CPU ledger left" "! ls '$(sb a)'/.autoloop/wait-beat.* '$(sb a)'/.autoloop/cpu.* >/dev/null 2>&1"

echo "95 wait heartbeat"
want "beating for 100 s (> 3×stall) under wait-max 200 → not killed, CONTINUE" "[ \"\$(cat '$OUT/b.rc')\" = 0 ] && summary b | grep -q 'LOOP-STATUS: CONTINUE'"
want "started line prints wait-max=200s" "grep -q 'round started: .* stall=30s wait-max=200s ' '$OUT/b.out'"
want "no beat file left after a normal round" "! ls '$(sb b)'/.autoloop/wait-beat.* >/dev/null 2>&1"
EC=$(( $(cat "$OUT/c.end") - T0 ))
want "beating past wait-max 60 → killed anyway, exit 124 at ~65–100 s ($EC s)" "[ \"\$(cat '$OUT/c.rc')\" = 124 ] && [ $EC -ge 60 ] && [ $EC -le 110 ]"
want "summary says only wait heartbeats (LOOP_WAIT_MAX)" "summary c | grep -qF 'STALLED (no progress for 60s, only wait heartbeats (LOOP_WAIT_MAX); killed after'"
TC=$(ls "$(sb c)"/.autoloop/logs/*-implement.tail.txt 2>/dev/null | head -1)
want "tail: the heartbeat's age and text; no transcript found" "grep -q '^wait heartbeat (LOOP_WAIT_BEAT): [0-9]*s ago: waiting for load' '$TC' && has '$TC' 'no transcript found'"
LOOP_ROOT=$(sb a) bash "$RR" implement --model fake --effort low --stall 30 --wait-max 10 > "$OUT/e.out" 2>&1 & PE=$!
sleep 3; kill $PE 2>/dev/null; wait $PE 2>/dev/null
want "wait-max below the stall window is raised to it" "grep -q 'stall=30s wait-max=30s ' '$OUT/e.out'"
LOOP_ROOT=$(sb a) bash "$RR" implement --model fake --effort low --stall 3x > "$OUT/f.out" 2>&1; R=$?
want "a stall that is not whole seconds → exit 2" "[ $R = 2 ] && has '$OUT/f.out' 'whole seconds'"

echo "108 time checkpoints: wait-long and the round cap"
T1=$(date +%s)
( cd "$(sb e)" && FAKE_CLAUDE_BEAT=5 FAKE_CLAUDE_SLEEP=300 FAKE_CLAUDE_ENV=$OUT/g.env LOOP_ROOT=$(sb e) \
    bash "$RR" implement --model fake --effort low --stall 30 --wait-max 600 --round-max 40 > "$OUT/g.out" 2>&1; echo $? > "$OUT/g.rc"; date +%s > "$OUT/g.end" ) &
O=$(cd "$(sb e)" && LOOP_ROOT=$(sb e) bash "$RR" wait-long --soft 8 --poll 1); R=$?; EW=$(( $(date +%s) - T1 ))
want "wait-long wakes once the implement round has run --soft 8 s ($EW s)" "[ $R = 0 ] && [ $EW -ge 8 ] && [ $EW -le 20 ] && grep -q '^wait-long: over 0min — running implement' <<< \"\$O\""
want "the worker got LOOP_ROUND_START and LOOP_ROUND_SOFT (60 min default)" "grep -qE '^start=[0-9]+ soft=60$' '$OUT/g.env'"
want "the worker got LOOP_ROUND_BASE = HEAD at the round's start" "grep -qx \"base=\$(git -C '$(sb e)' rev-parse HEAD)\" '$OUT/g.env'"
want "started line prints soft and cap" "grep -q 'soft=3600s cap=40s ' '$OUT/g.out'"
wait
EG=$(( $(cat "$OUT/g.end") - T1 ))
want "a busy round past the cap is killed, exit 124 at ~40–70 s ($EG s)" "[ \"\$(cat '$OUT/g.rc')\" = 124 ] && [ $EG -ge 40 ] && [ $EG -le 75 ]"
want "summary names the round cap" "summary g | grep -qF 'STALLED (over the round cap LOOP_ROUND_MAX'"
O=$(cd "$(sb e)" && LOOP_ROOT=$(sb e) bash "$RR" wait-long --soft 8 --poll 1); R=$?
want "wait-long with no round: exit 3" "[ $R = 3 ] && [ \"\$O\" = 'wait-long: no round running' ]"
O=$(cd "$(sb e)" && LOOP_ROUND_SOFT=0 LOOP_ROOT=$(sb e) bash "$RR" wait-long); R=$?
want "LOOP_ROUND_SOFT=0: wait-long is off, exit 3" "[ $R = 3 ] && grep -q 'off' <<< \"\$O\""
LOOP_ROOT=$(sb e) bash "$RR" implement --model fake --effort low --round-max 1m > "$OUT/h.out" 2>&1; R=$?
want "a round cap that is not whole seconds → exit 2" "[ $R = 2 ] && has '$OUT/h.out' 'whole seconds'"
pkill -9 -f "fake-claude.sh" 2>/dev/null

echo "112 context checkpoints: the worker gets its window size and threshold"
E=$(sb e)
( cd "$E" && FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_CTXWIN=200000 FAKE_CLAUDE_ENV=$OUT/i1.env LOOP_ROOT=$E bash "$RR" implement --model fake --effort low > "$OUT/i1.out" 2>&1 )
want "first round of a model: no window yet, threshold 40 by default" "grep -qx 'ctxwin= workerctx=40' '$OUT/i1.env' && grep -q 'ctx-window=? worker-ctx=40% ' '$OUT/i1.out'"
want "the result's contextWindow for --model is remembered, not the subagent's" "grep -qx 'fake 200000' '$E/.autoloop/ctx-window'"
( cd "$E" && FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_ENV=$OUT/i2.env LOOP_WORKER_CTX=55 LOOP_ROOT=$E bash "$RR" implement --model fake --effort low > "$OUT/i2.out" 2>&1 )
want "next round of the same model gets LOOP_CTX_WINDOW and LOOP_WORKER_CTX" "grep -qx 'ctxwin=200000 workerctx=55' '$OUT/i2.env' && grep -q 'ctx-window=200000 worker-ctx=55% ' '$OUT/i2.out'"
want "a round whose JSON has no modelUsage keeps the remembered window" "grep -qx 'fake 200000' '$E/.autoloop/ctx-window'"
( cd "$E" && FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_ENV=$OUT/i3.env LOOP_CTX_WINDOW=500000 LOOP_ROOT=$E bash "$RR" implement --model fake --effort low > "$OUT/i3.out" 2>&1 )
want "the user's LOOP_CTX_WINDOW wins" "grep -qx 'ctxwin=500000 workerctx=40' '$OUT/i3.env'"
( cd "$E" && FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_CTXWIN=300000 FAKE_CLAUDE_CTXKEY=claude-fake-9 LOOP_ROOT=$E bash "$RR" implement --model fake --effort low > "$OUT/i4.out" 2>&1 )
want "an alias: the entry that read the most input, replacing the old line" "[ \"\$(grep -c '^fake ' '$E/.autoloop/ctx-window')\" = 1 ] && grep -qx 'fake 300000' '$E/.autoloop/ctx-window'"
( cd "$E" && FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_ENV=$OUT/i5.env LOOP_ROOT=$E bash "$RR" implement --model other --effort low > "$OUT/i5.out" 2>&1 )
want "another model has no window yet" "grep -qx 'ctxwin= workerctx=40' '$OUT/i5.env'"
LOOP_WORKER_CTX=4x LOOP_ROOT=$E bash "$RR" implement --model fake --effort low > "$OUT/i6.out" 2>&1; R=$?
want "LOOP_WORKER_CTX that is not a percentage → exit 2" "[ $R = 2 ] && has '$OUT/i6.out' 'LOOP_WORKER_CTX must be a percentage'"
# ctx-usage.sh as a worker runs it: its transcript under CLAUDE_CONFIG_DIR, found by the session id
CU=$REPO/skills/autoloop/assets/ctx-usage.sh; TID=ctx-probe-$TS
TD=$CLAUDE_CONFIG_DIR/projects/$(cd "$E" && pwd -P | sed 's#[/.]#-#g'); mkdir -p "$TD"
printf '{"type":"user","message":{"content":"go"}}\n' > "$TD/$TID.jsonl"
O=$(cd "$E" && CLAUDE_CODE_SESSION_ID=$TID LOOP_CTX_WINDOW=200000 bash "$CU" 40)
want "first tool call (no usage written yet): over=unknown" "grep -q 'pct=? over=unknown' <<< \"\$O\""
printf '{"type":"assistant","message":{"model":"fake","usage":{"input_tokens":2,"cache_read_input_tokens":70000,"cache_creation_input_tokens":8000}}}\n' >> "$TD/$TID.jsonl"
O=$(cd "$E" && CLAUDE_CODE_SESSION_ID=$TID LOOP_CTX_WINDOW=200000 bash "$CU" 40)
want "78002 of 200000 is 39%: under 40" "grep -q '^ctx=78002 window=200000 pct=39 over=no ' <<< \"\$O\""
O=$(cd "$E" && CLAUDE_CODE_SESSION_ID=$TID LOOP_CTX_WINDOW=150000 bash "$CU" 40)
want "78002 of 150000 is 52%: over 40" "grep -q 'pct=52 over=yes ' <<< \"\$O\""
O=$(cd "$E" && CLAUDE_CODE_SESSION_ID=$TID bash "$CU" 40)
want "no window: tokens only, over=unknown" "grep -q '^ctx=78002 window=? pct=? over=unknown' <<< \"\$O\""

echo
echo "passed=$PASS failed=$FAIL   (outputs in $OUT; tests/loop/sandbox.sh --clean removes the sandboxes)"
[ "$FAIL" = 0 ]
