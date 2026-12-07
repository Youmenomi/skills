#!/bin/bash
# fake-claude.sh — stands in for `claude -p` in script-layer cases (CLAUDE_BIN=tests/loop/fake-claude.sh):
# sleeps FAKE_CLAUDE_SLEEP seconds (default 5), then prints the JSON a real worker would.
# Other arguments are ignored. Nothing in the repo is touched unless asked:
# FAKE_CLAUDE_FDS=<file>: also write the open fds and LOOP_MACHINE_RES there (a worker must not inherit the lock fds).
# FAKE_CLAUDE_PROMPT=<file>: write the -p prompt there.
# FAKE_CLAUDE_ENV=<file>: write LOOP_ROUND_START and LOOP_ROUND_SOFT there, and on a second line
#   LOOP_CTX_WINDOW and LOOP_WORKER_CTX, on a third LOOP_PROFILE, on a fourth LOOP_ROUND_BASE, and on a
#   fifth LOOP_SESSION_ID, the --session-id it was given and LOOP_AGENT.
# FAKE_CLAUDE_CTXWIN=<tokens>: the result JSON's modelUsage reports this contextWindow for the model
#   given with --model, or under the key FAKE_CLAUDE_CTXKEY (an alias resolved to a full id), plus a
#   smaller subagent entry on another model with a different window.
# FAKE_CLAUDE_TRANSCRIPT=1: write a transcript for --session-id (under $CLAUDE_CONFIG_DIR/projects/fake-loop/):
#   a Read that returned, then a Bash gate call that never does (what a worker stuck in a gate leaves).
#   On SIGTERM it then writes a result for the gate call, as Claude Code does for a call killed with the
#   group (exit 137): the tail file must still call that call unfinished.
# FAKE_CLAUDE_DIRTY=1: leave an untracked half.txt in the repo (half-done work).
# FAKE_CLAUDE_BEAT=<sec>: write "waiting for load" into $LOOP_WAIT_BEAT every <sec> seconds while sleeping.
# FAKE_CLAUDE_SCRATCH=<file>: write a file into $LOOP_SCRATCH and the scratch path into <file>.
# FAKE_CLAUDE_STATUS=<WORD>: the LOOP-STATUS word (default CONTINUE). FAKE_CLAUDE_NOJSON=1: print nothing.
s=${FAKE_CLAUDE_SLEEP:-5}
sid=""; prompt=""
model=""
while [ $# -gt 0 ]; do case "$1" in --session-id) sid=$2; shift 2 ;; -p) prompt=$2; shift 2 ;; --model) model=$2; shift 2 ;; *) shift ;; esac; done
[ -n "${FAKE_CLAUDE_FDS:-}" ] && { ls /dev/fd; echo "res=${LOOP_MACHINE_RES-unset}"; } > "$FAKE_CLAUDE_FDS"
[ -n "${FAKE_CLAUDE_ENV:-}" ] && printf 'start=%s soft=%s\nctxwin=%s workerctx=%s\nprofile=%s\nbase=%s\nsession=%s arg=%s agent=%s\n' "${LOOP_ROUND_START-unset}" "${LOOP_ROUND_SOFT-unset}" "${LOOP_CTX_WINDOW-unset}" "${LOOP_WORKER_CTX-unset}" "${LOOP_PROFILE-unset}" "${LOOP_ROUND_BASE-unset}" "${LOOP_SESSION_ID-unset}" "${sid:-none}" "${LOOP_AGENT-unset}" > "$FAKE_CLAUDE_ENV"
[ -n "${FAKE_CLAUDE_PROMPT:-}" ] && printf '%s' "$prompt" > "$FAKE_CLAUDE_PROMPT"
if [ -n "${FAKE_CLAUDE_TRANSCRIPT:-}" ] && [ -n "$sid" ]; then
  d=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/fake-loop; mkdir -p "$d"; t=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
  {
    printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"docs/progress/PLAN.md"}}]}}\n' "$t"
    printf '{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}\n' "$t"
    printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"bash scripts/gate.sh slice","description":"run the slice gate"}}]}}\n' "$t"
  } > "$d/$sid.jsonl"
  trap 'printf "{\"type\":\"user\",\"timestamp\":\"%s\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"t2\",\"content\":\"Exit code 137\"}]}}\n" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" >> "$d/$sid.jsonl"; exit 143' TERM
fi
[ -n "${FAKE_CLAUDE_DIRTY:-}" ] && echo half > half.txt
if [ -n "${FAKE_CLAUDE_SCRATCH:-}" ]; then
  echo "${LOOP_SCRATCH-unset}" > "$FAKE_CLAUDE_SCRATCH"; [ -d "${LOOP_SCRATCH:-}" ] && echo shot > "$LOOP_SCRATCH/shot.png"
fi
BP=""
if [ -n "${FAKE_CLAUDE_BEAT:-}" ] && [ -n "${LOOP_WAIT_BEAT:-}" ]; then
  ( while :; do echo "waiting for load" > "$LOOP_WAIT_BEAT"; sleep "$FAKE_CLAUDE_BEAT"; done ) & BP=$!
fi
sleep "$s"
[ -n "$BP" ] && kill "$BP" 2>/dev/null
[ -n "${FAKE_CLAUDE_NOJSON:-}" ] && exit 0
MU=""
[ -n "${FAKE_CLAUDE_CTXWIN:-}" ] && MU=$(printf ',"modelUsage":{"other-sub":{"inputTokens":5,"cacheReadInputTokens":10,"contextWindow":111},"%s":{"inputTokens":4,"cacheReadInputTokens":5000,"cacheCreationInputTokens":300,"contextWindow":%s}}' "${FAKE_CLAUDE_CTXKEY:-$model}" "$FAKE_CLAUDE_CTXWIN")
printf '{"type":"result"%s,"is_error":false,"num_turns":1,"total_cost_usd":0.01,"permission_denials":[],"result":"fake worker slept %ss\\nLOOP-STATUS: %s — fake worker (slept %ss)"}\n' "$MU" "$s" "${FAKE_CLAUDE_STATUS:-CONTINUE}" "$s"
