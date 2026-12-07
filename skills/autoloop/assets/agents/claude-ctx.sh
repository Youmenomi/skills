#!/bin/bash
# agents/claude-ctx.sh — context use of the CURRENT Claude Code session (called by ctx-usage.sh).
#   Exit 3 (nothing printed) when the caller is not a Claude Code session (neither CLAUDE_CODE_SESSION_ID
#   nor CLAUDE_CODE_ENTRYPOINT).
#   Source of truth: the last assistant message's usage in the session transcript
#   (input + cache_read + cache_creation = tokens sent in the latest request).
#   effort is $CLAUDE_EFFORT, which Claude Code sets to the session's low/medium/high/xhigh/max;
#   compacted counts the automatic/manual compactions recorded in the transcript.
# Argument: the threshold in tokens (default 300000); over=yes once the latest request reached it.
# Thresholds are token counts, not a share of the window: the window a host reports changes with its
# settings (the desktop app's auto-compact window) and between models, the token count does not.
set -u
THRESH=${1:-300000}
SID=${CLAUDE_CODE_SESSION_ID:-}
[ -z "$SID" ] && [ -z "${CLAUDE_CODE_ENTRYPOINT:-}" ] && exit 3
# In the desktop app the main session reads its context with its own tool (get_usage's tokensUsed,
# passed to `next --ctx`).
WT=no; [ "${CLAUDE_CODE_ENTRYPOINT:-}" = claude-desktop ] && WT=yes
TAIL="agent=claude session=${SID:-none} window-tool=$WT host=claude-code"   # host: hosts/claude-code.md
[ -z "$SID" ] && { echo "ctx=? over=unknown (no CLAUDE_CODE_SESSION_ID) $TAIL"; exit 0; }
CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
PROJ=$(pwd -P | sed 's#[/.]#-#g')   # ~/.claude/projects encodes the cwd this way
F=$(ls -t "$CFG/projects/$PROJ/$SID.jsonl" 2>/dev/null | head -1)
[ -z "$F" ] && F=$(ls -t "$CFG"/projects/*/"$SID".jsonl 2>/dev/null | head -1)
[ -z "$F" ] && { echo "ctx=? over=unknown (transcript not found for $SID) $TAIL"; exit 0; }
read -r CTX MODEL < <(grep '"type":"assistant"' "$F" | tail -1 | perl -MJSON::PP -ne '
  my $j = eval { JSON::PP->new->utf8->decode($_) } or exit;
  my $u = $j->{message}{usage} or exit;
  print +($u->{input_tokens} // 0) + ($u->{cache_read_input_tokens} // 0) + ($u->{cache_creation_input_tokens} // 0),
        " ", $j->{message}{model} // "", "\n";' 2>/dev/null)
[ -z "${CTX:-}" ] && { echo "ctx=? over=unknown (no usage in transcript) $TAIL"; exit 0; }
MODEL=${MODEL:-}
COMP=$(grep -c '"compactMetadata"' "$F" 2>/dev/null); COMP=${COMP:-0}
OVER=no; [ "$CTX" -ge "$THRESH" ] && OVER=yes
echo "ctx=$CTX over=$OVER compacted=$COMP model=$MODEL effort=${CLAUDE_EFFORT:-?} threshold=$THRESH $TAIL"
