#!/bin/bash
# next-cases.sh — script-layer case 82 of tests/loop/CASES.md: `run-round.sh next`, the main session's
# decision table, automated. One sandbox (.sandbox/next-<ts>); every case sets up files (fake round
# summaries, NEEDS-USER items, STOP, hold, parked, main.json, a fake transcript for ctx=) and checks
# what `next` prints. Nothing calls claude. Exit 0 = all passed.
#
#   tests/loop/next-cases.sh            # a few seconds
#   tests/loop/sandbox.sh --clean       # afterwards, removes the sandbox it made
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd)
export CLAUDE_BIN=$REPO/tests/loop/fake-claude.sh   # never the real claude: the suite must not depend on what this machine has installed
TS=$(date +%Y%m%d-%H%M%S)
NAME=next-$TS
SB=$REPO/.sandbox/$NAME
export LOOP_MODEL_IMPLEMENT=m LOOP_EFFORT_IMPLEMENT=low LOOP_MODEL_DECIDE=m LOOP_EFFORT_DECIDE=low LOOP_MODEL_MAIN=m LOOP_EFFORT_MAIN=low
unset CLAUDE_CODE_SESSION_ID LOOP_PRODUCT_IDS LOOP_MAIN_CTX CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS CLAUDE_CODE_ENTRYPOINT LOOP_PROFILE
# sandbox.sh writes a new BUILD into the working copy, which would make every other sandbox's marker stale
# (and stop a /autoloop run being tested there): keep the old BUILD and give this sandbox the same one.
BUILDF=$REPO/skills/autoloop/assets/BUILD; OLDBUILD=$(cat "$BUILDF" 2>/dev/null)
"$REPO/tests/loop/sandbox.sh" "$NAME" >/dev/null || { echo "sandbox failed"; exit 1; }
if [ -n "$OLDBUILD" ]; then
  echo "$OLDBUILD" > "$BUILDF"
  perl -pi -e 's/"build":"[^"]*"/"build":"'"$OLDBUILD"'"/' "$SB/.autoloop/install.json"
  git -C "$SB" -c user.name=t -c user.email=t@l commit -qam "keep BUILD"
fi
cd "$SB" || exit 1
INSTALL_JSON=$(cat .autoloop/install.json)
BASE=$(git rev-parse HEAD)
RR=.claude/skills/autoloop/assets/run-round.sh
FAIL=0; PASS=0
ok()   { PASS=$(( PASS + 1 )); echo "  ok   $1"; }
bad()  { FAIL=$(( FAIL + 1 )); echo "  FAIL $1"; echo "$OUT" | sed 's/^/       | /'; }
want() { if eval "$2"; then ok "$1"; else bad "$1 — [$2]"; fi; }   # want "<label>" "<test on \$OUT>"
has()  { grep -qF -- "$1" <<< "$OUT"; }
line() { sed -n "s/^$1: //p" <<< "$OUT"; }

N=0
reset() {   # back to the committed sandbox, no autoloop state
  git reset -q --hard "$BASE" && git clean -qfd -e .claude/skills
  rm -rf .autoloop STOP; mkdir -p .autoloop/logs; N=0
  printf '%s\n' "$INSTALL_JSON" > .autoloop/install.json   # this machine's install state: not in git, so put it back
  unset CLAUDE_CODE_SESSION_ID LOOP_PRODUCT_IDS; export HOME=$REAL_HOME
}
REAL_HOME=$HOME
# sum <WORD> [key=value…]: a fake summary of the next round (names sort by time, so N keeps them ordered)
sum() {
  local w=$1; shift; N=$(( N + 1 ))
  local exit=0 dirty=no denials=0 queued=0s killed=0 role=implement item=T-01 tail=0 slot= res=none auth=? kv
  for kv in "$@"; do eval "local ${kv%%=*}=\"${kv#*=}\""; done
  echo "20990101-0000$(printf %02d $N) $role m exit=$exit 48s queued=$queued${slot:+ slot=$slot res=$res} turns=3 cost=\$0.11 auth=$auth is_error=false denials=$denials subagents=[spawned:0 bg:0 killed:$killed] dirty=$dirty item=$item killed=[] | LOOP-STATUS: $w — fake round $N" \
    > ".autoloop/logs/20990101-0000$(printf %02d $N)-$role.summary"
  [ "$tail" = 1 ] && echo "stalled: fake" > ".autoloop/logs/20990101-0000$(printf %02d $N)-$role.tail.txt"
}
nu() { printf '\n### %s fake item — %s — AUTH\n%s\n' "$1" "$2" "${3:-}" >> docs/progress/NEEDS-USER.md; }
# nx: run next; fixture edits to tracked files are committed first, as the rounds would have (dirty= is then
# only what a case makes dirty on purpose, an untracked work/dirty.txt)
nx() { git -c user.name=t -c user.email=t@l commit -qam fixture >/dev/null 2>&1; OUT=$(bash $RR next "$@" 2>&1); }
apply() { local s; s=$(line state); [ -n "$s" ] && bash $RR state $s >/dev/null; }   # what the main session does with state:
dirty() { mkdir -p work && echo x > work/dirty.txt; }

echo "82 next: opening, rounds, idempotence"
reset
nx --start
want "opening starts an implement round 1 on T-01" "has 'next: action=start role=implement round=1 preview=T-01'"
want "title ▶ with round, ID and the slot (shared by default)" "has 'title: ▶ loop $NAME · 第1輪 實作 T-01 [共用] 進行中'"
want "a round that takes the slot: wait-queue --max 20 before the title" "line then | grep -q 'wait-queue --max 20'"
want "opening clears the counters" "has 'ctxNotified= errStreak= denStreak= decideRetry='"
apply; sum CONTINUE
nx; A=$OUT; nx
want "same files, same answer (read-only)" "[ \"\$A\" = \"\$OUT\" ]"
want "after a round: summary line with the fields" "has 'summary: #1 implement 48s US＄0.11 CONTINUE — {一句} | OPEN=0 待你=0 近5=- ctx=?'"
want "after a round: worker text" "has 'worker: CONTINUE — fake round 1'"
want "then starts round 2" "has 'action=start role=implement round=2'"
want "state records the summary as handled" "line state | grep -q 'lastSummary=20990101-000001-implement.summary'"
apply; nx
want "handled summary is not judged again" "! has 'summary:' && has 'round=3'"
nx --start
want "--start takes the newest summary as handled" "! has 'summary:' && line state | grep -q 'lastSummary=20990101-000001-implement.summary'"

echo "82 next: role choice"
reset; bash $RR state round=4 >/dev/null
nu NU-001 OPEN; nu NU-002 OPEN; nu NU-003 OPEN; nu NU-004 OPEN
nx
want "untriaged OPEN → decide round" "has 'action=start role=decide round=5 preview=分流 NU-001、NU-002、NU-003 等 4 項'"
want "decide title names the first NU" "has 'title: ▶ loop $NAME · 第5輪 決策 NU-001 等 4 項 進行中'"
reset; nu NU-001 OPEN '- 等使用者：全停 T-01'
nx
want "halt with nothing new → park" "has 'action=park reason=有全停的項目'"
want "park prints the parked line" "line parked | grep -q '\"by\":\"run\"'"
want "no appSessionId → parked has no app" "! line parked | grep -q '\"app\"'"
bash $RR state appSessionId=local_abc >/dev/null; nx
want "appSessionId → parked carries app for resolve" "line parked | grep -q '\"app\":\"local_abc\"'"
want "state answers saved:, not next's state: prefix" "bash $RR state appSessionId= | grep -q '^saved: {'"
want "park title ⏸" "has 'title: ⏸ loop $NAME · 等你：有全停的項目'"
echo '{}' > .autoloop/parked; nx
want "parked marker still there → parked" "has 'action=parked'"
reset; nu NU-001 OPEN '- 等使用者：擋住 T-01'; perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 — BLOCKED/' docs/progress/PLAN.md
nx
want "waiting only → implement the next unblocked item" "has 'action=start role=implement round=1 preview=T-02'"
reset; nu NU-001 RESOLVED; nu NU-002 RESOLVED; nx
want "RESOLVED items are announced in the preview" "has 'preview=先套用 2 項 RESOLVED，T-01'"
reset; printf '\n- [目視] a\n- [目視] b\n' >> docs/progress/STATUS.md; nx
want "pending shows as 👤N in the title" "has '進行中 · 👤2'"

echo "82 next: judging a round"
reset; sum ASK_USER; nx
want "ASK_USER → park" "has 'action=park reason=工作者要你決定'"
reset; dirty; nu NU-001 OPEN; sum ASK_USER dirty=yes; nx
want "implement ASK_USER + untriaged OPEN → a decision round looks first" "has 'action=start role=decide' && has 'preview=分流 NU-001'"
reset; dirty; nu NU-001 OPEN '- 等使用者：擋住 T-02'; nu NU-002 OPEN; sum ASK_USER dirty=yes; nx
want "…also with an older waiting item and the half-done tree" "has 'action=start role=decide' && has 'preview=分流 NU-002'"
reset; dirty; nu NU-001 OPEN; nu NU-002 OPEN '- 等使用者：全停（x）'; sum ASK_USER dirty=yes; nx
want "…but a 全停 item parks as before" "has 'action=park reason=有全停的項目'"
reset; dirty; nu NU-001 OPEN; sum ASK_USER role=decide dirty=yes; nx
want "decision round ASK_USER with an item still untriaged → park (no second decision round)" "has 'action=park reason=工作者要你決定'"
reset; dirty; nu NU-001 OPEN '- 等使用者：擋住 T-01'; sum CONTINUE role=decide dirty=yes; nx
want "decision round left it waiting on the half-done tree → park" "has 'action=park reason=工作樹有半成品，等你決定'"
reset; dirty; nu NU-001 RESOLVED; sum CONTINUE role=decide dirty=yes; nx
want "decision round settled it (RESOLVED) → implement resumes" "has 'action=start role=implement' && has '先套用 1 項 RESOLVED'"
reset; nu NU-001 OPEN '- 等使用者：擋住 T-02'; dirty; sum CONTINUE dirty=yes; nx
want "waiting + dirty tree → park" "has 'action=park reason=工作樹有半成品，等你決定'"
reset; dirty; sum ERROR dirty=yes killed=1; nx
want "ERROR + dirty + nothing new → park (unrecorded half-work)" "has 'action=park reason=工作者沒交代就結束，工作樹留著半成品'"
want "summary mentions killed subagents and dirty" "has '{一句}（subagents killed:1、dirty）'"
reset; dirty; nu NU-001 OPEN; sum ERROR dirty=yes; nx
want "ERROR with a stop record (new>0) → errStreak 1, decide round" "has 'role=decide' && line state | grep -q 'errStreak=1'"
reset; sum ERROR; nx
want "first ERROR → keep going, errStreak=1" "has 'action=start' && line state | grep -q 'errStreak=1'"
apply; sum STALLED; nx
want "second error in a row → stop" "has 'action=stop reason=連續 2 次錯誤'"
reset; sum ERROR; nx; apply; sum CONTINUE; nx
want "a good round clears errStreak" "line state | grep -q 'errStreak= ' && has 'action=start'"
reset; sum CONTINUE exit=1; nx
want "exit≠0 counts as an error" "line state | grep -q 'errStreak=1'"
reset; sum INTERRUPTED exit=130; nx
want "INTERRUPTED → interrupted" "has 'action=interrupted'"

echo "98 next: an implement round killed as stalled with a half-done tree"
reset; dirty; sum STALLED dirty=yes tail=1; nx
want "first stall on T-01 → decide round with --stalled <that round>" "has 'next: action=start role=decide round=1 preview=停滯案 T-01' && line then | grep -qF 'bash \$RR decide --stalled 20990101-000001-implement，'"
want "… records stallItem and counts the error" "line state | grep -q 'stallItem=T-01' && line state | grep -q 'errStreak=1'"
want "… title says 停滯案" "has 'title: ▶ loop $NAME · 第1輪 決策 停滯案 T-01 進行中'"
apply; sum CONTINUE role=decide item=-; nx
want "the decision round's CONTINUE keeps stallItem and resumes T-01" "has 'action=start role=implement' && ! line state | grep -q 'stallItem='"
apply; sum STALLED dirty=yes tail=1; nx
want "second stall on the same item → park" "has 'action=park reason=T-01 連續兩次停滯被殺，工作樹留著半成品'"
reset; dirty; sum STALLED dirty=yes tail=1; nx; apply; sum CONTINUE role=decide item=-; nx; apply; sum STALLED dirty=yes tail=1 item=T-02; nx
want "a stall on another item → decide again" "has 'role=decide' && line state | grep -q 'stallItem=T-02'"
reset; dirty; sum STALLED dirty=yes tail=1; nx; apply; sum CONTINUE; nx
want "an implement round that is not STALLED clears stallItem" "line state | grep -q 'stallItem= '"
reset; dirty; sum STALLED dirty=yes; nx
want "no tail file → park as before" "has 'action=park reason=工作者沒交代就結束，工作樹留著半成品'"
reset; sum STALLED tail=1; nx
want "STALLED with a clean tree → just an error, implement again" "has 'role=implement' && ! line state | grep -q stallItem"
reset; dirty; sum STALLED dirty=yes tail=1 role=decide item=-; nx
want "a stalled decision round is not a stall case" "has 'action=park reason=工作者沒交代就結束'"
reset; nu NU-001 OPEN '- 等使用者：擋住 T-02'; dirty; sum STALLED dirty=yes tail=1; nx
want "items waiting for the user do not park a stall case" "has 'role=decide' && has 'preview=停滯案 T-01'"
apply; sum CONTINUE role=decide item=- dirty=yes; nx
want "… nor the implement round after the decision round said resumable" "has 'action=start role=implement'"
apply; sum ERROR dirty=yes; nx
want "… but waiting + dirty after an ordinary round still parks" "has 'action=park reason=工作樹有半成品，等你決定'"
reset; nu NU-001 OPEN; nu NU-002 OPEN; dirty; sum STALLED dirty=yes tail=1; nx
want "new OPEN items ride along in the same decision round" "has 'preview=停滯案 T-01，並分流 NU-001、NU-002'"
reset; OUT=$(LOOP_LOAD_WAIT=1800 bash $RR next --start 2>&1)
want "--start: waits: line when a wait limit reaches the stall window" "has 'waits: LOOP_LOAD_WAIT=1800≥stall:1800'"
reset; nx --start
want "--start: no waits: line otherwise" "! has 'waits:'"
reset; dirty; sum STALLED dirty=yes tail=1; nx; apply; nx --start
want "--start clears stallItem" "line state | grep -q 'stallItem= '"

echo "82 next: STOPPED and an empty PLAN"
reset; touch STOP; sum STOPPED; nx
want "STOP by the user → close" "has 'action=close' && has 'title: ■ loop $NAME · 已結束（0 輪）'"
reset; echo 'by=decide session=x' > STOP; sum STOPPED; nx
want "decide's STOP left over → retry later, once" "has 'action=retry-later' && line state | grep -q 'decideRetry=1'"
apply; sum STOPPED; nx
want "second time → stop" "has 'action=stop reason=決策輪的 STOP 連續兩次沒清掉'"
reset; echo 'by=accept session=x' > STOP; OUT=$(bash $RR check 2>&1)
want "check knows an accept round's STOP" "has ' stop=accept '"
sum STOPPED; nx
want "accept STOP left over → retry-later, named 驗收輪" "has 'action=retry-later' && has '驗收輪的 STOP 殘留'"
apply; sum STOPPED; nx
want "accept STOP twice → stop that says what to do" "has 'action=stop reason=驗收輪的 STOP 連續兩次沒清掉' && has '刪掉 STOP'"
reset; echo 'by=resolve session=x' > STOP; sum STOPPED; nx
want "someone else's STOP → stop, untouched" "has 'action=stop reason=STOP（resolve）別人寫到一半' && [ -f STOP ]"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; sum STOPPED; nx
want "nothing left in PLAN, nobody waited on → stop" "has 'action=stop reason=PLAN 做完了'"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; nu NU-001 OPEN '- 等使用者：擋住 T-09'; sum ERROR; nx
want "nothing left but a decision pending → park" "has 'action=park reason=PLAN 沒有可做的項目'"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; nx
want "before a round: no TODO, nothing to apply → stop, no empty round" "has 'action=stop reason=PLAN 做完了'"
nu NU-001 RESOLVED; nx
want "before a round: no TODO but a RESOLVED to apply → implement round" "has 'action=start role=implement' && has 'preview=先套用 1 項 RESOLVED，PLAN 沒有可做的 TODO'"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; sum CONTINUE; nx
want "last item done → summary, then stop instead of an empty round" "has 'summary: #0' && has 'action=stop reason=PLAN 做完了'"
want "then: tells to print the summary line first" "line then | grep -q '^先在對話裡寫出 summary: 那一整行'"

echo "82 next: hold, busy, errors, mismatch"
reset; echo '{"session":"r1"}' > .autoloop/hold; sum CONTINUE; nx
want "hold → summary first, then wait-hold" "has 'summary: #0' && has 'action=wait-hold' && has 'title: ⏳'"
nx --hold-timeout
want "hold timed out, no STOP → clear-hold" "has 'action=clear-hold' && has 'hold 逾時清除（r1）'"
echo 'by=resolve' > STOP; nx --hold-timeout
want "hold timed out with a STOP → stop" "has 'action=stop reason=hold 逾時且有 STOP（resolve）'"
rm -f STOP .autoloop/hold; nx --hold-timeout
want "hold gone by now → carry on" "has 'action=start'"
reset; sleep 30 & SP=$!; echo $SP > .autoloop/round.pid; nx; kill $SP 2>/dev/null; wait $SP 2>/dev/null
want "a round already running → busy" "has 'action=busy'"
reset; nx --exit 2
want "run-round exit 2 → stop" "has 'action=stop reason=run-round 用法或檔案錯誤（結束碼 2）'"
reset; perl -pi -e 's/"build":"[^"]*"/"build":"old"/' .autoloop/install.json; nx
want "marker ≠ skill → stop, rerun init" "has 'action=stop reason=skill 已更新'"
reset; nx; (unset LOOP_MODEL_DECIDE; perl -MJSON::PP -0777 -i -pe '$j = decode_json($_); delete $j->{LOOP_MODEL_DECIDE}; $_ = encode_json($j)' .autoloop.json; OUT=$(bash $RR next 2>&1); grep -q 'action=stop reason=設定不完整' <<< "$OUT") && ok "a role without a model → stop, run init" || bad "a role without a model → stop, run init"
reset; nx; (OUT=$(LOOP_PROFILE=fast bash $RR next 2>&1); grep -q 'action=stop reason=LOOP_PROFILE 的值不對（invalid(fast)）' <<< "$OUT") && ok "114 LOOP_PROFILE other than strict/explore → stop, run init" || bad "114 LOOP_PROFILE other than strict/explore → stop, run init"
reset; nx; (OUT=$(LOOP_PROFILE=explore bash $RR next 2>&1); ! grep -q 'LOOP_PROFILE' <<< "$OUT") && ok "114 explore is a valid profile for next" || bad "114 explore is a valid profile for next"

echo "82 next: notifications and counters"
reset; bash $RR state pending=1 >/dev/null; printf '\n- [目視] a\n- [目視] b\n- [目視] c\n' >> docs/progress/STATUS.md; sum CONTINUE; nx
want "two new 等你 items → notify, state pending=3" "has 'notify: new-pending 2' && line state | grep -q 'pending=3'"
reset; export LOOP_PRODUCT_IDS='^P-'; for i in 1 2 3; do touch "docs/progress/log/OPS-$i.md"; sleep 0.01; done; sum CONTINUE; nx
want "three non-product slices → streak notification once" "has 'notify: streak 3' && line state | grep -q 'streakNotified=true'"
apply; sum CONTINUE; nx
want "not repeated" "! has 'streak'"
want "summary shows 近5=產品0/其他3" "has '近5=產品0/其他3'"
unset LOOP_PRODUCT_IDS
reset; for i in 1 2 3; do sum CONTINUE denials=2; nx; apply; done
want "denials three rounds running → notify" "has 'notify: denials 3'"
sum CONTINUE; nx
want "a round without denials clears it" "line state | grep -q 'denStreak= '"
reset; sum CONTINUE queued=125s; nx
want "queued → （排隊 3m）" "has '48s（排隊 3m） US＄0.11'"
reset; bash $RR state 'mainMismatch=sonnet/low' >/dev/null; sum CONTINUE; nx
want "main model mismatch is noted in every summary" "has '主 session 與設定不符（目前 sonnet/low）'"

echo "82 next: context in tokens (--ctx from get_usage, or check's ctx= from a fake transcript) and compaction"
reset; nx --ctx 310000
want "--ctx 310000 (over 300k) before a round → stop and remember it" "has 'action=stop reason=上下文 310k' && line state | grep -q 'ctxNotified=true'"
apply; nx --ctx 310000
want "user said 繼續 (ctxNotified) → start" "has 'action=start'"
sum CONTINUE; nx --ctx 330000
want "…and every summary says it is over" "has '上下文已超過 300k' && has 'ctx=330k'"
reset; nx --ctx 299999
want "--ctx 299999 → under the threshold, start" "has 'action=start'"
reset; sum ASK_USER; nx --ctx 400000
want "park while over → one notice with the context" "has 'reason=工作者要你決定 / 上下文 400k' && line state | grep -q 'ctxNotified=true'"
reset; OUT=$(LOOP_MAIN_CTX=500000 bash $RR next --ctx 400000 2>&1)
want "LOOP_MAIN_CTX=500000 → 400k is under, start" "has 'action=start'"
OUT=$(LOOP_MAIN_CTX=30 bash $RR next --ctx 400000 2>&1)
want "LOOP_MAIN_CTX=30 (a percentage) → stop and say so" "has 'action=stop reason=LOOP_MAIN_CTX 要是 token 數'"
OUT=$(bash $RR next --ctx 31% 2>&1)
want "--ctx with a percent sign is refused" "has '--ctx needs a token count'"
reset
export HOME=$SB/.home CLAUDE_CODE_SESSION_ID=fake-sid
P=$HOME/.claude/projects/$(pwd -P | sed 's#[/.]#-#g'); mkdir -p "$P"
tr_write() { mkdir -p "$P"; printf '{"type":"assistant","message":{"model":"claude-x","usage":{"input_tokens":%d}}}\n' "$1" > "$P/fake-sid.jsonl"; [ -n "${2:-}" ] && echo '{"type":"system","compactMetadata":{"trigger":"auto","preTokens":1}}' >> "$P/fake-sid.jsonl"; true; }
tr_write 400000; nx
want "no --ctx: check's ctx= is the transcript's 400000 tokens → stop" "has 'action=stop reason=上下文 400k'"
reset; export HOME=$SB/.home CLAUDE_CODE_SESSION_ID=fake-sid; tr_write 400000; nx --ctx 10000
want "--ctx wins over the transcript" "has 'action=start'"
reset; export HOME=$SB/.home CLAUDE_CODE_SESSION_ID=fake-sid; tr_write 120000; sum CONTINUE; nx
want "transcript under the threshold → start, summary shows ctx=120k" "has 'action=start' && has 'ctx=120k'"
reset; export HOME=$SB/.home CLAUDE_CODE_SESSION_ID=fake-sid; tr_write 50000 compacted; bash $RR state sessionId=fake-sid >/dev/null; sum CONTINUE; nx
want "compacted since main.json → reread first" "has 'action=reread' && ! has 'summary:'"
CK=$(bash $RR check)
want "check names the host and the reread line asks for its capability table too" "grep -q ' host=claude-code ' <<< \"\$CK\" && grep -q '^reread: .*/run.md and .*/hosts/claude-code.md in full' <<< \"\$CK\""
bash $RR state compacted=1 >/dev/null; nx
want "after state compacted=1 → judged normally" "has 'summary:' && has 'action=start'"
want "…and that summary says the context was compacted, once" "has '上下文被壓縮過（第 1 次）' && line state | grep -q 'notedCompacted=1'"
apply; sum CONTINUE; nx
want "the next summary does not repeat it" "has 'summary:' && ! has '上下文被壓縮過'"
apply; bash $RR state compacted=3 notedCompacted=3 sessionId=old-sid >/dev/null; nx --start
want "--start takes the compaction count from this session's transcript, not the previous session's" "line state | grep -q 'compacted=1 notedCompacted=1'"
reset; sum CONTINUE; OUT=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop bash $RR next --exit 0 2>&1)
want "desktop app without --ctx → need-ctx, the retry keeps --exit, nothing to pass to state" "has 'action=need-ctx' && has 'next --exit 0 --ctx <n>' && ! has 'state:' && ! has 'summary:'"
OUT=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop bash $RR next --exit 0 --ctx 120000 2>&1)
want "…with --ctx → judged normally" "has 'summary:' && has 'ctx=120k'"
OUT=$(CLAUDE_CODE_ENTRYPOINT=claude-desktop bash $RR next --exit 0 --ctx none 2>&1)
want "--ctx none (get_usage unavailable) → judged normally, ctx unknown" "has 'summary:' && has 'ctx=?'"
reset

echo "82 next: keywords count only where the format puts them, not anywhere in the line"
ck() { git -c user.name=t -c user.email=t@l commit -qam fixture >/dev/null 2>&1; OUT=$(bash $RR check 2>&1); }
opn() { has "open=[$1] new-ids=[$2]"; }
reset; nu NU-001 OPEN '- 等使用者：擋住 T-01（T-01 已 BLOCKED。不全停：T-02 可做）'; ck
want "擋住 … with 不全停 in the note → waiting" "opn 'new:0 waiting:1 halt:0' ''"
reset; nu NU-001 OPEN '- 等使用者：全停（工作樹有半成品）'; ck
want "全停（ right against the bracket → halt" "opn 'new:0 waiting:0 halt:1' ''"
reset; nu NU-001 OPEN '- 等使用者:全停 T-01'; ck
want "half-width colon, no space → halt" "opn 'new:0 waiting:0 halt:1' ''"
reset; nu NU-001 OPEN '- 等使用者：**全停**（粗體）'; ck
want "bold 全停 → halt" "opn 'new:0 waiting:0 halt:1' ''"
reset; nu NU-001 OPEN '- 等使用者：擋住 T-01'; ck
want "plain 擋住 → waiting" "opn 'new:0 waiting:1 halt:0' ''"
reset; nu NU-001 OPEN '- 等使用者：看情況，可能全停'; ck
want "first word neither → new (the next decision round rewrites it)" "opn 'new:1 waiting:0 halt:0' 'NU-001'"
reset; printf '\n### NU-001 需求：OPEN API 文件 — RESOLVED — AUTH\n\n### NU-002 改 RESOLVED 的顯示 — APPLIED — TECH\n\n### NU-003 舊項目 — OPEN（原 RESOLVED）— AUTH\n' >> docs/progress/NEEDS-USER.md; ck
want "status is the heading's last OPEN/RESOLVED/APPLIED outside brackets, not a word in the title" "opn 'new:1 waiting:0 halt:0' 'NU-003' && has 'resolved=1 '"
reset; perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 — TODO（原 BLOCKED，NU-001 已決）/' docs/progress/PLAN.md; ck
want "PLAN: a status word in a bracketed note after the status is not the status" "has 'next=T-01 '"
reset; echo "20990101-000001 implement m exit=0 48s queued=0s turns=3 cost=\$0.11 is_error=false denials=0 subagents=[spawned:0 bg:0 killed:0] dirty=no killed=[123(sh -c a | b exit=7 dirty=yes)] | LOOP-STATUS: CONTINUE — fake round" \
  > .autoloop/logs/20990101-000001-implement.summary; nx
want "summary: a killed command with ' | ' and exit=/dirty= does not shift the fields" "has 'worker: CONTINUE — fake round' && has 'action=start role=implement'"

echo "100 next: queued vs running, exclusive vs shared"
# Fake runners: a script whose path contains run-round.sh, so check's liveness test (pid alive and its
# command a run-round.sh) believes it; a private machine dir so nothing real is in the line.
FAKE=$REPO/.sandbox/$NAME-fake; MD=$REPO/.sandbox/$NAME-mdir; mkdir -p "$FAKE" "$MD/holders" "$MD/waiting"
printf '#!/bin/bash\nsleep 120\n' > "$FAKE/run-round.sh"; chmod +x "$FAKE/run-round.sh"
fake() { "$FAKE/run-round.sh" >/dev/null 2>&1 & echo $!; }   # (no stdout: $(fake) would wait for it)
export LOOP_MACHINE_DIR=$MD
reset; perl -pi -e 's/^(### T-01 .*) — TODO$/$1 [獨占] — TODO/' docs/progress/PLAN.md; nx
want "PLAN [獨占] → the start title says [獨占]" "has '第1輪 實作 T-01 [獨占] 進行中'"
reset; perl -pi -e 's/^(### T-01 .*) — TODO$/$1 [獨占:手機] — TODO/' docs/progress/PLAN.md; nx
want "[獨占:手機] → only the phone, the machine shared" "has '實作 T-01 [獨占:手機] 進行中'"
reset; (export LOOP_QUEUE_MODE=off; OUT=$(bash $RR next 2>&1); grep -q '第1輪 實作 T-01 進行中' <<< "$OUT" && ! grep -q 'wait-queue' <<< "$OUT") && ok "mode off → no tag, no wait-queue" || bad "mode off → no tag, no wait-queue"
reset; nu NU-001 OPEN; nx
want "a decision round takes no slot: no tag" "has '決策 NU-001 進行中' && ! has '[共用]'"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; nx
want "PLAN done → ✓ title, not ⚠" "has 'title: ✓ loop $NAME · PLAN 做完了（0 輪）'"
reset; sum CONTINUE slot=exclusive res=手機; nx
want "summary line carries the slot tag" "has 'summary: #0 implement [獨占:整機,手機] 48s'"
# queued: this repo's runner A waits for the machine; B's ticket is older, C (repo other) holds it exclusive for 12 min
reset; A=$(fake); B=$(fake); C=$(fake); NOW=$(date +%s)
echo "$A" > .autoloop/round.pid; bash $RR state round=3 >/dev/null
echo "queued pid=$A role=implement since=$(( NOW - 300 )) mode=exclusive res=none for=machine" > .autoloop/phase
printf 'repo=/x/web-games\nmode=exclusive\npid=%s\nsince=%s\n' "$C" "$(( NOW - 720 ))" > "$MD/holders/$C"
printf 'since=%s.000001\n' "$(( NOW - 400 ))" > "$MD/waiting/$B"; printf 'since=%s.000001\n' "$(( NOW - 300 ))" > "$MD/waiting/$A"
OUT=$(bash $RR check 2>&1)
want "check: round-phase queued, who holds, one ahead" "has 'round-phase=[queued implement mode:exclusive res:none for:machine 5min ahead:1 held:web-games/exclusive/12min waiting:2]'"
nx
want "queued → action=queued, 🚦 title with what it waits for" "has 'action=queued' && has 'title: 🚦 loop $NAME · 第3輪 實作 T-01 [獨占] 排隊：等 web-games 獨占 12m，前面 1 輪'"
want "… then: background wait-queue" "line then | grep -q 'bash \$RR wait-queue（'"
OUT=$(bash $RR wait-queue --max 3 --poll 1 2>&1); RC=$?
want "wait-queue --max: still queued → exit 1" "[ $RC = 1 ] && has 'wait-queue: still queued'"
echo "queued pid=$A role=implement since=$(( NOW - 300 )) mode=shared res=手機 for=手機" > .autoloop/phase
mkdir -p "$MD/res/手機/holders"; printf 'repo=/x/app-x\nmode=exclusive\npid=%s\nsince=%s\n' "$C" "$(( NOW - 300 ))" > "$MD/res/手機/holders/$C"; nx
want "waiting for a resource → 等手機（app-x 在用 5m）" "has '實作 T-01 [獨占:手機] 排隊：等手機（app-x 在用 5m）'"
echo "running pid=$A role=implement since=$(( NOW - 180 )) mode=exclusive res=none item=T-01 queued=840s" > .autoloop/phase
OUT=$(bash $RR wait-queue --max 3 --poll 1 2>&1); RC=$?
want "wait-queue: running → exit 0" "[ $RC = 0 ] && has 'wait-queue: started'"
nx
want "running → busy with ▶ title and how long it queued" "has 'action=busy' && has 'title: ▶ loop $NAME · 第3輪 實作 T-01 [獨占] 進行中' && line then | grep -q '排了 14 分'"
echo "queued pid=$B role=implement since=$NOW mode=shared res=none for=machine" > .autoloop/phase; nx
want "a phase file of another pid is not believed" "has 'action=busy' && ! has 'title:'"
kill $A $B $C 2>/dev/null; wait $A $B $C 2>/dev/null
OUT=$(bash $RR wait-queue --max 30 --poll 1 2>&1); RC=$?
want "wait-queue with no round → exit 3 after the 10 s grace" "[ $RC = 3 ] && has 'no round running'"
unset LOOP_MACHINE_DIR; rm -rf "$FAKE" "$MD"
echo "111 next: a DONE milestone gets an accept round"
ms() { perl -pi -e 's/^### T-01 (.*) — TODO$/### T-01 $1 — DONE\n- 里程碑：M1 第一關｜完成後：驗收/' docs/progress/PLAN.md; }
reset; ms; sum CONTINUE; nx
want "milestone DONE, no report: start role=accept" "has 'next: action=start role=accept round=1 preview=里程碑 T-01 驗收'"
want "then: accept --milestone T-01 and wait-long" "line then | grep -q 'accept --milestone T-01' && line then | grep -q 'wait-long'"
want "title says 驗收" "has 'title: ▶ loop $NAME · 第1輪 驗收 T-01 進行中'"
reset; ms; nu NU-001 OPEN; sum CONTINUE; nx
want "an untriaged OPEN item goes to a decision round first" "has 'action=start role=decide'"
reset; ms; sum CONTINUE; apply; sum CONTINUE role=accept item=T-01; nx
want "accept round ended without its report: park" "has 'next: action=park' && has '驗收輪沒寫出 T-01 的報告'"
reset; ms; mkdir -p docs/progress/accept && echo r > docs/progress/accept/T-01.md; sum CONTINUE role=accept item=T-01; nx
want "report written: back to implement on T-02" "has 'action=start role=implement' && has 'preview=T-02'"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; perl -pi -e 's/^(### T-04 .*)$/$1\n- 里程碑：最後/' docs/progress/PLAN.md; sum CONTINUE; nx
want "last item a milestone: accept before 'PLAN done'" "has 'action=start role=accept' && ! has 'PLAN 做完了'"
reset
echo "132 next: LOOP_WORKER_AUTH"
FK=$REPO/tests/loop/fake-claude.sh
KEYED="CLAUDE_BIN=$FK CLAUDE_CODE_ENTRYPOINT= ANTHROPIC_API_KEY=sk-fake"
nxe() { git -c user.name=t -c user.email=t@l commit -qam fixture >/dev/null 2>&1; OUT=$(env "$@" bash $RR next 2>&1); }
reset; sum CONTINUE auth=api-key; nxe $KEYED LOOP_WORKER_AUTH=api-key
want "summary says which bill: （金鑰）" "has 'US＄0.11（金鑰） CONTINUE' && has 'action=start role=implement'"
reset; sum CONTINUE auth=subscription; nxe $KEYED LOOP_WORKER_AUTH=api-key
want "api-key mode, the round went to the login: stop and say so" "has 'action=stop' && has '第 0 輪走了訂閱，但 LOOP_WORKER_AUTH=api-key'"
reset; sum CONTINUE auth=subscription; nxe $KEYED
want "inherit: either bill is fine, tagged （訂閱）" "has 'US＄0.11（訂閱）' && has 'action=start role=implement'"
reset; nxe $KEYED LOOP_WORKER_AUTH=api-key ANTHROPIC_API_KEY=
want "api-key mode, no key: stop before a round, says what to do" "has 'action=stop' && has '環境裡沒有 API 金鑰'"
reset; OUT=$(env CLAUDE_BIN=$FK CLAUDE_CODE_ENTRYPOINT=claude-desktop ANTHROPIC_API_KEY=sk-fake LOOP_WORKER_AUTH=api-key bash $RR next --ctx none 2>&1)
want "api-key mode from the desktop app: the adapter fixes it, the round starts" "has 'action=start role=implement'"
reset; nxe CLAUDE_BIN=$FK LOOP_WORKER_AUTH=x
want "a misspelt mode: stop, says the three values" "has 'action=stop' && has 'LOOP_WORKER_AUTH 的值不對（x）'"
reset; OUT=$(bash $RR next --exit 79 2>&1)
want "run-round refused (exit 79): stop" "has 'action=stop' && has 'LOOP_WORKER_AUTH 不符'"
reset
echo "134 next: periodic full check is reminded, run only when asked"
export LOOP_GATE_PERIODIC=full:24h   # never passed in the sandbox: due:never
reset; sum CONTINUE; nx
want "due: the implement round goes on, no periodic round by itself" "has 'action=start role=implement' && ! has 'implement --periodic'"
want "turned due: one notify and periodicSince" "line notify | grep -q 'periodic-due full never' && line state | grep -q 'periodicSince=0'"
want "summary carries it" "has '完整檢查到期'"
apply; bash $RR state round=3 >/dev/null; sum CONTINUE; nx
want "next round: no second notify, summary counts rounds (+3 輪)" "! line notify | grep -q periodic-due && has '完整檢查到期（+3 輪）'"
reset; bash $RR state periodicSince=0 >/dev/null; sum ASK_USER; nx
want "a park carries it in its push" "has 'action=park' && line then | grep -q '定期完整檢查 full 到期（從沒跑過）'"
reset; bash $RR state periodicNext=yes >/dev/null; sum CONTINUE; nx
want "user said 完整檢查: implement --periodic, request cleared" "has 'action=start role=implement' && line then | grep -q 'implement --periodic' && has 'title: ▶ loop $NAME · 第1輪 完整檢查 full' && line state | grep -q 'periodicNext='"
reset; bash $RR state periodicNext=yes >/dev/null; nu NU-001 OPEN; sum CONTINUE; nx
want "untriaged OPEN first, the request stays" "has 'role=decide' && ! line state | grep -q 'periodicNext='"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; bash $RR state periodicNext=yes >/dev/null; sum CONTINUE; nx
want "PLAN done but asked: the periodic round still starts" "line then | grep -q 'implement --periodic' && ! has 'PLAN 做完了'"
reset; perl -pi -e 's/ — TODO$/ — DONE/' docs/progress/PLAN.md; sum CONTINUE; nx
want "PLAN done, due: the stop says so" "has 'PLAN 做完了' && line then | grep -q '定期完整檢查 full 到期'"
bash $RR gates run full -- true >/dev/null 2>&1
reset; bash $RR gates run full -- true >/dev/null 2>&1; bash $RR state periodicNext=yes periodicSince=0 >/dev/null; sum CONTINUE; nx
want "asked but not due any more: periodic-none, both cleared, implement goes on" "line notify | grep -q periodic-none && line state | grep -q 'periodicNext=' && line state | grep -q 'periodicSince=' && has 'role=implement' && ! has 'implement --periodic'"
reset; OUT=$(LOOP_GATE_PERIODIC='full x' bash $RR next 2>&1)
want "bad LOOP_GATE_PERIODIC: stop" "has 'action=stop' && has 'LOOP_GATE_PERIODIC 的值不對'"
unset LOOP_GATE_PERIODIC
reset; sum CONTINUE; nx
want "not set: nothing about it" "! has '完整檢查' && ! line notify | grep -q periodic"
reset
echo "117 next: 停 kept in main.json, a takeover, wait-round"
reset; bash $RR state round=2 stopAfterRound=yes >/dev/null; sum CONTINUE; nx
want "停 after the round: summary still comes, then stop with ■" "has 'summary: #2' && has 'next: action=stop' && has 'title: ■ loop $NAME · 已停（使用者說停，2 輪）'"
want "then: 繼續 clears stopAfterRound first" "line then | grep -q 'state stopAfterRound='"
apply; nx
want "still stopped on the next call (nothing lost)" "has 'next: action=stop' && has '使用者說停'"
nx --start
want "--start clears stopAfterRound" "line state | grep -q 'stopAfterRound=' && has 'action=start'"
reset; bash $RR state round=2 stopAfterRound=compact >/dev/null; sum CONTINUE; nx
want "壓縮 after the round: summary, then stop with ⏸ 等你 /compact" "has 'summary: #2' && has 'next: action=stop' && has 'reason=使用者要壓縮' && has 'title: ⏸ loop $NAME · 等你 /compact（停在第2輪後），壓完說「繼續」'"
want "then: fixed last sentence, 繼續 clears stopAfterRound" "line then | grep -q '壓完請說『繼續』，我不會自己醒' && line then | grep -q 'state stopAfterRound='"
apply; nx
want "still waiting for /compact on the next call" "has 'reason=使用者要壓縮'"
bash $RR state stopAfterRound= >/dev/null; nx
want "繼續 (stopAfterRound cleared) starts the next round" "has 'action=start'"
reset; export CLAUDE_CODE_SESSION_ID=old-sid; bash $RR state sessionId=new-sid round=3 >/dev/null; sum CONTINUE; nx
want "main.json names another session: stop, ■ 已交給, no state" "has 'next: action=stop' && has 'title: ■ loop $NAME · 已交給另一個主 session' && ! has 'state:'"
nx --start
want "--start of the new session is not refused" "! has '已交給另一個主 session'"
unset CLAUDE_CODE_SESSION_ID
reset; OUT=$(bash $RR wait-round --max 5 --poll 1 2>&1); RC=$?
want "wait-round with no round.pid → exit 0" "[ $RC = 0 ] && has 'no round running'"
sleep 30 & A=$!; echo $A > .autoloop/round.pid
OUT=$(bash $RR wait-round --max 2 --poll 1 2>&1); RC=$?
want "wait-round with a live round → exit 1 after --max" "[ $RC = 1 ] && has 'still running'"
kill $A 2>/dev/null; wait $A 2>/dev/null
OUT=$(bash $RR wait-round --max 5 --poll 1 2>&1); RC=$?
want "wait-round with a dead pid in round.pid → exit 0" "[ $RC = 0 ]"
reset

echo "118 next: not enough free disk"
reset
LOOP_DISK_MIN=9999999G nx --start
want "low disk at the opening: stop, no round" "has 'next: action=stop' && has 'reason=磁碟只剩' && ! has 'role=implement'"
want "title says how much is left" "line title | grep -qE '^⚠ loop $NAME · 磁碟只剩 [0-9.]+[MG]\$'"
want "then: do not delete files yourself" "line then | grep -q '不要自己刪檔' && line then | grep -q 'LOOP_DISK_MIN'"
apply; sum ERROR exit=0
LOOP_DISK_MIN=9999999G nx --exit 78
want "after a round (worker wrote nothing): the disk stop, not the error count" "has 'reason=磁碟只剩' && has 'summary: #'"
LOOP_DISK_MIN=lots nx
want "a value it cannot read: stop and say so" "has 'next: action=stop' && has 'LOOP_DISK_MIN 的值不對'"
nx
want "enough space again: the next round starts" "has 'action=start role=implement'"
reset

echo
echo "passed=$PASS failed=$FAIL   (sandbox $SB; tests/loop/sandbox.sh --clean removes it)"
[ "$FAIL" = 0 ]
