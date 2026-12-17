#!/bin/bash
# check.sh — run before committing and in CI.
#   1. every skills/*/SKILL.md has frontmatter and name == directory
#   2. autoloop version: semver X.Y.Z in skills/autoloop/assets/VERSION, CHANGELOG has the section
#   3. change files: every changes/*.md declares type. On main (CI): none may be pending (main is
#      always a released state) and a change under skills/ needs one (CHECK_RANGE="<before>..HEAD").
#      On dev the change-file rule is not enforced; dev carries a single change file until release.
#   4. README pairs (English README.md + README.zh-TW.md) and shell syntax
#   5. the autoloop core names no agent or OS
#   6. every 〔capability〕 the interactive protocols use has a row in each hosts/*.md
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
fail=0
for f in skills/*/SKILL.md; do
  head -1 "$f" | grep -q '^---$' || { echo "FAIL $f: no frontmatter"; fail=1; }
  grep -q '^name: ' "$f" || { echo "FAIL $f: no name"; fail=1; }
  grep -q '^description: ' "$f" || { echo "FAIL $f: no description"; fail=1; }
  n=$(grep -m1 '^name: ' "$f" | sed 's/^name: *//; s/"//g'); d=$(basename "$(dirname "$f")")
  [ "$n" = "$d" ] || { echo "FAIL $f: name '$n' != directory '$d'"; fail=1; }
  # Claude Code substitutes $0, $1, … and $ARGUMENTS when it loads a skill: "$0.11" became "run.11".
  if grep -nE '\$([0-9]|ARGUMENTS)' "$f"; then echo "FAIL $f: \$<digit> or \$ARGUMENTS gets substituted at load time"; fail=1; fi
done

A=skills/autoloop/assets
V=$(cat $A/VERSION)
echo "autoloop version: $V"
echo "$V" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "FAIL: $A/VERSION '$V' is not X.Y.Z"; fail=1; }
grep -q "^## autoloop $V " CHANGELOG.md || { echo "FAIL: CHANGELOG has no '## autoloop $V' section"; fail=1; }

pending=$(ls changes/*.md 2>/dev/null | grep -v README || true)
# skills/ minus its READMEs (docs only, never read at run time): what needs a change file
SKILLS_CODE=(skills ":(exclude,glob)skills/**/README*.md")
for f in $pending; do
  grep -qE '^type: *(patch|minor|major) *$' "$f" || { echo "FAIL: $f needs a 'type: patch|minor|major' line"; fail=1; }
done
BRANCH=${CHECK_BRANCH:-$(git branch --show-current 2>/dev/null || true)}
if [ "$BRANCH" = main ] && [ -n "$pending" ]; then
  echo "FAIL: main must not carry pending change files (release first):"; echo "$pending" | sed 's/^/  /'; fail=1
elif [ "$BRANCH" = main ] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then   # dev: no change-file rule
  if [ -n "${CHECK_RANGE:-}" ]; then
    changed=$(git diff --name-only "$CHECK_RANGE" -- "${SKILLS_CODE[@]}" 2>/dev/null || true)
    bumped=$(git diff --name-only "$CHECK_RANGE" -- $A/VERSION 2>/dev/null || true)
    if [ -n "$changed" ] && [ -z "$pending" ] && [ -z "$bumped" ]; then
      echo "FAIL: $CHECK_RANGE changes skills/ without a changes/ file or a release:"; echo "$changed" | sed 's/^/  /'; fail=1
    fi
  elif ! git diff --quiet HEAD -- "${SKILLS_CODE[@]}" 2>/dev/null || [ -n "$(git ls-files --others --exclude-standard -- "${SKILLS_CODE[@]}")" ]; then
    # a working tree whose VERSION differs from HEAD is release.sh mid-flight: allowed
    if git diff --quiet HEAD -- $A/VERSION 2>/dev/null; then
      [ -n "$pending" ] || { echo "FAIL: skills/ changed but changes/ has no pending file (add changes/<slug>.md with 'type:')"; fail=1; }
    fi
  fi
fi

# README pairs: every README.md (root and each skill) has a README.zh-TW.md beside it, each linking the other
for r in README.md skills/*/README.md; do
  [ -f "$r" ] || continue; z=$(dirname "$r")/README.zh-TW.md
  [ -f "$z" ] || { echo "FAIL: $r has no README.zh-TW.md beside it"; fail=1; continue; }
  head -3 "$r" | grep -q "(README.zh-TW.md)" || { echo "FAIL: $r does not link README.zh-TW.md near the top"; fail=1; }
  head -3 "$z" | grep -q "(README.md)" || { echo "FAIL: $z does not link README.md near the top"; fail=1; }
done

for s in skills/*/assets/*.sh skills/*/assets/agents/*.sh skills/*/assets/os/*.sh install.sh tools/release.sh; do bash -n "$s" || { echo "FAIL: syntax $s"; fail=1; }; done

# 5. autoloop core is platform-free: the runner, next.pl, ctx-usage.sh and the worker prompts' main files
#    name no agent or OS. Those details live in assets/agents/<name>.{sh,md}, assets/os/<name>.sh and
#    assets/hosts/<name>.md (RUNNER.md 第 0 節).
CORE="$A/run-round.sh $A/next.pl $A/ctx-usage.sh $A/implement.md $A/decide.md $A/accept.md $A/reviewer.md $A/visual-qa.md"
if grep -nHiE 'claude|codex|setpgrp|lsof|/proc/|sysctl|uuidgen|(^|[^a-z_])ps -|stat -[cf] ' $CORE; then
  echo "FAIL: platform words in the autoloop core (move them to an agents/, os/ or hosts/ file)"; fail=1
fi
# 6. every capability the interactive protocols name as 〔…〕 has a row in every host table (hosts/*.md),
#    so a protocol never asks for something a host does not say how to do.
CAPS=$(perl -CSD -Mutf8 -ne 'print "$1\n" while /〔([^〕…]+)〕/g' skills/autoloop/SKILL.md $A/run.md $A/run-start.md $A/resolve.md $A/audit.md $A/init.md $A/next.pl | sort -u)
for h in $A/hosts/*.md; do
  HAVE=$(perl -CSD -Mutf8 -ne 'next unless /^\| 〔/; my ($c) = split /\|/, substr($_, 1); print "$1\n" while $c =~ /〔([^〕]+)〕/g' "$h" | sort -u)
  MISS=$(comm -23 <(echo "$CAPS") <(echo "$HAVE"))
  [ -z "$MISS" ] || { echo "FAIL: $h has no row for: $(echo $MISS)"; fail=1; }
done
[ "$fail" = 0 ] && echo "OK" || exit 1
