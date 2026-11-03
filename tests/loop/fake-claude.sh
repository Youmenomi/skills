#!/bin/bash
# fake-claude.sh — stands in for `claude -p` in script-layer cases (CLAUDE_BIN=tests/loop/fake-claude.sh):
# sleeps FAKE_CLAUDE_SLEEP seconds (default 5), then prints the JSON a real worker would.
# Any arguments are ignored. Nothing in the repo is touched.
# FAKE_CLAUDE_FDS=<file>: also write the open fds and LOOP_MACHINE_RES there (a worker must not inherit the lock fds).
s=${FAKE_CLAUDE_SLEEP:-5}
[ -n "${FAKE_CLAUDE_FDS:-}" ] && { ls /dev/fd; echo "res=${LOOP_MACHINE_RES-unset}"; } > "$FAKE_CLAUDE_FDS"
sleep "$s"
printf '{"type":"result","is_error":false,"num_turns":1,"total_cost_usd":0.01,"permission_denials":[],"result":"fake worker slept %ss\\nLOOP-STATUS: CONTINUE — fake worker (slept %ss)"}\n' "$s" "$s"
