#!/bin/bash
# sandbox.sh — make a fresh test repo at <repo>/.sandbox/<name> (untracked, gitignored).
# The skill is linked in at repo level (.claude/skills/autoloop → <repo>/skills/autoloop), so a
# sandbox always runs the working copy you are editing: no install.sh, no --prompt override.
#
#   tests/loop/sandbox.sh [--no-init|--empty] [name]
#     (default)   copy of tests/loop/harness, already initialized (.autoloop/install.json, allow rule, and the
#                 worker models from your LOOP_MODEL_* / LOOP_EFFORT_* environment if set, in .autoloop.json)
#     --no-init   copy of the harness without .autoloop.json / install state / allow rule → test `/autoloop init` on an existing harness
#     --empty     empty repo with only the skill link → test `/autoloop init` on a new repo
#     name        default t-<timestamp>; an existing sandbox is never overwritten
#   tests/loop/sandbox.sh --clean    remove every sandbox (run `$RR sweep` in it first if a round is live)
set -eu
REPO=$(cd "$(dirname "$0")/../.." && pwd)
BASE=$REPO/.sandbox
FIXTURE=$REPO/tests/loop/harness
SKILL=$REPO/skills/autoloop

MODE=init
case "${1:-}" in
  --clean) rm -rf "$BASE"; echo "removed $BASE"; exit 0 ;;
  --no-init) MODE=no-init; shift ;;
  --empty) MODE=empty; shift ;;
  -*) echo "usage: sandbox.sh [--no-init|--empty] [name] | --clean" >&2; exit 2 ;;
esac
NAME=${1:-t-$(date +%Y%m%d-%H%M%S)}
DIR=$BASE/$NAME
[ -e "$DIR" ] && { echo "$DIR already exists; pick another name or run --clean" >&2; exit 1; }
mkdir -p "$DIR"

if [ "$MODE" = empty ]; then
  mkdir -p "$DIR/.claude"
else
  cp -R "$FIXTURE/." "$DIR/"
fi
mkdir -p "$DIR/.claude/skills"
ln -s "$SKILL" "$DIR/.claude/skills/autoloop"

A=.claude/skills/autoloop/assets
# The link points at the working copy, so give it a build id (ignored by git) and record it in the
# install state exactly as install.sh + /autoloop init would.
echo "$(git -C "$REPO" describe --always --dirty 2>/dev/null || echo sandbox).sandbox.$(date -u +%Y%m%dT%H%M%SZ)" > "$SKILL/assets/BUILD"
if [ "$MODE" = init ]; then
  # install state (not tracked) and the repo's rules (.autoloop.json, tracked), as /autoloop init writes them
  mkdir -p "$DIR/.autoloop"
  printf '{"version":"%s","build":"%s","assets":"%s"}\n' "$(cat "$SKILL/assets/VERSION")" "$(cat "$SKILL/assets/BUILD")" "$A" > "$DIR/.autoloop/install.json"
  # Worker models: copied from the caller's LOOP_MODEL_* / LOOP_EFFORT_* (run-round.sh has no fallback).
  CFG=""; MISSING=""
  for v in LOOP_MODEL_IMPLEMENT LOOP_EFFORT_IMPLEMENT LOOP_MODEL_DECIDE LOOP_EFFORT_DECIDE LOOP_MODEL_MAIN LOOP_EFFORT_MAIN; do
    if [ -n "${!v:-}" ]; then CFG="$CFG${CFG:+,}\n  \"$v\": \"${!v}\""; else MISSING="$MISSING $v"; fi
  done
  printf '{%b\n}\n' "$CFG" > "$DIR/.autoloop.json"
  printf '{\n  "permissions": {\n    "allow": [\n      "Bash(bash %s/run-round.sh *)"\n    ]\n  }\n}\n' "$A" > "$DIR/.claude/settings.json"
else
  rm -f "$DIR/.claude/settings.json"
fi

cd "$DIR"
git init -q
echo .claude/skills/ >> .git/info/exclude   # the link is a test fixture, not part of the sandbox repo
git add -A
git -c user.name=sandbox -c user.email=sandbox@localhost commit -qm "sandbox: $MODE"
echo "sandbox ready: $DIR ($MODE, skill → working copy $(cat "$SKILL/assets/VERSION"))"
echo "next: cd $DIR   RR=$A/run-round.sh"
[ "$MODE" = init ] && echo "      bash \$RR check   # expect: check: ... would-kill=[]"
[ "$MODE" = init ] && [ -n "${MISSING:-}" ] && echo "note: not set, so rounds need them inline or --model/--effort:$MISSING"
[ "$MODE" = init ] || echo "      open a Claude Code session in that folder and run /autoloop init"
