#!/bin/bash
# ctx-usage.sh — context use of the session that runs it (the run main session, or a worker: the
# runner passes it LOOP_CTX_WINDOW and LOOP_WORKER_CTX). Each agent adapter has agents/<name>-ctx.sh,
# which exits 3 when the caller is not one of its sessions; the first that recognises the caller answers.
# Usage: ctx-usage.sh [threshold-percent]
#   → "ctx=<tokens> window=<tokens> pct=<n> over=<yes|no> compacted=<n> model=… effort=… threshold=<n>
#      agent=<name> session=<id> window-tool=<yes|no> host=<name>"
#   host=<name>: the interactive host this session runs in; its capability table is hosts/<name>.md.
#   window-tool=yes: the host knows the real window only through its own tool (the run main session must
#   pass that percentage as `next --ctx`). ? marks a value it cannot know; it never guesses a window.
set -u
D=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for f in "$D"/agents/*-ctx.sh; do
  [ -f "$f" ] || continue
  OUT=$(bash "$f" "$@"); [ $? -eq 3 ] && continue
  echo "$OUT"; exit 0
done
echo "ctx=? window=? pct=? over=unknown (no known agent session) agent=none session= window-tool=no host=none"
