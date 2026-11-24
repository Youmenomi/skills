#!/bin/bash
# fake-claude.sh — stands in for `claude -p` in script-layer cases (CLAUDE_BIN=tests/loop/fake-claude.sh):
# sleeps FAKE_CLAUDE_SLEEP seconds (default 5), then prints the JSON a real worker would.
# Other arguments are ignored. Nothing in the repo is touched unless asked:
# FAKE_CLAUDE_FDS=<file>: also write the open fds and LOOP_MACHINE_RES there (a worker must not inherit the lock fds).
# FAKE_CLAUDE_PROMPT=<file>: write the -p prompt there.
# FAKE_CLAUDE_ENV=<file>: write LOOP_ROUND_START and LOOP_ROUND_SOFT there.
# FAKE_CLAUDE_TRANSCRIPT=1: write a transcript for --session-id (under $CLAUDE_CONFIG_DIR/projects/fake-loop/):
#   a Read that returned, then a Bash gate call that never does (what a worker stuck in a gate leaves).
# FAKE_CLAUDE_DIRTY=1: leave an untracked half.txt in the repo (half-done work).
# FAKE_CLAUDE_BEAT=<sec>: write "waiting for load" into $LOOP_WAIT_BEAT every <sec> seconds while sleeping.
s=${FAKE_CLAUDE_SLEEP:-5}
sid=""; prompt=""
while [ $# -gt 0 ]; do case "$1" in --session-id) sid=$2; shift 2 ;; -p) prompt=$2; shift 2 ;; *) shift ;; esac; done
[ -n "${FAKE_CLAUDE_FDS:-}" ] && { ls /dev/fd; echo "res=${LOOP_MACHINE_RES-unset}"; } > "$FAKE_CLAUDE_FDS"
[ -n "${FAKE_CLAUDE_ENV:-}" ] && echo "start=${LOOP_ROUND_START-unset} soft=${LOOP_ROUND_SOFT-unset}" > "$FAKE_CLAUDE_ENV"
[ -n "${FAKE_CLAUDE_PROMPT:-}" ] && printf '%s' "$prompt" > "$FAKE_CLAUDE_PROMPT"
if [ -n "${FAKE_CLAUDE_TRANSCRIPT:-}" ] && [ -n "$sid" ]; then
  d=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/fake-loop; mkdir -p "$d"; t=$(date -u +%Y-%m-%dT%H:%M:%S.000Z)
  {
    printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"docs/progress/PLAN.md"}}]}}\n' "$t"
    printf '{"type":"user","timestamp":"%s","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}\n' "$t"
    printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"bash scripts/gate.sh slice","description":"run the slice gate"}}]}}\n' "$t"
  } > "$d/$sid.jsonl"
fi
[ -n "${FAKE_CLAUDE_DIRTY:-}" ] && echo half > half.txt
BP=""
if [ -n "${FAKE_CLAUDE_BEAT:-}" ] && [ -n "${LOOP_WAIT_BEAT:-}" ]; then
  ( while :; do echo "waiting for load" > "$LOOP_WAIT_BEAT"; sleep "$FAKE_CLAUDE_BEAT"; done ) & BP=$!
fi
sleep "$s"
[ -n "$BP" ] && kill "$BP" 2>/dev/null
printf '{"type":"result","is_error":false,"num_turns":1,"total_cost_usd":0.01,"permission_denials":[],"result":"fake worker slept %ss\\nLOOP-STATUS: CONTINUE — fake worker (slept %ss)"}\n' "$s" "$s"
