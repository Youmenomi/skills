#!/bin/bash
# rounds-cases.sh — script-layer cases 104, 105, 106, 109, 110, 114, 115, 116 and 120 of tests/loop/CASES.md (one round, several PLAN items),
# automated. 105: `check`'s next=/rounds=/machine=/res= from PLAN `- 同輪：` groups. 106: `run-round.sh items`
# (save / list / drop / commit / reset) in throwaway git repos. Never calls claude. Exit 0 = all passed.
#
#   tests/loop/rounds-cases.sh           # a few seconds
#   tests/loop/sandbox.sh --clean        # afterwards, removes the sandboxes it made
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
export CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh   # never the real claude: the suite must not depend on what this machine has installed
RR=$REPO/skills/autoloop/assets/run-round.sh
TS=$(date +%Y%m%d-%H%M%S)
BASE=$REPO/.sandbox/rounds-$TS
unset LOOP_QUEUE_MODE LOOP_QUEUE_RES LOOP_GATE_EXCLUSIVE LOOP_PLAN_FILE CLAUDE_CODE_SESSION_ID LOOP_PROFILE
FAIL=0; PASS=0
ok()   { PASS=$(( PASS + 1 )); echo "  ok   $1"; }
bad()  { FAIL=$(( FAIL + 1 )); echo "  FAIL $1"; }
want() { if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }
field() { bash "$RR" check | grep -oE "(^| )$1=(\[[^]]*\]|[^ ]+)" | sed "s/^ //; s/^$1=//"; }   # field <name>: one check field

echo "== 105 check: same-round groups"
bash "$REPO/tests/loop/sandbox.sh" "rounds-$TS-plan" >/dev/null || exit 1
cd "$REPO/.sandbox/rounds-$TS-plan" || exit 1
P=docs/progress/PLAN.md
plan() { printf '# PLAN\n\n' > $P; for x in "$@"; do printf '%b\n\n' "$x" >> $P; done; }   # plan "<item>" …: one item per argument
plan "### T-01 a — TODO" "### T-02 b — TODO" "### T-03 c — TODO" "### T-04 d — TODO"
want "no 同輪: one item per round" "[ \"\$(field next)\" = T-01 ] && [ \"\$(field rounds)\" = '[4: T-01 T-02 T-03 T-04]' ]"
plan "### T-01 a — TODO\n- 同輪：T-02、T-03" "### T-02 b — TODO\n- 同輪：T-01、T-03" "### T-03 c — TODO\n- 同輪：T-01、T-02" "### T-04 d — TODO"
want "group of three: next and rounds" "[ \"\$(field next)\" = T-01+T-02+T-03 ] && [ \"\$(field rounds)\" = '[2: T-01+T-02+T-03 T-04]' ]"
plan "### T-01 a — TODO" "### T-02 b — TODO\n- 同輪：T-01" "### T-03 c — TODO"
want "relation read both ways (only T-02 names T-01)" "[ \"\$(field next)\" = T-01+T-02 ]"
plan "### T-01 a — TODO\n- 同輪：T-03" "### T-02 b — TODO" "### T-03 c — TODO\n- 同輪：T-01"
want "member placed apart is not taken" "[ \"\$(field next)\" = T-01 ] && [ \"\$(field rounds)\" = '[3: T-01 T-02 T-03]' ]"
plan "### T-01 a — TODO\n- 同輪：T-02、T-03" "### T-02 b — DONE\n- 同輪：T-01、T-03" "### T-03 c — TODO\n- 同輪：T-01、T-02" "### T-04 d — TODO"
want "DONE member stepped over" "[ \"\$(field next)\" = T-01+T-03 ]"
plan "### T-01 a — DONE\n- 同輪：T-02" "### T-02 b — TODO\n- 同輪：T-01"
want "first member DONE: the rest is the round" "[ \"\$(field next)\" = T-02 ] && [ \"\$(field rounds)\" = '[1: T-02]' ]"
plan "### T-01 a — TODO\n- 同輪：T-02（同一個建置，不是 T-03）" "### T-02 b — TODO" "### T-03 c — TODO"
want "ID inside the note is not a member" "[ \"\$(field next)\" = T-01+T-02 ]"
plan "### T-01 a — TODO\n- 同輪：T-02\n- 獨占：手機" "### T-02 b [獨占] [獨占:平板] — TODO" "### T-03 c — TODO"
want "group mode: a member's [獨占] makes the round exclusive" "[[ \"\$(field machine)\" == '[mode:exclusive'* ]]"
want "group resources: the union" "[[ \"\$(field res)\" == *平板* ]] && [[ \"\$(field res)\" == *手機* ]]"
plan "### T-01 a — TODO\n- 同輪：T-02" "### T-02 b [共用] — TODO"
want "group mode shared when a member says so" "[[ \"\$(field machine)\" == '[mode:shared'* ]]"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED"
want "no TODO: next=none rounds=0" "[ \"\$(field next)\" = none ] && [ \"\$(field rounds)\" = '[0:]' ]"
plan "### T-01 a — TODO\n- 狀態：TODO" "### T-02 b\n- 狀態：TODO\n- 同輪：T-01" "### T-03 c — BLOCKED\n- 同輪：T-04" "### T-04 d — TODO"
want "status line items; BLOCKED head not a round" "[ \"\$(field next)\" = T-01+T-02 ] && [ \"\$(field rounds)\" = '[2: T-01+T-02 T-04]' ]"

echo "== 110 check: accept= (a DONE milestone without a report)"
plan "### T-01 a — DONE\n- 里程碑：M1 大廳｜完成後：驗收" "### T-02 b — TODO\n- 里程碑：M2 說明頁｜完成後：驗收、audit（範圍：說明頁）" "### T-03 c — TODO"
want "DONE milestone, no report: accept=T-01" "[ \"\$(field accept)\" = T-01 ]"
mkdir -p docs/progress/accept; echo r > docs/progress/accept/T-01.md
want "report there: accept=none (T-02 is not DONE)" "[ \"\$(field accept)\" = none ]"
plan "### T-01 a — DONE\n- 里程碑：M1" "### T-02 b — DONE\n- milestone: M2" "### T-03 c — TODO"
want "next DONE milestone without a report" "[ \"\$(field accept)\" = T-02 ]"
want "LOOP_ACCEPT_DIR moves the reports" "[ \"\$(LOOP_ACCEPT_DIR=elsewhere field accept)\" = T-01 ]"
rm -rf docs/progress/accept; plan "### T-01 a — DONE\n- 里程碑：M1" "### T-02 b — TODO"
OUTF=$BASE-accept.prompt; mkdir -p "$(dirname "$OUTF")"
O=$(CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_PROMPT=$OUTF LOOP_QUEUE_MODE=off bash "$RR" accept --model m --effort low 2>&1); R=$?
want "accept round runs: prompt is accept.md with ACCEPT-MILESTONE last" "[ $R = 0 ] && head -1 '$OUTF' | grep -q '驗收輪' && tail -1 '$OUTF' | grep -qx 'ACCEPT-MILESTONE: T-01'"
want "accept summary: role accept, item=T-01" "ls .autoloop/logs/*-accept.summary >/dev/null 2>&1 && grep -q ' accept m .* item=T-01 ' .autoloop/logs/*-accept.summary"
rm -rf docs/progress/accept; git checkout -q -- docs 2>/dev/null; git clean -qfd docs 2>/dev/null
plan "### T-01 a — TODO"
O=$(bash "$RR" accept --model m --effort low 2>&1); R=$?
want "accept with no milestone due: exit 2, says why, no lock left" "[ $R = 2 ] && grep -q 'no DONE milestone' <<< \"\$O\" && [ ! -e .autoloop/round.pid ]"
O=$(bash "$RR" implement --model m --effort low --milestone T-01 2>&1); R=$?
want "--milestone on implement: exit 2" "[ $R = 2 ] && grep -q 'accept rounds only' <<< \"\$O\""

echo "== 115 check: unblock= (BLOCKED only on PLAN items that are DONE)"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED\n- 阻擋：T-01（等它做完）" "### T-03 c — TODO"
want "blocked on a DONE item: unblock=T-02, next/rounds count it" "[ \"\$(field unblock)\" = T-02 ] && [ \"\$(field next)\" = T-02 ] && [ \"\$(field rounds)\" = '[2: T-02 T-03]' ]"
plan "### T-01 a — TODO" "### T-02 b — BLOCKED\n- 阻擋：T-01" "### T-03 c — TODO"
want "blocked on a TODO item: stays blocked" "[ \"\$(field unblock)\" = none ] && [ \"\$(field next)\" = T-01 ] && [ \"\$(field rounds)\" = '[2: T-01 T-03]' ]"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED\n- 阻擋：NU-12（等使用者決定）" "### T-03 c — TODO"
want "blocked on a NEEDS-USER item: stays blocked" "[ \"\$(field unblock)\" = none ] && [ \"\$(field next)\" = T-03 ]"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED\n- 阻擋：T-01、NU-12（前置 T-01 等它）" "### T-03 c — TODO"
want "a PLAN item and a NEEDS-USER item: stays blocked" "[ \"\$(field unblock)\" = none ]"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED\n- 阻擋：T-01、T-09（已刪）" "### T-03 c — TODO"
want "a name not in PLAN: stays blocked" "[ \"\$(field unblock)\" = none ]"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED\n- 阻擋：等使用者回覆素材" "### T-03 c — BLOCKED\n- 阻擋：外部服務還沒開"
want "no PLAN item named, or waiting on the user: stays blocked" "[ \"\$(field unblock)\" = none ] && [ \"\$(field next)\" = none ]"
plan "### T-01 a — DONE" "### T-02 b — DONE" "### T-03 c\n- 狀態：BLOCKED\n- blocked-by: T-01, T-02" "### T-04 d — BLOCKED\n- 阻擋：T-01\n- 同輪：T-05" "### T-05 e — TODO\n- 同輪：T-04"
want "status line, English field, several items; released item heads its group" "[ \"\$(field unblock)\" = T-03,T-04 ] && [ \"\$(field next)\" = T-03 ] && [ \"\$(field rounds)\" = '[2: T-03 T-04+T-05]' ]"
plan "### T-01 a — DONE" "### T-02 b — BLOCKED"
want "BLOCKED without a 阻擋 line: stays blocked" "[ \"\$(field unblock)\" = none ]"

echo "== 116 check: round-cost= (recent finished implement rounds)"
L=.autoloop/logs; rm -rf "$L"; mkdir -p "$L"
want "no logs: round-cost=none" "[ \"\$(field round-cost)\" = none ]"
sm() { printf '%s implement m exit=0 %ss queued=0s slot=shared res=none turns=9 cost=$%s is_error=false denials=0 subagents=[none] dirty=no item=T-01 killed=[] | LOOP-STATUS: %s\n' "$1" "$2" "$3" "$4" > "$L/$1-implement.summary"; }
sm 20260101-000001 600 2.00 'CONTINUE — T-01 done'
sm 20260101-000002 1200 4.00 'CONTINUE — T-02 done'
sm 20260101-000003 1800 6.00 'CONTINUE — T-03 done'
sm 20260101-000004 2400 8.00 'CONTINUE — T-04 done'
sm 20260101-000005 3000 10.00 'CONTINUE — T-05 done'
sm 20260101-000006 60 0.30 'CONTINUE — 已套用 NU-1，PLAN 沒有 TODO'
sm 20260101-000007 900 3.00 'ERROR — gate failed'
sm 20260101-000008 5 0 'STOPPED — STOP file'
printf 'x decide m exit=0 99999s queued=0s cost=$99 | LOOP-STATUS: CONTINUE — d\n' > "$L/20260101-000009-decide.summary"
want "five finished slices: n, p25, median (apply-only, ERROR, STOPPED, decide left out)" "[ \"\$(field round-cost)\" = '[n:5 p25:20min/\$4.00 median:30min/\$6.00]' ]"
for i in $(seq 10 34); do sm 20260102-0000$i 6000 50.00 'CONTINUE — big'; done
want "only the last 20 count" "[ \"\$(field round-cost)\" = '[n:20 p25:100min/\$50.00 median:100min/\$50.00]' ]"
rm -rf "$L"

echo "== 109 check: answered items are not pending"
printf '\n## 等你（不擋 loop）\n- [決定] NU-116 a：擋住 UI-79\n- [核准] 提案 UI-97 b：x\n- [目視] 看 c\n' >> docs/progress/STATUS.md
want "no hold: all pending" "[ \"\$(field pending)\" = 3 ] && [ \"\$(field answered)\" = 0 ]"
mkdir -p .autoloop; echo '{"by":"resolve","session":"x","at":"t","items":"NU-116 提案 UI-97 新需求A"}' > .autoloop/hold
want "hold items: answered ones leave pending" "[ \"\$(field pending)\" = 1 ] && [ \"\$(field answered)\" = 2 ]"
rm -f .autoloop/hold

echo "== 120 check: stale proposals stay pending"
ago() { perl -MPOSIX -e 'print strftime("%Y-%m-%d", localtime(time - $ARGV[0] * 86400))' "$1"; }   # ago <days>: that date
perl -0pi -e 's/\n## 等你.*//s' docs/progress/STATUS.md
printf '\n## 等你（不擋 loop）\n- [核准] 提案 UI-1 a：x｜提於 %s\n- [核准] 提案 UI-2 b：x｜提於 %s\n- [核准] 提案 UI-3 c：x｜提於 %s\n- [核准] 提案 UI-4 d：x｜提於切片 #12\n- [目視] 看 e｜%s\n\n## 擱置提案\n- [核准] 提案 UI-9 f：x｜提於 %s｜不核准 %s\n' \
  "$(ago 0)" "$(ago 6)" "$(ago 7)" "$(ago 30)" "$(ago 30)" "$(ago 1)" >> docs/progress/STATUS.md
want "TTL 7: only the 7-day-old one is stale, and it is still pending" "[ \"\$(field stale)\" = '[1: UI-3]' ] && [ \"\$(field pending)\" = 5 ]"
want "TTL 6: two stale" "[ \"\$(LOOP_PROPOSAL_TTL=6 field stale)\" = '[2: UI-2 UI-3]' ]"
want "TTL 0: off" "[ \"\$(LOOP_PROPOSAL_TTL=0 field stale)\" = '[0:]' ]"
mkdir -p .autoloop; echo '{"by":"resolve","session":"x","at":"t","items":"UI-3"}' > .autoloop/hold
want "answered in resolve: not stale" "[ \"\$(field stale)\" = '[0:]' ] && [ \"\$(field answered)\" = 1 ]"
rm -f .autoloop/hold
want "settings: TTL row says stale, not shelved" "bash \"$RR\" settings | grep -q 'LOOP_PROPOSAL_TTL | 7 | .* | 提案放幾天算逾期'"

echo "== 106 items: save, drop, commit"
mkrepo() {  # mkrepo <name>
  local d=$BASE/$1; mkdir -p "$d/src" && cd "$d" || exit 1
  git init -q; git config user.name t; git config user.email t@l; printf '.autoloop/\n' > .gitignore
  printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n' > src/a; echo b > src/b
  git add -A; git commit -qm init
}
IT() { bash "$RR" items "$@"; }
mkrepo a
sed -i '' 's/^2$/two/' src/a; echo new > src/n
OUT=$(IT save A -m "feat: A" -- src/a src/n); RC=$?
want "save A: exit 0, two files, staged" "[ $RC -eq 0 ] && echo \"\$OUT\" | grep -q 'files=2' && [ \"\$(git diff --cached --name-only | tr '\n' ' ')\" = 'src/a src/n ' ]"
sed -i '' 's/^8$/eight/' src/a; echo bb > src/b
IT save B -m "feat: B" -- src/a src/b >/dev/null
want "save B: only B's change in its patch" "grep -q '^+eight' .autoloop/items/02-B.patch && ! grep -q '^+two' .autoloop/items/02-B.patch"
want "list: two in order" "[ \"\$(IT list | grep -c '^item:')\" = 2 ] && IT list | head -1 | grep -q 'item: A '"
OUT=$(IT save C -m x -- src/b); RC=$?
want "save with nothing new: exit 3" "[ $RC -eq 3 ]"
want "review-package still sees everything since HEAD" "bash \"$RR\" review-package | grep -q 'files=3'"
sed -i '' 's/^5$/five/' src/a   # a review fix, not saved
OUT=$(IT commit); RC=$?
want "commit: two commits in order" "[ $RC -eq 0 ] && [ \"\$(git log --format=%s -2 | tr '\n' '|')\" = 'feat: B|feat: A|' ]"
want "commit A has A's change only" "git show HEAD~1:src/a | grep -qx two && git show HEAD~1:src/a | grep -qx 8 && git show HEAD~1:src/n | grep -qx new"
want "commit B adds B on top" "git show HEAD:src/a | grep -qx eight && git show HEAD:src/b | grep -qx bb"
want "the unsaved fix is left for the writer" "echo \"\$OUT\" | grep -q 'left in the working tree: 1 path' && git diff --name-only | grep -qx src/a && grep -qx five src/a"
want "records gone after commit" "[ \"\$(IT list)\" = 'items: none' ]"

mkrepo b
sed -i '' 's/^2$/two/' src/a; echo new > src/n; IT save A -m A -- src/a src/n >/dev/null
echo bb > src/b; IT save B -m B -- src/b >/dev/null
OUT=$(IT drop A); RC=$?
want "drop A: exit 0, its change gone from tree and index" "[ $RC -eq 0 ] && grep -qx 2 src/a && [ ! -e src/n ] && ! git diff --cached --name-only | grep -q 'src/[an]'"
want "drop A: B untouched and still saved" "grep -qx bb src/b && git diff --cached --name-only | grep -qx src/b && [ \"\$(IT list | grep -c '^item:')\" = 1 ]"
want "drop A: patch kept under dropped/" "ls .autoloop/items/dropped/*-01-A.patch >/dev/null 2>&1 && echo \"\$OUT\" | grep -q 'dropped A'"
want "drop unknown: exit 3" "IT drop Z >/dev/null; [ \$? -eq 3 ]"

mkrepo c
sed -i '' 's/^2$/two/' src/a; IT save A -m A -- src/a >/dev/null
sed -i '' 's/^two$/TWO/' src/a; IT save B -m B -- src/a >/dev/null
OUT=$(IT drop A); RC=$?
want "drop under a later item on the same line: exit 4, nothing changed" "[ $RC -eq 4 ] && grep -qx TWO src/a && [ \"\$(IT list | grep -c '^item:')\" = 2 ]"

mkrepo d
sed -i '' 's/^2$/two/' src/a; IT save A -m A -- src/a >/dev/null
echo bb > src/b; IT save B -m B -- src/b >/dev/null
git commit -qm "A by hand" -- src/a   # as after a hook refused items' message for A
OUT=$(IT commit); RC=$?
want "an item committed by hand is skipped, the rest committed" "[ $RC -eq 0 ] && echo \"\$OUT\" | grep -q 'A already committed' && [ \"\$(git log --format=%s -2 | tr '\n' '|')\" = 'B|A by hand|' ]"
want "reset: forgets records" "IT reset >/dev/null; [ \"\$(IT list)\" = 'items: none' ]"

echo "== 114 mode (LOOP_PROFILE) and the settings table"
bash "$REPO/tests/loop/sandbox.sh" "rounds-$TS-prof" >/dev/null || exit 1
cd "$REPO/.sandbox/rounds-$TS-prof" || exit 1
want "unset: profile=strict" "[ \"\$(field profile)\" = strict ]"
want "explore: profile=explore" "[ \"\$(LOOP_PROFILE=explore field profile)\" = explore ]"
want "other value: profile=invalid(...)" "[ \"\$(LOOP_PROFILE=fast field profile)\" = 'invalid(fast)' ]"
O=$(LOOP_PROFILE=fast bash "$RR" implement --model m --effort low 2>&1); R=$?
want "a round with another value: exit 2, no lock" "[ $R = 2 ] && grep -q 'LOOP_PROFILE must be strict or explore: fast' <<< \"\$O\" && [ ! -e .autoloop/round.pid ]"
PE=$BASE-prof.env
CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_ENV=$PE LOOP_QUEUE_MODE=off LOOP_PROFILE=explore bash "$RR" implement --model m --effort low > "$BASE-prof.out" 2>&1
want "the worker gets LOOP_PROFILE; the start line prints it" "grep -qx 'profile=explore' '$PE' && grep -q ' profile=explore ' '$BASE-prof.out'"
CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_ENV=$PE LOOP_QUEUE_MODE=off bash "$RR" implement --model m --effort low > /dev/null 2>&1
want "unset: the worker gets strict" "grep -qx 'profile=strict' '$PE'"
want "the worker gets LOOP_SESSION_ID = its --session-id, and LOOP_AGENT" "sed -n 5p '$PE' | grep -qE '^session=([0-9a-f-]{36}) arg=\\1 agent=claude$'"
CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_PROMPT=$BASE-note.prompt LOOP_QUEUE_MODE=off bash "$RR" implement --model m --effort low > /dev/null 2>&1
want "the agent's note follows the role prompt, then BASH-SHELL" "grep -q '^## agent 附註（Claude Code）' '$BASE-note.prompt' && [ \"\$(grep -n '^## agent 附註' '$BASE-note.prompt' | cut -d: -f1)\" -lt \"\$(grep -n '^BASH-SHELL:' '$BASE-note.prompt' | cut -d: -f1)\" ]"
O=$(LOOP_AGENT_IMPLEMENT=nope bash "$RR" implement --model m --effort low 2>&1); R=$?
want "an agent without an adapter: exit 2, no lock" "[ $R = 2 ] && grep -q 'no agent adapter' <<< \"\$O\" && [ ! -e .autoloop/round.pid ]"
O=$(LOOP_AGENT_IMPLEMENT=claude-ctx bash "$RR" check 2>&1); R=$?
want "a -ctx helper is not an adapter" "[ $R = 2 ] && grep -q 'no agent adapter' <<< \"\$O\""
echo x > work.txt
RP=$(LOOP_PROFILE=explore bash "$RR" review-package | sed -n 's/^review-package: wrote \([^ ]*\) .*/\1/p')
want "review package header says explore" "grep -q '^# Profile: explore — review as reviewer.md「探索模式」' '$RP'"
echo y >> work.txt
RP=$(bash "$RR" review-package | sed -n 's/^review-package: wrote \([^ ]*\) .*/\1/p')
want "review package header says strict" "grep -qx '# Profile: strict' '$RP'"
rm -f work.txt
ST=$(bash "$RR" settings); R=$?
want "settings: exit 0, header first" "[ $R = 0 ] && [ \"\$(echo \"\$ST\" | head -1)\" = '| 設定 | 值 | 來源 | 說明 |' ]"
want "settings: unset LOOP_PROFILE shows the default" "echo \"\$ST\" | grep -qx '| LOOP_PROFILE | strict | 預設 | 模式：strict 嚴謹、explore 探索 |'"
want "settings: fixed order (LOOP_PROFILE row 3, the two agents, then the implement model)" "[ \"\$(echo \"\$ST\" | sed -n 3p | cut -d'|' -f2)\" = ' LOOP_PROFILE ' ] && [ \"\$(echo \"\$ST\" | sed -n 4p | cut -d'|' -f2)\" = ' LOOP_AGENT_IMPLEMENT ' ] && [ \"\$(echo \"\$ST\" | sed -n 6p | cut -d'|' -f2)\" = ' LOOP_MODEL_IMPLEMENT ' ]"
want "settings: the agent defaults to agents/DEFAULT" "echo \"\$ST\" | grep -q '^| LOOP_AGENT_IMPLEMENT | claude | 預設 |'"
perl -MJSON::PP -0777 -i -pe '$j = decode_json($_); $j->{LOOP_PROFILE} = "explore"; $j->{LOOP_BUDGET} = "9"; $j->{LOOP_STALL} = "900"; $j->{LOOP_FOO} = "a|b"; $_ = JSON::PP->new->canonical->pretty->encode($j)' .autoloop.json
printf '{"LOOP_BUDGET":"12"}\n' > .autoloop/local.json
ST=$(bash "$RR" settings)
want "settings: read from .autoloop.json" "echo \"\$ST\" | grep -q '^| LOOP_PROFILE | explore | .autoloop.json |'"
want "settings: .autoloop/local.json wins over .autoloop.json" "echo \"\$ST\" | grep -q '^| LOOP_BUDGET | 12 | .autoloop/local.json |'"
want "settings: the repo's own LOOP_ key, pipe escaped" "echo \"\$ST\" | grep -qF '| LOOP_FOO | a\|b | .autoloop.json | 本 repo 自己的 |'"
want "settings: agents without files, allow rule, install state" "echo \"\$ST\" | grep -q '^| 子代理 reviewer | 沒有這個檔 |' && echo \"\$ST\" | grep -q '^| 允許規則 | 有 |' && echo \"\$ST\" | grep -q '^| 安裝狀態 .*，一致 |$'"
ST=$(LOOP_STALL=600 bash "$RR" settings)
want "settings: the environment wins over both files and says so" "echo \"\$ST\" | grep -q '^| LOOP_STALL | 600 | 環境變數 |' && echo \"\$ST\" | grep -q '^| LOOP_PROFILE | explore | .autoloop.json |'"
O=$(bash "$RR" check)
want "check: the runner exported what .autoloop.json says (LOOP_PROFILE → profile=)" "grep -q ' profile=explore ' <<< \"\$O\""
rm -f .autoloop/local.json; git checkout -q -- .autoloop.json
mkdir -p .claude/agents; printf -- '---\nname: reviewer\nmodel: m2\neffort: low\ntools: Read\n---\nbody\n' > .claude/agents/reviewer.md
want "settings: an agent's frontmatter" "bash \"$RR\" settings | grep -qx '| 子代理 reviewer | m2 / low | .claude/agents/reviewer.md | 工具：Read |'"
want "settings: extra arguments → exit 2" "bash \"$RR\" settings x >/dev/null 2>&1; [ \$? = 2 ]"

echo "== 132 worker sign-in: LOOP_WORKER_AUTH (fake claude prints what it got; no request is sent)"
plan "### T-01 a — TODO"; rm -f .autoloop/local.json
FK=$REPO/tests/loop/fake-claude.sh; AE=$BASE-authenv; mkdir -p "$(dirname "$AE")"
DESK="CLAUDE_BIN=$FK CLAUDE_CODE_ENTRYPOINT=claude-desktop ANTHROPIC_API_KEY=sk-fake ANTHROPIC_AUTH_TOKEN=tok-fake FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_AUTHENV=$AE LOOP_QUEUE_MODE=off"
wa() { env $DESK "$@" bash "$RR" check | grep -oE " worker-auth=[^ ]+" | sed "s/^ worker-auth=//"; }   # wa [VAR=v…]: check's worker-auth=
lastsum() { ls .autoloop/logs/*-implement.summary | tail -1 | xargs cat; }
rm -f "$AE"; O=$(env $DESK bash "$RR" implement --model m --effort low 2>&1); R=$?
want "inherit: the environment as it is (desktop entrypoint kept)" "[ $R = 0 ] && grep -qx 'entrypoint=claude-desktop key=set token=set' '$AE'"
want "inherit from the desktop app: billed to the login, summary auth=subscription" "lastsum | grep -q ' auth=subscription '"
want "check: worker-auth=inherit:subscription" "[ \"\$(wa)\" = inherit:subscription ]"
rm -f "$AE"; O=$(env $DESK LOOP_WORKER_AUTH=api-key bash "$RR" implement --model m --effort low 2>&1); R=$?
want "api-key: the entrypoint dropped, key and token kept" "[ $R = 0 ] && grep -qx 'entrypoint=unset key=set token=set' '$AE'"
want "api-key: summary auth=api-key" "lastsum | grep -q ' auth=api-key '"
want "check: worker-auth=api-key:api-key" "[ \"\$(wa LOOP_WORKER_AUTH=api-key)\" = api-key:api-key ]"
rm -f "$AE"; O=$(env $DESK LOOP_WORKER_AUTH=subscription bash "$RR" implement --model m --effort low 2>&1); R=$?
want "subscription: key and token dropped, entrypoint kept" "[ $R = 0 ] && grep -qx 'entrypoint=claude-desktop key= token=' '$AE'"
want "subscription: summary auth=subscription" "lastsum | grep -q ' auth=subscription '"
O=$(env $DESK ANTHROPIC_API_KEY= ANTHROPIC_AUTH_TOKEN= FAKE_CLAUDE_NOCRED=1 bash "$RR" implement --model m --effort low 2>&1)
want "no expiry field and no key in the worker's environment: auth=? (not read as the key)" "lastsum | grep -q ' auth=? '"
O=$(env $DESK LOOP_WORKER_AUTH=subscription FAKE_CLAUDE_NOCRED=1 bash "$RR" implement --model m --effort low 2>&1)
want "subscription mode drops the key, so a missing field is auth=? too" "lastsum | grep -q ' auth=? '"
rm -f "$AE"; O=$(env $DESK LOOP_WORKER_AUTH=api-key ANTHROPIC_API_KEY= bash "$RR" implement --model m --effort low 2>&1); R=$?
want "api-key and no key: exit 79, says why, no worker, no lock" "[ $R = 79 ] && grep -q 'no API key' <<< \"\$O\" && [ ! -e '$AE' ] && [ ! -e .autoloop/round.pid ]"
want "check: worker-auth=api-key:missing-key" "[ \"\$(wa LOOP_WORKER_AUTH=api-key ANTHROPIC_API_KEY=)\" = api-key:missing-key ]"
O=$(env $DESK LOOP_WORKER_AUTH=subscriptoin bash "$RR" implement --model m --effort low 2>&1); R=$?
want "a misspelt mode: exit 2, and check says invalid" "[ $R = 2 ] && grep -q 'LOOP_WORKER_AUTH must be' <<< \"\$O\" && [ \"\$(wa LOOP_WORKER_AUTH=subscriptoin)\" = 'invalid(subscriptoin)' ]"
echo '{"LOOP_WORKER_AUTH":"api-key"}' > .autoloop/local.json
want "the mode from .autoloop/local.json, and settings lists it" "[ \"\$(wa)\" = api-key:api-key ] && bash \"$RR\" settings | grep -q '^| LOOP_WORKER_AUTH | api-key | .autoloop/local.json |'"
rm -f .autoloop/local.json

echo "== 134 periodic full check: computed, reminded, run only on request (LOOP_GATE_PERIODIC)"
plan "### T-01 a [共用] — TODO\n- 獨占：手機"; git add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@l commit -qm p134 >/dev/null 2>&1
rm -f .autoloop/gates.log .autoloop/gates.skip
pf() { bash "$RR" check | grep -oE "periodic=\[[^]]*\]"; }
want "not set: periodic=[none]" "[ \"\$(pf)\" = 'periodic=[none]' ]"
export LOOP_GATE_PERIODIC=full:24h
want "never passed: due:never, shared" "[ \"\$(pf)\" = 'periodic=[tier:full due:never mode:shared]' ]"
want "LOOP_GATE_EXCLUSIVE names it: the periodic round is exclusive, a normal round is not raised" "[ \"\$(LOOP_GATE_EXCLUSIVE=full:24h pf)\" = 'periodic=[tier:full due:never mode:exclusive]' ] && [[ \"\$(LOOP_GATE_EXCLUSIVE=full:24h field machine)\" == '[mode:shared gate:none'* ]]"
bash "$RR" gates run full -- true >/dev/null 2>&1
want "passed on this tree: ok" "[ \"\$(pf)\" = 'periodic=[tier:full ok mode:shared]' ]"
echo x >> work.txt; git add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@l commit -qm code >/dev/null 2>&1
want "code changed, pass younger than 24h: ok" "[ \"\$(pf)\" = 'periodic=[tier:full ok mode:shared]' ]"
want "code changed, threshold 0h: due:age=0h" "[ \"\$(LOOP_GATE_PERIODIC=full:0h pf)\" = 'periodic=[tier:full due:age=0h mode:shared]' ]"
O=$(LOOP_GATE_PERIODIC=full:0h bash "$RR" gates skip 2>&1)
want "gates skip: this tree is skipped, not due any more" "grep -q 'skipped full' <<< \"\$O\" && [ \"\$(LOOP_GATE_PERIODIC=full:0h pf)\" = 'periodic=[tier:full ok mode:shared]' ]"
want "a skip is not a pass: gates run does not reuse it" "bash \"$RR\" gates run full -- echo ran 2>&1 | grep -q '^ran'"
echo y >> work.txt; git add -A >/dev/null 2>&1; git -c user.name=t -c user.email=t@l commit -qm code2 >/dev/null 2>&1
rm -f .autoloop/gates.log
want "after the skip the code changed again: due again (0h)" "[[ \"\$(LOOP_GATE_PERIODIC=full:0h pf)\" == 'periodic=[tier:full due:'* ]]"
want "bad value: invalid" "[ \"\$(LOOP_GATE_PERIODIC='full x' pf)\" = 'periodic=[invalid(full x)]' ]"
OUTF=$BASE-periodic.prompt
O=$(CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_PROMPT=$OUTF FAKE_CLAUDE_FDS=$OUTF.fds bash "$RR" implement --periodic --model m --effort low 2>&1); R=$?
want "implement --periodic: PERIODIC-GATE last, item=periodic:full" "[ $R = 0 ] && tail -1 '$OUTF' | grep -qx 'PERIODIC-GATE: full:24h' && grep -q ' item=periodic:full ' <<< \"\$O\""
want "the periodic round takes no PLAN item's resource" "grep -q 'res=none' <<< \"\$O\" && grep -qx 'res=' '$OUTF.fds'"
want "the periodic round exports LOOP_PERIODIC_GATE (the start script lets it start with no TODO)" "grep -qx 'periodic=full:24h' '$OUTF.fds'"
O=$(LOOP_PERIODIC_GATE=stray CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh FAKE_CLAUDE_SLEEP=1 FAKE_CLAUDE_FDS=$OUTF.fds2 bash "$RR" implement --model m --effort low 2>&1); R=$?
want "a normal round exports it empty, even with a stray value around" "[ $R = 0 ] && grep -qx 'periodic=' '$OUTF.fds2'"
O=$(LOOP_GATE_PERIODIC= bash "$RR" implement --periodic --model m --effort low 2>&1); R=$?
want "--periodic without LOOP_GATE_PERIODIC: exit 2, no lock" "[ $R = 2 ] && grep -q 'needs LOOP_GATE_PERIODIC' <<< \"\$O\" && [ ! -e .autoloop/round.pid ]"
O=$(bash "$RR" decide --periodic --model m --effort low 2>&1); R=$?
want "--periodic on decide: exit 2" "[ $R = 2 ] && grep -q 'implement rounds only' <<< \"\$O\""
unset LOOP_GATE_PERIODIC

echo "== 104 check: visual-qa follows the implement round (override kept; decide changes do not reach it)"
bash "$REPO/tests/loop/sandbox.sh" "rounds-$TS-vqa" >/dev/null || exit 1
cd "$REPO/.sandbox/rounds-$TS-vqa" || exit 1
ROLES="LOOP_MODEL_IMPLEMENT=claude-opus-5-5 LOOP_EFFORT_IMPLEMENT=high LOOP_MODEL_DECIDE=claude-fable-5-1 LOOP_EFFORT_DECIDE=high LOOP_MODEL_MAIN=claude-haiku-5-5 LOOP_EFFORT_MAIN=medium"
vf() { env $ROLES "$@" bash "$RR" check | grep -oE "(^| )$VF=(\[[^]]*\]|[^ ]+)" | sed "s/^ //; s/^$VF=//"; }   # VF=<field> vf [VAR=value …]
vqa() { mkdir -p .claude/agents; printf -- '---\nname: visual-qa\nmodel: %s\neffort: %s\ntools: Read\n---\nlook\n' "$1" "$2" > .claude/agents/visual-qa.md; }
rm -rf .claude/agents
VF=models; want "no visual-qa file, no override: models= does not list it" "[[ \"\$(vf)\" != *visual-qa* ]]"
vqa claude-opus-5-5 high
VF=agents; want "file on the implement values: agents=[ok]" "[ \"\$(vf)\" = '[ok]' ]"
want "only the decide round changes: visual-qa still ok" "[ \"\$(vf LOOP_MODEL_DECIDE=claude-fable-5-2 LOOP_EFFORT_DECIDE=xhigh)\" = '[ok]' ]"
want "implement effort changes: visual-qa:effort=high≠xhigh" "[ \"\$(vf LOOP_EFFORT_IMPLEMENT=xhigh)\" = '[visual-qa:effort=high≠xhigh]' ]"
vqa claude-fable-5-1 high
want "file on the old default (decide values): visual-qa:model=claude-fable-5-1≠claude-opus-5-5" "[ \"\$(vf)\" = '[visual-qa:model=claude-fable-5-1≠claude-opus-5-5]' ]"
want "kept by override (init's 維持 option): ok" "[ \"\$(vf LOOP_MODEL_VISUAL_QA=claude-fable-5-1 LOOP_EFFORT_VISUAL_QA=high)\" = '[ok]' ]"
VF=models; want "the override shows in models=" "[[ \"\$(vf LOOP_MODEL_VISUAL_QA=claude-fable-5-1)\" == *' visual-qa:claude-fable-5-1/high]' ]]"
VF=models; want "model-only override: effort comes from the implement round" "[[ \"\$(vf LOOP_MODEL_VISUAL_QA=x LOOP_EFFORT_IMPLEMENT=low)\" == *' visual-qa:x/low]' ]]"

echo
echo "passed=$PASS failed=$FAIL   (sandboxes under $REPO/.sandbox; tests/loop/sandbox.sh --clean removes them)"
[ "$FAIL" = 0 ]
