#!/bin/bash
# agents/claude-ctx.sh — context use of the CURRENT Claude Code session (called by ctx-usage.sh).
#   Exit 3 (nothing printed) when the caller is not a Claude Code session (neither CLAUDE_CODE_SESSION_ID
#   nor CLAUDE_CODE_ENTRYPOINT).
#   Source of truth: the last assistant message's usage in the session transcript
#   (input + cache_read + cache_creation = tokens sent in the latest request).
#   effort is $CLAUDE_EFFORT, which Claude Code sets to the session's low/medium/high/xhigh/max;
#   compacted counts the automatic/manual compactions recorded in the transcript.
# Env: LOOP_CTX_WINDOW: the window size (tokens). Without it pct=? — this script does not guess.
set -u
THRESH=${1:-30}
SID=${CLAUDE_CODE_SESSION_ID:-}
[ -z "$SID" ] && [ -z "${CLAUDE_CODE_ENTRYPOINT:-}" ] && exit 3
# In the desktop app the real window is known only from get_usage (the main session passes its
# percentUsed to `next --ctx`).
WT=no; [ "${CLAUDE_CODE_ENTRYPOINT:-}" = claude-desktop ] && WT=yes
TAIL="agent=claude session=${SID:-none} window-tool=$WT host=claude-code"   # host: hosts/claude-code.md
[ -z "$SID" ] && { echo "ctx=? window=? pct=? over=unknown (no CLAUDE_CODE_SESSION_ID) $TAIL"; exit 0; }
CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
PROJ=$(pwd -P | sed 's#[/.]#-#g')   # ~/.claude/projects encodes the cwd this way
F=$(ls -t "$CFG/projects/$PROJ/$SID.jsonl" 2>/dev/null | head -1)
[ -z "$F" ] && F=$(ls -t "$CFG"/projects/*/"$SID".jsonl 2>/dev/null | head -1)
[ -z "$F" ] && { echo "ctx=? window=? pct=? over=unknown (transcript not found for $SID) $TAIL"; exit 0; }
read -r CTX MODEL < <(grep '"type":"assistant"' "$F" | tail -1 | perl -MJSON::PP -ne '
  my $j = eval { JSON::PP->new->utf8->decode($_) } or exit;
  my $u = $j->{message}{usage} or exit;
  print +($u->{input_tokens} // 0) + ($u->{cache_read_input_tokens} // 0) + ($u->{cache_creation_input_tokens} // 0),
        " ", $j->{message}{model} // "", "\n";' 2>/dev/null)
[ -z "${CTX:-}" ] && { echo "ctx=? window=? pct=? over=unknown (no usage in transcript) $TAIL"; exit 0; }
MODEL=${MODEL:-}
# Window size: not guessed from the model name — windows change between models and releases, and the
# skill is not pinned to either; only computed when LOOP_CTX_WINDOW says how big the window is.
COMP=$(grep -c '"compactMetadata"' "$F" 2>/dev/null); COMP=${COMP:-0}
WIN=${LOOP_CTX_WINDOW:-}
if [[ "$WIN" =~ ^[1-9][0-9]*$ ]]; then
  PCT=$(( CTX * 100 / WIN )); OVER=no; [ "$PCT" -ge "$THRESH" ] && OVER=yes
else
  WIN='?'; PCT='?'; OVER=unknown
fi
echo "ctx=$CTX window=$WIN pct=$PCT over=$OVER compacted=$COMP model=$MODEL effort=${CLAUDE_EFFORT:-?} threshold=$THRESH $TAIL"
