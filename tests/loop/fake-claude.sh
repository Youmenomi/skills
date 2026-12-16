#!/bin/bash
# fake-claude.sh — stands in for `claude -p` in script-layer cases (CLAUDE_BIN=tests/loop/fake-claude.sh):
# sleeps FAKE_CLAUDE_SLEEP seconds (default 5), then prints the JSON a real worker would.
# Other arguments are ignored. Nothing in the repo is touched unless asked:
# FAKE_CLAUDE_FDS=<file>: also write the open fds, LOOP_MACHINE_RES and LOOP_PERIODIC_GATE there (a worker must not inherit the lock fds).
# FAKE_CLAUDE_PROMPT=<file>: write the -p prompt there.
# FAKE_CLAUDE_ENV=<file>: write LOOP_ROUND_START and LOOP_ROUND_SOFT there, and on a second line
#   LOOP_WORKER_CTX, on a third LOOP_PROFILE, on a fourth LOOP_ROUND_BASE, and on a
#   fifth LOOP_SESSION_ID, the --session-id it was given and LOOP_AGENT.
# FAKE_CLAUDE_TRANSCRIPT=1: write a transcript for --session-id (under $CLAUDE_CONFIG_DIR/projects/fake-loop/):
#   a Read that returned, then a Bash gate call that never does (what a worker stuck in a gate leaves).
#   On SIGTERM it then writes a result for the gate call, as Claude Code does for a call killed with the
#   group (exit 137): the tail file must still call that call unfinished.
# FAKE_CLAUDE_DIRTY=1: leave an untracked half.txt in the repo (half-done work).
# FAKE_CLAUDE_BEAT=<sec>: write "waiting for load" into $LOOP_WAIT_BEAT every <sec> seconds while sleeping.
# FAKE_CLAUDE_SCRATCH=<file>: write a file into $LOOP_SCRATCH and the scratch path into <file>.
# FAKE_CLAUDE_STATUS=<WORD>: the LOOP-STATUS word (default CONTINUE). FAKE_CLAUDE_NOJSON=1: print nothing.
# FAKE_CLAUDE_NOCRED=1: leave credential_expires_at out even for the login (a CLI that never writes it).
# Sign-in, as the real CLI 2.1.340 behaves (measured 2026-12-14): the API key counts only when
# ANTHROPIC_API_KEY is set and CLAUDE_CODE_ENTRYPOINT is not claude-desktop; otherwise the claude.ai login.
# `fake-claude.sh auth status` prints that as authMethod; a worker's result carries credential_expires_at
# only for the login (a time); with the key the field is missing, as in the real CLI. FAKE_CLAUDE_AUTHENV=<file>: write the sign-in variables the worker got.
if [ -n "${ANTHROPIC_API_KEY:-}" ] && [ "${CLAUDE_CODE_ENTRYPOINT:-}" != claude-desktop ]; then AM=api_key; CE=""; else AM=claude.ai; CE='"credential_expires_at":"2099-01-01T00:00:00.000Z",'; fi
[ -n "${FAKE_CLAUDE_NOCRED:-}" ] && CE=""   # a CLI that never writes the field
if [ "${1:-}" = auth ]; then printf '{"loggedIn":true,"authMethod":"%s","apiKeySource":"ANTHROPIC_API_KEY"}\n' "$AM"; exit 0; fi
[ -n "${FAKE_CLAUDE_AUTHENV:-}" ] && printf 'entrypoint=%s key=%s token=%s\n' "${CLAUDE_CODE_ENTRYPOINT-unset}" "${ANTHROPIC_API_KEY:+set}" "${ANTHROPIC_AUTH_TOKEN:+set}" > "$FAKE_CLAUDE_AUTHENV"
s=${FAKE_CLAUDE_SLEEP:-5}
sid=""; prompt=""
while [ $# -gt 0 ]; do case "$1" in --session-id) sid=$2; shift 2 ;; -p) prompt=$2; shift 2 ;; *) shift ;; esac; done
[ -n "${FAKE_CLAUDE_FDS:-}" ] && { ls /dev/fd; echo "res=${LOOP_MACHINE_RES-unset}"; echo "periodic=${LOOP_PERIODIC_GATE-unset}"; } > "$FAKE_CLAUDE_FDS"
[ -n "${FAKE_CLAUDE_ENV:-}" ] && printf 'start=%s soft=%s\nworkerctx=%s\nprofile=%s\nbase=%s\nsession=%s arg=%s agent=%s\n' "${LOOP_ROUND_START-unset}" "${LOOP_ROUND_SOFT-unset}" "${LOOP_WORKER_CTX-unset}" "${LOOP_PROFILE-unset}" "${LOOP_ROUND_BASE-unset}" "${LOOP_SESSION_ID-unset}" "${sid:-none}" "${LOOP_AGENT-unset}" > "$FAKE_CLAUDE_ENV"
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
printf '{"type":"result","is_error":false,"num_turns":1,"total_cost_usd":0.01,"permission_denials":[],%s"result":"fake worker slept %ss\\nLOOP-STATUS: %s — fake worker (slept %ss)"}\n' "$CE" "$s" "${FAKE_CLAUDE_STATUS:-CONTINUE}" "$s"
