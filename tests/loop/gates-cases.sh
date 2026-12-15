#!/bin/bash
# gates-cases.sh — script-layer cases 86, 103, 107 and 113 of tests/loop/CASES.md (`run-round.sh gates`, and the
# machine slot a due load-sensitive gate tier takes), automated.
# Builds throwaway git repos under .sandbox/gates-<ts>/ (no skill install needed: `gates` needs no
# marker), records and queries passes, and checks the tree hash ignores what it should and nothing
# else; `gates run` runs a gate only when this code tree has no pass for it. Never calls claude. Exit 0 = all passed.
#
#   tests/loop/gates-cases.sh            # a few seconds
#   tests/loop/sandbox.sh --clean        # afterwards, removes the sandboxes it made
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
export CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh   # never the real claude: the suite must not depend on what this machine has installed
RR=$REPO/skills/autoloop/assets/run-round.sh
TS=$(date +%Y%m%d-%H%M%S)
BASE=$REPO/.sandbox/gates-$TS
unset LOOP_GATE_IGNORE LOOP_GATE_REUSE_MAX LOOP_GATE_EXCLUSIVE LOOP_QUEUE_MODE CLAUDE_CODE_SESSION_ID
FAIL=0; PASS=0
ok()   { PASS=$(( PASS + 1 )); echo "  ok   $1"; }
bad()  { FAIL=$(( FAIL + 1 )); echo "  FAIL $1"; }
want() { if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }   # want "<label>" "<test expression>"

mkrepo() {  # mkrepo <name>: a committed repo with src/, docs/, artifacts/ and .autoloop/ ignored
  local d=$BASE/$1; mkdir -p "$d/src" "$d/docs" "$d/artifacts" && cd "$d" || exit 1
  git init -q; printf '.autoloop/\nbuild/\n' > .gitignore
  echo a > src/a; echo d > docs/d; echo e > artifacts/e
  git add -A; git -c user.name=t -c user.email=t@l commit -qm init
}
tree()   { bash "$RR" gates | sed -n 's/^gates: tree=\([0-9a-f]*\) .*/\1/p'; }
passes() { bash "$RR" gates | sed -n 's/^pass: \([^ ]*\).*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }

echo "== 86 gates: ledger and code tree"
mkrepo a
OUT=$(bash "$RR" gates); RC=$?
want "fresh repo: exit 0" "[ $RC -eq 0 ]"
want "fresh repo: header" "echo \"\$OUT\" | head -1 | grep -qE '^gates: tree=[0-9a-f]{40} ignore=docs max=24h$'"
want "fresh repo: pass: none" "[ \"\$(echo \"\$OUT\" | sed -n 2p)\" = 'pass: none' ]"
T0=$(tree)
OUT=$(bash "$RR" gates run slice --note T-01 -- bash -c 'echo ran >> "$0"' "$BASE/a.ran"); RC=$?
want "run: command ran once, exit 0" "[ $RC -eq 0 ] && [ \"\$(cat $BASE/a.ran)\" = ran ]"
want "run: announced and recorded" "echo \"\$OUT\" | grep -q \"^gates: run slice tree=$T0: bash -c\" && echo \"\$OUT\" | tail -1 | grep -qx \"gates: recorded slice tree=$T0\""
want "run: listed with note and command" "bash \"$RR\" gates | grep -qE '^pass: slice at=[0-9TZ:-]+ age=0m note=T-01 \| bash -c echo ran'"
OUT=$(bash "$RR" gates run slice --note T-02 -- bash -c 'echo ran >> "$0"' "$BASE/a.ran"); RC=$?
want "same tree: reuse, command not run, exit 0" "[ $RC -eq 0 ] && [ \"\$(wc -l < $BASE/a.ran | tr -d ' ')\" = 1 ] && echo \"\$OUT\" | grep -q '^gates: reuse slice — slice passed on this code tree at=.* note=T-01 | bash -c echo ran.*; not running: bash -c'"
want "reuse is not recorded again" "[ \"\$(wc -l < .autoloop/gates.log | tr -d ' ')\" = 1 ]"
want "docs edit keeps the tree" "echo x >> docs/d; [ \"\$(tree)\" = $T0 ] && [ \"\$(passes)\" = slice ]"
want "new docs file keeps the tree" "echo n > docs/new.md; [ \"\$(tree)\" = $T0 ]"
want "STOP and .loop.lock do not count" "touch STOP; echo pid=1 > .loop.lock; [ \"\$(tree)\" = $T0 ]"
want "ignored file does not count" "mkdir -p build; echo o > build/out; [ \"\$(tree)\" = $T0 ]"
want "a docs commit keeps the tree" "git add docs; git -c user.name=t -c user.email=t@l commit -qm docs; [ \"\$(tree)\" = $T0 ]"
want "code edit changes the tree, pass gone" "echo b >> src/a; [ \"\$(tree)\" != $T0 ] && [ \"\$(passes)\" = none ]"
OUT=$(bash "$RR" gates run slice -- bash -c 'echo ran >> "$0"' "$BASE/a.ran")
want "changed code: runs again" "[ \"\$(wc -l < $BASE/a.ran | tr -d ' ')\" = 2 ] && echo \"\$OUT\" | tail -1 | grep -q '^gates: recorded slice'"
T1=$(tree)
OUT=$(bash "$RR" gates run unit -- sh -c 'exit 3'); RC=$?
want "FAIL: exit code passed through, not recorded" "[ $RC -eq 3 ] && echo \"\$OUT\" | tail -1 | grep -qx 'gates: unit FAIL (exit 3), not recorded' && ! grep -q ' unit ' .autoloop/gates.log"
OUT=$(bash "$RR" gates run fmt -- bash -c 'echo f >> src/a'); RC=$?
want "gate that changes the code: exit 0, not recorded" "[ $RC -eq 0 ] && echo \"\$OUT\" | tail -1 | grep -q '^gates: fmt passed but not recorded — the gate changed the code tree' && ! grep -q ' fmt ' .autoloop/gates.log"
git checkout -q src/a; echo b >> src/a
want "back on T1" "[ \"\$(tree)\" = $T1 ]"
bash "$RR" gates run milestone --note M -- true >/dev/null
OUT=$(bash "$RR" gates run lint --covered-by milestone,full -- bash -c 'echo ran >> "$0"' "$BASE/lint.ran")
want "--covered-by: a covering pass is reused" "[ ! -e $BASE/lint.ran ] && echo \"\$OUT\" | grep -q '^gates: reuse lint — milestone passed'"
OUT=$(bash "$RR" gates run lint --covered-by full -- true)
want "--covered-by without that tier passing: runs" "echo \"\$OUT\" | tail -1 | grep -q '^gates: recorded lint'"
want "evidence edit changes the tree by default" "echo e2 >> artifacts/e; [ \"\$(tree)\" != $T1 ]"
want "LOOP_GATE_IGNORE leaves evidence out" "[ \"\$(LOOP_GATE_IGNORE='docs artifacts' bash \"$RR\" gates | sed -n 's/^gates: tree=\([0-9a-f]*\) .*/\1/p')\" = \"\$(git checkout -q artifacts; LOOP_GATE_IGNORE='docs artifacts' bash \"$RR\" gates | sed -n 's/^gates: tree=\([0-9a-f]*\) .*/\1/p')\" ]"
want "LOOP_GATE_IGNORE shows in the header" "LOOP_GATE_IGNORE='docs artifacts' bash \"$RR\" gates | head -1 | grep -q 'ignore=docs artifacts max='"
want "untracked code file changes the tree" "echo c > src/c; [ \"\$(tree)\" != $T1 ]"
want "back to the first passed code: its pass returns" "rm src/c; git checkout -q src/a; [ \"\$(tree)\" = $T0 ] && [ \"\$(passes)\" = slice ]"
sleep 1; bash "$RR" gates run full -- true >/dev/null
want "latest pass per tier, newest first" "[ \"\$(passes)\" = 'full slice' ]"
# expiry: rewrite every epoch to 25 h ago
OLD=$(( $(date +%s) - 25 * 3600 ))
perl -pi -e 's/^(\S+ \S+) \d+ /$1 '"$OLD"' /' .autoloop/gates.log
want "older than 24 h: pass: none" "[ \"\$(passes)\" = none ]"
want "older than 24 h: run runs" "bash \"$RR\" gates run slice -- true | tail -1 | grep -q '^gates: recorded slice'"
perl -pi -e 's/^(\S+ \S+) \d+ /$1 '"$OLD"' /' .autoloop/gates.log
want "LOOP_GATE_REUSE_MAX=26 brings them back" "[ \"\$(LOOP_GATE_REUSE_MAX=26 bash \"$RR\" gates | sed -n 's/^pass: \([^ ]*\).*/\1/p' | sort | tr '\n' ' ')\" = 'full slice ' ]"
want "bad LOOP_GATE_REUSE_MAX: exit 2" "LOOP_GATE_REUSE_MAX=1.5 bash \"$RR\" gates >/dev/null 2>&1; [ \$? -eq 2 ]"
LOG=$(cat .autoloop/gates.log)
badcall() {  # badcall <label> <args…>: exit 2, nothing run, ledger unchanged
  local label=$1; shift; rm -f "$BASE/bad.ran"
  bash "$RR" gates "$@" >/dev/null 2>&1; local rc=$?
  if [ $rc -eq 2 ] && [ ! -e "$BASE/bad.ran" ] && [ "$(cat .autoloop/gates.log)" = "$LOG" ]; then ok "bad call ($label): exit 2"; else bad "bad call ($label): rc=$rc"; fi
}
T="$BASE/bad.ran"
badcall "tier with a space" run 'a b' -- touch "$T"
badcall "two tiers" run a,b -- touch "$T"
badcall "no --" run slice touch "$T"
badcall "nothing after --" run slice --
badcall "run alone" run
badcall "pass is gone" pass slice
badcall "covered-by with a space" run slice --covered-by 'x y' -- touch "$T"
badcall "unknown option" run slice --bogus -- touch "$T"
want "note newlines flattened" "bash \"$RR\" gates run nl --note \"\$(printf 'x\ny')\" -- true >/dev/null; tail -1 .autoloop/gates.log | grep -q ' nl [0-9]* [0-9TZ:-]* x y | true$'"
# the real index and HEAD are untouched, staged work stays staged
echo s > src/staged; git add src/staged; echo u >> src/a
H=$(git rev-parse HEAD); ST=$(git status --porcelain)
bash "$RR" gates >/dev/null; bash "$RR" gates run slice -- true >/dev/null
want "index, HEAD and status unchanged" "[ \"\$(git rev-parse HEAD)\" = $H ] && [ \"\$(git status --porcelain)\" = \"\$ST\" ]"
want "staged + unstaged code both count" "T2=\$(tree); git stash -q; [ \"\$(tree)\" != \"\$T2\" ]; R=\$?; git stash pop -q; [ \$R -eq 0 ]"
want "no temp index left behind" "! ls \"\${TMPDIR:-/tmp}\"/autoloop-index.* >/dev/null 2>&1"
# STOP, hold and a missing marker do not matter; .autoloop/ not ignored does
mkdir -p .autoloop; echo 'session=x' > .autoloop/hold
want "hold + STOP + no marker: still exit 0" "bash \"$RR\" gates >/dev/null 2>&1"
mkrepo b; git rm -q --cached .gitignore; rm .gitignore
want ".autoloop/ not ignored: exit 2" "bash \"$RR\" gates >/dev/null 2>&1; [ \$? -eq 2 ]"
mkdir -p "$BASE/c" && cd "$BASE/c" && git init -q && echo .autoloop/ > .gitignore && echo a > a
want "repo without commits: works" "bash \"$RR\" gates | head -1 | grep -qE '^gates: tree=[0-9a-f]{40} '"

echo "== 103 a due load-sensitive gate tier takes the machine alone"
mkrepo d
# mode comes from queue_mode: no PLAN file here, so it is LOOP_QUEUE_MODE/shared plus gate_due
mode() { LOOP_ROOT=$PWD bash "$RR" check 2>/dev/null | sed -nE 's/.*machine=\[mode:([^ ]*) gate:([^ ]*).*/\1 \2/p'; }
want "no declaration: shared, no gate" "[ \"\$(mode)\" = 'shared none' ]"
want "declared but never run: exclusive" "[ \"\$(LOOP_GATE_EXCLUSIVE=full mode)\" = 'exclusive full:never' ]"
want "a tier nobody declared is ignored" "[ \"\$(LOOP_GATE_EXCLUSIVE=other mode)\" = 'exclusive other:never' ] && [ \"\$(mode)\" = 'shared none' ]"
bash "$RR" gates run full -- true >/dev/null
want "passed on this tree: shared again (gates would reuse)" "[ \"\$(LOOP_GATE_EXCLUSIVE=full mode)\" = 'shared none' ]"
want "LOOP_QUEUE_MODE=off is never raised" "[ \"\$(LOOP_GATE_EXCLUSIVE=full LOOP_QUEUE_MODE=off mode)\" = 'off none' ]"
EP=$(( $(date +%s) - 30 * 3600 ))   # the same pass, 30 h ago: too old to reuse, so the gate would run
perl -pi -e "s/^(\S+ full) \d+ /\$1 $EP /" .autoloop/gates.log
want "30 h old pass on this same code tree: not due (nothing changed)" "[ \"\$(LOOP_GATE_EXCLUSIVE=full mode)\" = 'shared none' ]"
echo a2 > src/a; git add -A; git -c user.name=t -c user.email=t@l commit -qm a2
want "30 h old pass, code changed since: due by age, exclusive" "[ \"\$(LOOP_GATE_EXCLUSIVE=full mode)\" = 'exclusive full:age=30h' ]"
want "a wider window of its own keeps it shared" "[ \"\$(LOOP_GATE_EXCLUSIVE=full:48h mode)\" = 'shared none' ]"
want "LOOP_GATE_REUSE_MAX is the default window" "[ \"\$(LOOP_GATE_EXCLUSIVE=full LOOP_GATE_REUSE_MAX=48 mode)\" = 'shared none' ]"
# slices: commits since that pass, with an age threshold that is not reached
perl -pi -e "s/^(\S+ full) \d+ /\$1 $(date +%s) /" .autoloop/gates.log
echo b > src/b; git add -A; git -c user.name=t -c user.email=t@l commit -qm s1
want "1 commit since, threshold 2: shared" "[ \"\$(LOOP_GATE_EXCLUSIVE=full:999h:2 mode)\" = 'shared none' ]"
echo c > src/c; git add -A; git -c user.name=t -c user.email=t@l commit -qm s2
want "2 commits since, threshold 2: due by slices" "[ \"\$(LOOP_GATE_EXCLUSIVE=full:999h:2 mode)\" = 'exclusive full:slices=2' ]"
want "thresholds in either order" "[ \"\$(LOOP_GATE_EXCLUSIVE=full:2:999h mode)\" = 'exclusive full:slices=2' ]"
sleep 1   # rev-list --since is per second: keep s2 out of the second this pass is recorded in
bash "$RR" gates run slice:lint -- true >/dev/null
echo z > src/z; git add -A; git -c user.name=t -c user.email=t@l commit -qm s3
want "a tier name with a colon still parses" "[ \"\$(LOOP_GATE_EXCLUSIVE=slice:lint:999h:2 mode)\" = 'shared none' ] && [ \"\$(LOOP_GATE_EXCLUSIVE=slice:lint:999h:1 mode)\" = 'exclusive slice:lint:slices=1' ]"
want "several tiers: the first due one is named" "[ \"\$(LOOP_GATE_EXCLUSIVE='full:48h other' mode)\" = 'exclusive other:never' ]"
want "no gates.log at all: declared tier is due" "rm -f .autoloop/gates.log; [ \"\$(LOOP_GATE_EXCLUSIVE=full mode)\" = 'exclusive full:never' ]"


echo "== 107 gates due: the periodic check runs only on changed code"
mkrepo e
OUT=$(bash "$RR" gates due full); RC=$?
want "never passed: due" "[ $RC -eq 0 ] && [ \"\$OUT\" = 'gates: due full never' ]"
bash "$RR" gates run full -- true >/dev/null
OUT=$(bash "$RR" gates due full); RC=$?
want "just passed on this tree: not due" "[ $RC -eq 1 ] && echo \"\$OUT\" | grep -q '^gates: not due full'"
perl -pi -e "s/^(\S+ full) \d+ /\$1 $(( $(date +%s) - 30 * 3600 )) /" .autoloop/gates.log
want "30 h old, same code tree: still not due" "bash \"$RR\" gates due full >/dev/null; [ \$? -eq 1 ]"
echo a3 > src/a
OUT=$(bash "$RR" gates due full); RC=$?
want "30 h old, code changed (uncommitted counts too): due by age" "[ $RC -eq 0 ] && [ \"\$OUT\" = 'gates: due full age=30h' ]"
want "a 48h threshold: not due yet" "bash \"$RR\" gates due full 48h >/dev/null; [ \$? -eq 1 ]"
echo d2 > docs/d
want "only docs changed: the code tree is the same" "git checkout -q src/a; bash \"$RR\" gates due full >/dev/null; [ \$? -eq 1 ]"
want "bad threshold: exit 2" "bash \"$RR\" gates due full 24 >/dev/null 2>&1; [ \$? -eq 2 ]"

echo "== 113 one tier name, different commands (each item's own gate in a multi-item round)"
mkrepo m
bash "$RR" gates run gate --note T-01 -- bash -c 'echo 1 >> "$0"' "$BASE/m.ran" >/dev/null
OUT=$(bash "$RR" gates run gate --note T-01 -- bash -c 'echo 2 >> "$0"' "$BASE/m.ran"); RC=$?
want "same tier, another command on the same tree: runs and is recorded" "[ $RC -eq 0 ] && [ \"\$(tr -d '\n' < $BASE/m.ran)\" = 12 ] && echo \"\$OUT\" | tail -1 | grep -q '^gates: recorded gate'"
OUT=$(bash "$RR" gates run gate --note T-02 -- bash -c 'echo 1 >> "$0"' "$BASE/m.ran")
want "the first command again: reused (its own pass still counts)" "[ \"\$(tr -d '\n' < $BASE/m.ran)\" = 12 ] && echo \"\$OUT\" | grep -q '^gates: reuse gate — gate passed'"
bash "$RR" gates run full --note M -- true >/dev/null
OUT=$(bash "$RR" gates run gate --covered-by full -- bash -c 'echo 3 >> "$0"' "$BASE/m.ran")
want "a covering tier counts whatever it ran" "[ \"\$(tr -d '\n' < $BASE/m.ran)\" = 12 ] && echo \"\$OUT\" | grep -q '^gates: reuse gate — full passed'"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
