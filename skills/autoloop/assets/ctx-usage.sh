#!/bin/bash
# ctx-usage.sh — context use of the session that runs it (the run main session, or a worker: the
# runner passes it LOOP_WORKER_CTX). Each agent adapter has agents/<name>-ctx.sh,
# which exits 3 when the caller is not one of its sessions; the first that recognises the caller answers.
# Usage: ctx-usage.sh [threshold-tokens]   (default 300000)
#   → "ctx=<tokens> over=<yes|no> compacted=<n> model=… effort=… threshold=<tokens>
#      agent=<name> session=<id> window-tool=<yes|no> host=<name>"
#   host=<name>: the interactive host this session runs in; its capability table is hosts/<name>.md.
#   window-tool=yes: the host has its own context tool (the run main session must pass its token count
#   as `next --ctx`). ? marks a value it cannot know.
set -u
D=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for f in "$D"/agents/*-ctx.sh; do
  [ -f "$f" ] || continue
  OUT=$(bash "$f" "$@"); [ $? -eq 3 ] && continue
  echo "$OUT"; exit 0
done
echo "ctx=? over=unknown (no known agent session) agent=none session= window-tool=no host=none"
