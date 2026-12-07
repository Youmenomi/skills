#!/bin/bash
# install.sh — copy skills/<name>/ into ~/.claude/skills/<name>/.
# Works from a clone (./install.sh) or piped from GitHub:
#   curl -fsSL https://raw.githubusercontent.com/Youmenomi/skills/main/install.sh | bash
set -eu
REPO=${SKILLS_REPO:-Youmenomi/skills}
DEST=${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}

SRC=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)
if [ -z "$SRC" ] || [ ! -d "$SRC/skills" ]; then
  # Not running from a clone: fetch the repository tarball into a temp dir.
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  echo "downloading $REPO ..."
  curl -fsSL "https://github.com/$REPO/archive/refs/heads/main.tar.gz" | tar -xz -C "$TMP"
  SRC=$(ls -d "$TMP"/*/ | head -1)
fi

mkdir -p "$DEST"
# Build id of this install: <git describe --always --dirty>.<UTC time>, or tarball.<UTC time> when
# not installing from a clone. Written to <skill>/assets/BUILD; /autoloop init records it in each
# repo's .autoloop/install.json and run-round.sh refuses to start a round when it differs, so every
# reinstall (same VERSION or not) stops running loops at their next round until init is rerun.
G=$(git -C "$SRC" describe --always --dirty 2>/dev/null) || G=tarball
BUILD="$G.$(date -u +%Y%m%dT%H%M%SZ)"
installed=""
for d in "$SRC"/skills/*/; do
  name=$(basename "$d")
  [ -f "$d/SKILL.md" ] || continue
  rm -rf "$DEST/$name"
  cp -R "$d" "$DEST/$name"
  [ -d "$DEST/$name/assets" ] && echo "$BUILD" > "$DEST/$name/assets/BUILD"
  installed="$installed $name"
done
echo "installed:$installed → $DEST (build $BUILD)"
echo "next: in each repo you want to automate, run /autoloop init in Claude Code, then /autoloop run."
echo "      repos initialised with an earlier build stop at their next round until /autoloop init is rerun."
