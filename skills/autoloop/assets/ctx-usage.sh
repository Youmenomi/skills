#!/bin/bash
# ctx-usage.sh — approximate context usage of the CURRENT Claude Code session.
#   source of truth: the last assistant message's usage in the session transcript
#   (input + cache_read + cache_creation = tokens sent in the latest request).
# Usage: ctx-usage.sh [threshold-percent]   → prints "ctx=<tokens> window=<tokens> pct=<n> over=<yes|no> compacted=<n> model=… effort=…"
#        (effort is $CLAUDE_EFFORT, which Claude Code sets to the session's low/medium/high/xhigh/max;
#         compacted counts the automatic/manual compactions recorded in the transcript)
# Env:   LOOP_CTX_WINDOW overrides the window size (tokens).
set -u
THRESH=${1:-75}
SID=${CLAUDE_CODE_SESSION_ID:-}
[ -z "$SID" ] && { echo "ctx=? window=? pct=? over=unknown (no CLAUDE_CODE_SESSION_ID)"; exit 0; }
PROJ=$(pwd -P | sed 's#[/.]#-#g')   # ~/.claude/projects encodes the cwd this way
F=$(ls -t "$HOME/.claude/projects/$PROJ/$SID.jsonl" 2>/dev/null | head -1)
[ -z "$F" ] && F=$(ls -t "$HOME"/.claude/projects/*/"$SID".jsonl 2>/dev/null | head -1)
[ -z "$F" ] && { echo "ctx=? window=? pct=? over=unknown (transcript not found for $SID)"; exit 0; }
read -r CTX MODEL < <(grep '"type":"assistant"' "$F" | tail -1 | perl -MJSON::PP -ne '
  my $j = eval { JSON::PP->new->utf8->decode($_) } or exit;
  my $u = $j->{message}{usage} or exit;
  print +($u->{input_tokens} // 0) + ($u->{cache_read_input_tokens} // 0) + ($u->{cache_creation_input_tokens} // 0),
        " ", $j->{message}{model} // "", "\n";' 2>/dev/null)
[ -z "${CTX:-}" ] && { echo "ctx=? window=? pct=? over=unknown (no usage in transcript)"; exit 0; }
MODEL=${MODEL:-}
# Window size: the idle-compaction threshold, not the model's window. The Claude 5 family has a 1M
# window, but Claude Code's idle compaction (on by default, `idleCompaction` in the settings
# reference) compacts an interactive session whose context has reached CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS
# (default 200,000) once it has sat idle about an hour. A loop main session idles that long on every
# long round and every park, so that threshold is its real limit (observed 2026-10-30: 25 of 26
# compactions on this machine were idle ones at 204k–700k). LOOP_CTX_WINDOW overrides.
WIN=${LOOP_CTX_WINDOW:-${CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS:-200000}}
PCT=$(( CTX * 100 / WIN ))
COMP=$(grep -c '"compactMetadata"' "$F" 2>/dev/null); COMP=${COMP:-0}
OVER=no; [ "$PCT" -ge "$THRESH" ] && OVER=yes
echo "ctx=$CTX window=$WIN pct=$PCT over=$OVER compacted=$COMP model=$MODEL effort=${CLAUDE_EFFORT:-?} threshold=$THRESH"
