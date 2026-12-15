#!/bin/bash
# release.sh — release autoloop from the pending change files.
#
#   changes/<slug>.md   frontmatter `type: patch|minor|major` and `tested: <CASES.md numbers>`
#                       (optional `untested: …` with a reason), then one line for the CHANGELOG
#   bump = highest type among pending files (semver: patch = fix, minor = feature, major = incompatible)
#   Run the sandbox cases from tests/loop/CASES.md ("分層" table) BEFORE this script and record them
#   in `tested:`; a pending file without it is refused here.
#   every release needs /autoloop init in each repo: .autoloop/install.json carries the full
#   version and /autoloop run requires an exact match.
#
# Releases are made here, on this machine (the real-worker sandbox runs behind `tested:` can only run
# here); CI only verifies. Run it on the dev branch with a clean tree. It first runs every script-layer
# suite (tests/loop/run-all.sh, about 10 minutes) and stops on any
# failure, then bumps skills/autoloop/assets/VERSION, rewrites CHANGELOG, removes the change files,
# runs check.sh, commits, tags autoloop-v<X.Y.Z>, and fast-forwards main (creating it when this clone
# has none). dev goes into main by fast-forward only. Push yourself: git push origin dev main --follow-tags
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
A=skills/autoloop/assets
pending=$(ls changes/*.md 2>/dev/null | grep -v README || true)
[ -n "$pending" ] || { echo "nothing to release: changes/ has no pending file"; exit 1; }
git diff --quiet HEAD -- . || { echo "commit or stash your working tree first"; exit 1; }
BR=$(git branch --show-current)
[ "$BR" = dev ] || { echo "run it on dev (now on ${BR:-a detached HEAD})"; exit 1; }

bump=patch
for f in $pending; do
  t=$(sed -nE 's/^type: *(patch|minor|major) *$/\1/p' "$f" | head -1)   # -E: BSD sed has no \| in BRE
  [ -n "$t" ] || { echo "FAIL: $f has no 'type: patch|minor|major' frontmatter line"; exit 1; }
  tested=$(sed -nE 's/^tested: *(.+[^ ]) *$/\1/p' "$f" | head -1)
  [ -n "$tested" ] || { echo "FAIL: $f has no 'tested: <case numbers>' line — run the sandbox cases in tests/loop/CASES.md first, then record them"; exit 1; }
  case "$t" in major) bump=major ;; minor) [ "$bump" = major ] || bump=minor ;; esac
done
echo "running every script-layer suite first (tests/loop/run-all.sh)…"
bash tests/loop/run-all.sh || { echo "not released: a script-layer suite failed (see above); fix it and run release.sh again"; exit 1; }
git diff --quiet HEAD -- . || { echo "not released: the test run changed tracked files (git status); the suites must not write into the repo"; exit 1; }
OLD=$(cat $A/VERSION)
IFS=. read -r MA MI PA <<< "$OLD"
case "$bump" in major) MA=$((MA+1)); MI=0; PA=0 ;; minor) MI=$((MI+1)); PA=0 ;; patch) PA=$((PA+1)) ;; esac
NEW="$MA.$MI.$PA"; DATE=$(date +%F)

{
  echo "# Changelog"; echo
  echo "## autoloop $NEW — $DATE ($bump)"; echo
  for f in $pending; do
    t=$(sed -nE 's/^type: *(.*) *$/\1/p' "$f" | head -1)
    body=$(awk 'BEGIN{fm=0} /^---$/{fm++; next} fm!=1{print}' "$f" | sed '/^[[:space:]]*$/d' | tr '\n' ' ' | sed 's/ *$//')
    tested=$(sed -nE 's/^tested: *(.+[^ ]) *$/\1/p' "$f" | head -1)
    untested=$(sed -nE 's/^untested: *(.+[^ ]) *$/\1/p' "$f" | head -1)
    echo "- ($t) $body（tested: $tested${untested:+；untested: $untested}）"
  done
  echo
  tail -n +2 CHANGELOG.md
} > CHANGELOG.new && mv CHANGELOG.new CHANGELOG.md
echo "$NEW" > $A/VERSION
git rm -q $pending
bash tools/check.sh
git add CHANGELOG.md $A/VERSION
git commit -qm "autoloop $NEW" -m "$(for f in $pending; do echo "- $(basename "$f" .md)"; done)"
git tag -a -m "autoloop $NEW" "autoloop-v$NEW"   # annotated: `git push --follow-tags` pushes only annotated tags
FF="main fast-forwarded"
if ! git rev-parse -q --verify refs/heads/main >/dev/null; then
  git branch main "$BR"; FF="main created at the release commit"
elif git merge-base --is-ancestor main "$BR"; then
  git branch -f main "$BR"   # main is an ancestor: this is a fast-forward
else
  FF="main NOT fast-forwarded: it is not an ancestor of $BR (unrelated or diverged history); sort it out by hand"
fi
echo "released autoloop $NEW ($bump) → tag autoloop-v$NEW; $FF."
echo "next: git push origin $BR main --follow-tags; ./install.sh; then /autoloop init in every repo (.autoloop/install.json must say $NEW)"
