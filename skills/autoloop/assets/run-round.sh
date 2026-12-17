#!/bin/bash
# autoloop run-round.sh — start ONE loop round as an independent worker process (an agent CLI run once,
# headless). Lives in the installed skill's assets/; /autoloop run calls it directly from the repo root.
# Version: VERSION next to this file. This file is the platform-free core: how a worker is started and
# read is in agents/<name>.sh, how processes, files and locks work on this OS in os/<name>.sh
# (RUNNER.md is the contract both follow).
#
#   run-round.sh <implement|decide|accept|sweep|check> [--model ID] [--effort L] [--stall SEC]
#                                   [--budget USD] [--prompt FILE] [--mode exclusive|shared|off]
#                                   [--res NAME,…] [--wait-max SEC] [--stalled <round>] [--milestone <ID>]
#   run-round.sh state <key>=<value>...   merge keys into .autoloop/main.json (the run main session's)
#   run-round.sh next [--start] [--exit N] [--hold-timeout] [--ctx TOKENS]   the main session's next step (next.pl)
#   run-round.sh wait-hold [--idle SEC] [--max SEC] [--poll SEC]     block until .autoloop/hold is gone
#   run-round.sh wait-parked [--max SEC] [--poll SEC]                block until .autoloop/parked is gone
#   run-round.sh wait-round [--max SEC] [--poll SEC]                 block until no round is running in this repo
#   run-round.sh wait-queue [--max SEC] [--poll SEC]                 block until this repo's round is past the queue
#   run-round.sh wait-long [--soft SEC] [--poll SEC]                            block until this repo's implement round has run LOOP_ROUND_SOFT minutes
#   run-round.sh gates [run <tier> [--covered-by T,…] [--note X] -- <cmd…>]   the worker's gate ledger
#   run-round.sh items <save <ID> -m MSG -- <path…>|drop <ID>|list|commit|reset>   several PLAN items in one round
#   run-round.sh settings                                            the repo's loop settings as one fixed table (init's report)
#
# The repo's allow rule for this script (written by init in the host agent's own format) matches a
# prefix of the whole command string, so every call starts with `bash <assets>/run-round.sh` exactly.
# `state`, `wait-hold`, `wait-parked`, `wait-round` and `wait-queue` exist so every per-round command of the main session (and
# its long background waits) goes through the same rule instead of the auto-mode classifier.
#
# Exit codes: 0 round process finished (read the summary for its outcome)
#             75 another round is already running in this repo
#             76 on hold: /autoloop resolve is writing a decision (.autoloop/hold); start nothing
#             77 mismatch: the repo's install state (.autoloop/install.json) version/build differs from
#                this skill's VERSION/BUILD (the skill was reinstalled): run /autoloop init, then a new /autoloop run
#             78 not enough free disk space (LOOP_DISK_MIN; check prints disk=low:<free><<min>): start nothing
#             79 the worker would not sign in the way LOOP_WORKER_AUTH says (check prints worker-auth=<mode>:<actual>)
#             130 the round was interrupted (TaskStop, Ctrl-C, kill)
#             124 the worker stalled (no progress for the stall window, or only wait heartbeats for
#                 LOOP_WAIT_MAX) and was killed; .autoloop/logs/<ts>-<role>.tail.txt says where it was
#             2 bad usage / missing files / .autoloop/ not gitignored
#
# What it guarantees, whoever the worker is:
#   - an implement round holds the machine slot (one flock shared by every repo on this machine)
#     for the worker's whole life: a round whose PLAN item is tagged [獨占] runs alone, every
#     other round shares the machine with the other repos' shared rounds; a round whose item is
#     tagged [獨占:<名稱>] also holds that named resource (a phone) alone, while still sharing the machine
#   - the worker runs in its own process group; there is no wall-clock limit: only a worker that
#     makes no progress for LOOP_STALL seconds is killed (whole group), however long the round runs;
#     a repo script that waits on purpose (load, a device, a lock) writes $LOOP_WAIT_BEAT to say so
#   - after the worker exits, leftover processes whose cwd is inside this repo are killed
#     (the app's own processes and this script's ancestors are never touched)
#   - a .loop.lock left behind by a dead worker is removed
#   - the worker's JSON goes to .autoloop/logs/<ts>-<role>.json, a one-line summary next to it
#   - the worker gets its own scratch directory (LOOP_SCRATCH), removed when the round ends with CONTINUE;
#     no round starts with less than LOOP_DISK_MIN free
#
# Everything autoloop itself keeps in the repo lives in .autoloop/ (gitignored): round.pid, phase, hold,
# parked, main.json (the main session's), gates.log (the workers'), logs/, scratch/. STOP and .loop.lock stay at the root: the repo's own
# harness (start script, instruction file, gate heartbeat) uses them. The harness only tests whether
# STOP exists; autoloop writers put one line in it (`by=resolve|run|decide|accept session=<id> at=<ISO> ...`)
# so `check` can say whose it is. An empty or unrecognised STOP counts as the user's.
set -u
LOOP_HOME=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   # prompts, VERSION and BUILD live here
ROOT=${LOOP_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}
cd "$ROOT" || exit 2
# OS adapter: os/posix.sh (macOS, Linux) unless LOOP_OS names another os/<name>.sh.
OSA=$LOOP_HOME/os/${LOOP_OS:-posix}.sh
[ -f "$OSA" ] || { echo "no OS adapter $OSA (LOOP_OS=${LOOP_OS:-})" >&2; exit 2; }
. "$OSA"
# Settings, three kinds (TODO.md 通用版「設定與標記」):
#   - the repo's rules: .autoloop.json at the root (tracked; a flat JSON object of LOOP_* keys);
#   - personal overrides: .autoloop/local.json (same shape, not tracked; wins over the repo's rules);
#   - install state: .autoloop/install.json (version, build, assets of the skill init ran with; not tracked).
# A LOOP_* already in this process's environment wins over both files. Every LOOP_* found is exported,
# so the worker and the repo's own scripts see the same values. ENV_LOOP_KEYS: the ones the environment
# gave (the settings table says so).
CONFIG=$ROOT/.autoloop.json; LOCAL_CONFIG=$ROOT/.autoloop/local.json; INSTALL=$ROOT/.autoloop/install.json
ENV_LOOP_KEYS=" $(compgen -e | grep '^LOOP_' | tr '\n' ' ')"
while IFS= read -r -d '' k && IFS= read -r -d '' v; do
  [ -n "${!k+x}" ] || export "$k=$v"
done < <(perl -MJSON::PP -e '
  my %v;
  for my $f (@ARGV) { open my $in, "<:raw", $f or next; local $/; my $j = eval { JSON::PP->new->utf8->decode(<$in>) };
    next unless ref $j eq "HASH";
    for (keys %$j) { next unless /^LOOP_[A-Z0-9_]+$/; my $x = $j->{$_}; next if ref $x && !JSON::PP::is_bool($x); $v{$_} = defined $x ? "$x" : "" } }
  binmode STDOUT; for my $k (sort keys %v) { my $x = $v{$k}; utf8::encode($x); print "$k\0$x\0" }' "$CONFIG" "$LOCAL_CONFIG" 2>/dev/null)
# Identity of this installed skill: VERSION is semver and only moves on a release; BUILD is written
# by install.sh / sandbox.sh at install time (git describe + timestamp), so every reinstall is a new
# build. /autoloop init records both in .autoloop/install.json; a round starts only when both match.
VERSION=$(cat "$LOOP_HOME/VERSION" 2>/dev/null || echo none)
BUILD=$(cat "$LOOP_HOME/BUILD" 2>/dev/null || echo none)
marker_field() { sed -nE "s/.*\"$1\" *: *\"([^\"]*)\".*/\\1/p" "$INSTALL" 2>/dev/null | head -1; }
MV=$(marker_field version); MB=$(marker_field build); [ -n "$MB" ] || MB=none

ROLE=${1:-}; shift || true
case "$ROLE" in
  # Models/efforts come from the repo's settings (LOOP_MODEL_IMPLEMENT, LOOP_EFFORT_IMPLEMENT,
  # LOOP_MODEL_DECIDE, LOOP_EFFORT_DECIDE), chosen at /autoloop init against the role requirements in
  # SKILL.md. There is deliberately no fallback: unset means not initialised.
  implement) MODEL=${LOOP_MODEL_IMPLEMENT:-}; EFFORT=${LOOP_EFFORT_IMPLEMENT:-}; PROMPT="$LOOP_HOME/implement.md" ;;
  decide)    MODEL=${LOOP_MODEL_DECIDE:-}; EFFORT=${LOOP_EFFORT_DECIDE:-}; PROMPT="$LOOP_HOME/decide.md" ;;
  # milestone acceptance (accept.md): black-box use of the product once a PLAN item marked
  # `- 里程碑：` is DONE; judgement work, so the decide round's model, like resolve and audit
  accept)    MODEL=${LOOP_MODEL_DECIDE:-}; EFFORT=${LOOP_EFFORT_DECIDE:-}; PROMPT="$LOOP_HOME/accept.md" ;;
  sweep) ;;  # cleanup only: kill leftovers under this repo, remove dead locks, start nothing
  check) ;;  # read-only: report prerequisites, round state and what sweep would kill; changes nothing
  state) STATE_ARGS=("$@"); set -- ;;  # write .autoloop/main.json only; key=value pairs, not options
  next) NEXT_ARGS=("$@"); set -- ;;    # read-only: check + newest summary + main.json → the main session's next step
  wait-hold|wait-parked) ;;  # block until the marker is gone (exit 0) or the wait times out (exit 1); read-only
  wait-round) ;;  # block until no live round.pid (exit 0) or the wait times out (exit 1); read-only
  wait-queue) ;;  # block until this repo's implement round is past the machine queue (exit 0); read-only
  wait-long) ;;   # block until this repo's implement round has run LOOP_ROUND_SOFT minutes (exit 0); read-only
  gates) GATES_ARGS=("$@"); set -- ;;  # the worker's gate ledger (.autoloop/gates.log); not options
  review-package) RP_ARGS=("$@"); set -- ;;  # the reviewer's diff file (.autoloop/review/); not options
  items) ITEMS_ARGS=("$@"); set -- ;;  # one round, several PLAN items: per-item patches (.autoloop/items/); not options
  settings) [ $# -eq 0 ] || { echo "usage: run-round.sh settings" >&2; exit 2; } ;;  # read-only: the settings table
  *) echo "usage: run-round.sh <implement|decide|accept|sweep|check> [--model ID] [--effort L] [--stall SEC] [--wait-max SEC] [--budget USD] [--prompt FILE] [--stalled <round>] [--milestone <ID>] [--periodic] | run-round.sh state <key>=<value>... | run-round.sh next [--start] [--exit N] [--hold-timeout] [--ctx PCT] | run-round.sh wait-hold|wait-parked [--idle SEC] [--max SEC] [--poll SEC] | run-round.sh wait-round [--max SEC] [--poll SEC] | run-round.sh wait-queue [--max SEC] [--poll SEC] | run-round.sh wait-long [--soft SEC] [--poll SEC] | run-round.sh gates [run <tier> [--covered-by T,...] [--note X] -- <command...>] | run-round.sh review-package [--since <tree>] | run-round.sh items <save <ID> -m MSG -- <path...>|drop <ID>|list|commit|reset> | run-round.sh settings" >&2; exit 2 ;;
esac
# The agent that runs this role's worker: LOOP_AGENT_IMPLEMENT for implement rounds, LOOP_AGENT_DECIDE for
# decide and accept rounds (default: the name in agents/DEFAULT); the other subcommands use the implement agent's adapter
# (sweep's list of processes never to kill, check's subagent comparison). One adapter per name in agents/.
DEFAULT_AGENT=$(head -1 "$LOOP_HOME/agents/DEFAULT" 2>/dev/null)
case "$ROLE" in decide|accept) AGENT=${LOOP_AGENT_DECIDE:-$DEFAULT_AGENT} ;; *) AGENT=${LOOP_AGENT_IMPLEMENT:-$DEFAULT_AGENT} ;; esac
agent_names() { local f n; for f in "$LOOP_HOME"/agents/*.sh; do n=${f##*/}; n=${n%.sh}; case "$n" in *-ctx) ;; *) echo "$n" ;; esac; done; }   # adapters (not the <name>-ctx.sh helpers)
AGA=$LOOP_HOME/agents/$AGENT.sh
[[ "$AGENT" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] && [[ "$AGENT" != *-ctx ]] && [ -f "$AGA" ] || { echo "no agent adapter $AGA (LOOP_AGENT_IMPLEMENT / LOOP_AGENT_DECIDE)" >&2; exit 2; }
. "$AGA"
# wait-hold / wait-parked knobs. The protocol fixes them (run.md): a hold counts as abandoned when
# max(marker mtime, start of the wait) is HOLD_IDLE seconds ago, and the wait gives up after
# HOLD_MAX seconds in all; a parked wait gives up after PARKED_MAX seconds. The options only exist so
# the sandbox cases can run them in seconds.
HOLD_IDLE=600; HOLD_MAX=3600; PARKED_MAX=86400; POLL=
RWAIT_MAX=2400   # wait-round: give up after this many seconds with a round still running (run-start.md: 40 minutes)
QWAIT_MAX=0   # wait-queue: give up after this many seconds still queued (0 = wait as long as the round queues)
# No wall-clock timeout: a round that keeps working may take hours (cloudtick: 3–4 h with five full
# gate runs), and killing it throws that work away. A worker is killed only when it STALLS: for
# LOOP_STALL seconds neither its transcript (main or subagents) was written nor its descendants
# (Bash, gates, builds) used CPU. LOOP_BUDGET caps the cost of a worker that is busy but never ends;
# LOOP_BASH_MAX caps one Bash call, so a gate spinning forever still hands control back to the worker.
# Override per repo in .autoloop.json.
# A wait uses no CPU and writes no transcript (web-games: the gate's wait for the load to drop sat in
# `sleep` for 1800 s and the round was killed as stalled). A script that waits on purpose writes one
# line saying what it waits for into $LOOP_WAIT_BEAT now and then; a fresh beat counts as progress, but
# only for LOOP_WAIT_MAX seconds after the last real progress, so a wedged loop that keeps beating is
# still killed. LOOP_WAIT_MAX below LOOP_STALL is raised to it.
STALL=${LOOP_STALL:-1800}
WAIT_MAX=${LOOP_WAIT_MAX:-7200}
# Time checkpoints (web-games: one round ran 231 min chasing sub-pixel fingerprint noise, unnoticed).
# LOOP_ROUND_SOFT (minutes, default 60; 0 = off): the worker gets LOOP_ROUND_START/LOOP_ROUND_SOFT and
# stops to judge whether what it chases is worth it (implement.md), and `wait-long` wakes the main session
# to tell the user. LOOP_ROUND_MAX (minutes, default 0 = none): a hard cap, killed like a stall (exit 124,
# tail file, the decision round's stalled case) — for repos that want one; progress alone never ends a round.
ROUND_SOFT=${LOOP_ROUND_SOFT:-60}
ROUND_MAX=${LOOP_ROUND_MAX:-0}
# Context checkpoints: a worker reads its own context use with ctx-usage.sh (the agent adapter's
# <name>-ctx.sh finds the worker's own session). LOOP_WORKER_CTX (tokens, default 400000) is the line
# past which a worker starts no further item (implement.md). A token count, not a share of the window:
# windows differ between models and host settings, and the quality concern is the absolute length.
WORKER_CTX=${LOOP_WORKER_CTX:-400000}
# LOOP_PROFILE: strict (default) or explore — how much quality ceremony a round carries (SKILL.md
# 「模式」). The worker gets it as LOOP_PROFILE; review-package writes it into the package header so
# the reviewer reads it from what it reviews; check prints profile=. Safety (single writer, STOP,
# stall kill, budget, no push) is the same in both.
PROFILE=${LOOP_PROFILE:-strict}
# LOOP_PROPOSAL_TTL (days, default 7; 0 = off): a `[核准]` line in STATUS's 等你 list whose 「提於 <date>」
# is at least this old is stale. It stays in the list (web-games: 19 proposals moved out unseen, 12 still
# valid); check counts it in stale=, run-start shows stale ones as a count, resolve takes them first.
PROPOSAL_TTL=${LOOP_PROPOSAL_TTL:-7}
SOFT_S=""; CAP_S=""   # --soft / --round-max SEC (seconds, for the sandbox cases) override the minutes
BUDGET=${LOOP_BUDGET:-20}
BASH_MAX=${LOOP_BASH_MAX:-7200}
# Disk and scratch (web-games: 44G of the loop's own screenshots and build copies filled the disk; the
# next worker wrote 0 bytes and the round became `ERROR (no JSON; exit=0; stderr: )`).
# LOOP_DISK_MIN: free space on the repo's disk below which no round starts (exit 78; check's disk=low:…,
# next stops). `5G`, `500M`, a bare number is gigabytes; 0 = off. Measured after old scratch is pruned.
# LOOP_SCRATCH: each round's own directory, .autoloop/scratch/<ts>-<role>/, for what can be rebuilt or is
# only looked at inside the round (build copies, whole screenshot sets, crops, checklist files); the
# protocol copies what a document cites into the repo's evidence directory. Removed when the round ends
# with CONTINUE; kept otherwise (a stop, error, stall or interrupt: resolve may want to look), and at
# the next round's start only the newest LOOP_SCRATCH_KEEP (default 2) kept ones survive.
# LOOP_LOG_DAYS (default 30; 0 = never): logs/ and review/ files older than this are removed at a round's
# start; the one-line .summary files stay (round-cost and next read them).
DISK_MIN_RAW=${LOOP_DISK_MIN:-5G}
SCRATCH_KEEP=${LOOP_SCRATCH_KEEP:-2}
LOG_DAYS=${LOOP_LOG_DAYS:-30}
disk_min_mb() {  # LOOP_DISK_MIN in MB ("" when the value is not understood)
  [[ "$DISK_MIN_RAW" =~ ^0*([0-9]{1,7})([MmGg]?)$ ]] || return 0
  case "${BASH_REMATCH[2]}" in [Mm]) echo "$(( 10#${BASH_REMATCH[1]} ))" ;; *) echo "$(( 10#${BASH_REMATCH[1]} * 1024 ))" ;; esac
}
disk_free_mb() { os_disk_free_mb "$ROOT"; }
fmt_mb() { awk -v m="$1" 'BEGIN { if (m >= 10240) printf "%dG", m / 1024; else if (m >= 1024) printf "%.1fG", m / 1024; else printf "%dM", m }'; }
disk_view() {  # ok:<free> | low:<free><<min> | off | ? | invalid(<value>)
  local min free; min=$(disk_min_mb)
  [ -n "$min" ] || { echo "invalid($DISK_MIN_RAW)"; return; }
  [ "$min" -gt 0 ] || { echo off; return; }
  free=$(disk_free_mb); [ -n "$free" ] || { echo '?'; return; }
  if [ "$free" -lt "$min" ]; then echo "low:$(fmt_mb "$free")<$(fmt_mb "$min")"; else echo "ok:$(fmt_mb "$free")"; fi
}
# Workers get no background tasks: a worker that backgrounds a subagent (or a command) and ends its turn
# loses it, since the process exits with the turn. The agent adapter turns them off for the worker only
# (agent_prepare); LOOP_BACKGROUND_TASKS=1 in the repo's settings turns them back on for its workers.
# Without them a gate must finish inside one foreground command, so the adapter raises that cap to
# LOOP_BASH_MAX: a 25-minute gate just needs the worker to pass a timeout.
BGTASKS=off; [ "${LOOP_BACKGROUND_TASKS:-}" = 1 ] && BGTASKS=on
# LOOP_WORKER_AUTH (personal, .autoloop/local.json): how workers sign in. inherit (default) = whatever the
# environment gives; api-key = the API key only; subscription = the agent's own login only. What each
# means for the environment is the agent adapter's business (agent_auth_unset, agent_exec); a round in
# api-key or subscription mode starts only when agent_auth says the worker would sign in that way (exit
# 79 otherwise: never a silent fallback to the other bill), and its summary's auth= says how it really did.
WORKER_AUTH=${LOOP_WORKER_AUTH:-inherit}
while [ $# -gt 0 ]; do
  case "$1" in
    --model) MODEL=$2; shift 2 ;;
    --effort) EFFORT=$2; shift 2 ;;
    --stall) STALL=$2; shift 2 ;;
    --wait-max) WAIT_MAX=$2; shift 2 ;;
    --stalled) STALLED_CASE=$2; shift 2 ;;
    --milestone) MILESTONE=$2; shift 2 ;;
    --periodic) PERIODIC_RUN=1; shift ;;
    --soft) SOFT_S=$2; shift 2 ;;
    --round-max) CAP_S=$2; shift 2 ;;
    --budget) BUDGET=$2; shift 2 ;;
    --prompt) PROMPT=$2; shift 2 ;;
    --mode) QMODE_OPT=$2; shift 2 ;;
    --res) QRES_OPT=$2; shift 2 ;;
    --idle) HOLD_IDLE=$2; shift 2 ;;
    --max) HOLD_MAX=$2; PARKED_MAX=$2; QWAIT_MAX=$2; RWAIT_MAX=$2; shift 2 ;;
    --poll) POLL=$2; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
case "$ROLE" in check|state|next|wait-*|gates|review-package|items|settings) ;; *) agent_bin > /dev/null || { echo "$AGENT CLI not found (agents/$AGENT.sh agent_bin)" >&2; exit 2; } ;; esac
case "$ROLE" in sweep|check|state|next|wait-*|gates|review-package|items|settings) ;; *)
  [ -f "$PROMPT" ] || { echo "prompt file not found: $PROMPT" >&2; exit 2; }
  R=$(echo "$ROLE" | tr a-z A-Z)
  [ -n "$MODEL" ] && [ -n "$EFFORT" ] || { echo "LOOP_MODEL_$R / LOOP_EFFORT_$R not set (and no --model/--effort): run /autoloop init to choose them" >&2; exit 2; }
  case "$WORKER_AUTH" in
    inherit) ;;
    api-key|subscription)
      WA=$(agent_auth "$WORKER_AUTH")
      [ "$WA" = "$WORKER_AUTH" ] || { echo "AUTH: LOOP_WORKER_AUTH=$WORKER_AUTH but a worker would sign in as ${WA:-?}$([ "$WA" = missing-key ] && echo ' (no API key in the environment)') — not starting a round" >&2; exit 79; } ;;
    *) echo "LOOP_WORKER_AUTH must be inherit, api-key or subscription (is $WORKER_AUTH)" >&2; exit 2 ;;
  esac ;;
esac

STATE=$ROOT/.autoloop
RUNLOCK=$STATE/round.pid
# Phase of this repo's round, for whoever has to tell a queued round from a running one (check's
# round-phase=, wait-queue, next's titles): one line `queued pid=<runner> role= since= mode= res= for=`
# while an implement round waits in a line (for=machine or the resource), `running pid= role= since=
# mode= res= item=` once the worker is up. It counts only while its pid is the live round.pid, so a
# file left by a killed runner is never believed; the runner removes it with round.pid.
PHASE=$STATE/phase
set_phase() {  # set_phase queued|running <since epoch> <key=value>…: the whole line, written to a temp file and renamed
  printf '%s pid=%s role=%s since=%s %s\n' "$1" "$$" "$ROLE" "$2" "${*:3}" > "$PHASE.tmp" && mv -f "$PHASE.tmp" "$PHASE"
}
LEDGER=$STATE/cpu.$$   # this round's CPU ledger for the stall check (see progress())
BEAT=$STATE/wait-beat.$$   # this round's wait heartbeat (LOOP_WAIT_BEAT; see WAIT_MAX)
case "$ROLE" in implement|decide|accept)
  case "$STALL$WAIT_MAX" in *[!0-9]*) echo "--stall / --wait-max (LOOP_STALL / LOOP_WAIT_MAX) must be whole seconds" >&2; exit 2 ;; esac
  [ "$WAIT_MAX" -ge "$STALL" ] || WAIT_MAX=$STALL
  case "$ROUND_SOFT$ROUND_MAX" in *[!0-9]*) echo "LOOP_ROUND_SOFT / LOOP_ROUND_MAX must be whole minutes" >&2; exit 2 ;; esac
  [[ "$WORKER_CTX" =~ ^[1-9][0-9]{3,}$ ]] || { echo "LOOP_WORKER_CTX must be a token count (1000 or more): $WORKER_CTX" >&2; exit 2; }
  case "$PROFILE" in strict|explore) ;; *) echo "LOOP_PROFILE must be strict or explore: $PROFILE" >&2; exit 2 ;; esac
  [ -n "$(disk_min_mb)" ] || { echo "LOOP_DISK_MIN must be like 5G, 500M or 0 (off): $DISK_MIN_RAW" >&2; exit 2; }
  case "$SCRATCH_KEEP$LOG_DAYS" in *[!0-9]*) echo "LOOP_SCRATCH_KEEP / LOOP_LOG_DAYS must be whole numbers" >&2; exit 2 ;; esac
  case "$SOFT_S$CAP_S" in *[!0-9]*) echo "--soft / --round-max must be whole seconds" >&2; exit 2 ;; esac ;;
esac
# --stalled <round>: a decision round that also judges the implement round <round> (its log base name,
# e.g. 20261108-020301-implement) killed as stalled with a half-done tree; next.pl passes it, decide.md
# says what to do. The prompt gets a last line `STALLED-CASE: <path of that round's tail file>`.
STALLED_TAIL=""
if [ -n "${STALLED_CASE:-}" ]; then
  [ "$ROLE" = decide ] || { echo "--stalled is for decide rounds only" >&2; exit 2; }
  STALLED_TAIL=$STATE/logs/${STALLED_CASE%.tail.txt}.tail.txt
  [ -f "$STALLED_TAIL" ] || { echo "--stalled: no tail file $STALLED_TAIL" >&2; exit 2; }
fi
# Hold: /autoloop resolve sets it (one line with its session id) once it has every decision in
# hand, so no new round starts while it waits for the current one to end. Only its owner removes
# it after writing; the main session removes an abandoned one (hold still there minutes after a
# round gap, no resolve STOP) and carries on.
HOLD=$STATE/hold
# Parked: the main session sets it when it stops to wait for the user; whoever writes the
# decision (resolve, or the main session itself) removes it and the main session wakes up.
# Only reported by check; it never blocks a round (the main session decides whether to start one).
PARKED=$STATE/parked
# Machine slot: rounds of different repos on one machine fight for CPU, and a load-sensitive gate
# (a frame-time measurement) fails under another repo's build. So an implement round takes a
# machine-wide slot before its worker starts: an `exclusive` round holds it alone; `shared` rounds
# hold it together and only wait while an exclusive round runs. The slot is a flock on $MDIR/slot,
# held by this process (fd 9) for the worker's whole life: the kernel drops it when this process
# dies, however it dies, so nothing is ever stale and nobody heartbeats anything. Order is strict
# first come, first served: every round writes a ticket ($MDIR/waiting/<pid>, with a microsecond
# `since=`) before its first try, and only the oldest live ticket may try the slot (every 5 s); a
# ticket whose pid is dead, or no longer a run-round.sh, is removed by whoever looks. So a shared
# round that arrives after a waiting exclusive round waits behind it, and nobody is starved.
# Decision rounds and sweep take nothing: they do not build. Every repo whose runner uses the same
# LOOP_MACHINE_DIR queues together; the directory must be on a local disk (flock is unreliable on
# network or synced volumes).
# The mode of this repo's next implement round: --mode, else a [獨占]/[共用] ([exclusive]/[shared])
# tag in the heading of the PLAN item about to run (or its `- 獨占：是|否` field), else LOOP_QUEUE_MODE
# (optional repo env), else shared. So only a PLAN item tagged [獨占] (its acceptance measures performance) runs alone; every
# other round shares the machine, and nothing needs to be configured.
# `off` skips the slot (a machine with one loop, or a dir that cannot be used), and the resources below.
# Named resources: a device only one round may use at a time (a phone, a simulator) but that needs
# little CPU. A [獨占:手機] tag ([exclusive:phone]; several names: [獨占:手機,模擬器]) or a `- 獨占：手機`
# field locks only that resource: the round waits in that resource's own line ($MDIR/res/<name>/, the
# same flock + ticket scheme, always exclusive) and still takes the machine slot shared, so it neither
# blocks nor waits for rounds that only build. [獨占] and [獨占:手機] together lock both (a field
# says `- 獨占：整機、手機`). Resources come first, sorted by name, then the machine slot: every round
# locks in the same order, so two rounds never hold one each and wait for the other; and a round
# waiting for the phone holds no machine slot an exclusive round would wait for.
MDIR=${LOOP_MACHINE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/autoloop}
PL=$ROOT/${LOOP_PLAN_FILE:-docs/progress/PLAN.md}
plan_next() {  # "<ID>[+<ID>…]|<mode>|<resources>" of the next implement round: the topmost TODO item in PLAN (BLOCKED/DONE skipped) and its same-round group; mode "" without a tag.
  plan_scan next
}
plan_rounds() {  # "<N>|<round> <round> …" the rounds not started yet: TODO items, each same-round group counted once (a round is "A+B")
  plan_scan rounds
}
ACCEPT_DIR=$ROOT/${LOOP_ACCEPT_DIR:-docs/progress/accept}
plan_accept() {  # "<ID>|<milestone name>" of the first DONE item marked `- 里程碑：` with no report <ACCEPT_DIR>/<ID>.md yet ("" = none)
  AD=$ACCEPT_DIR plan_scan accept
}
plan_unblock() {  # "<ID>,<ID>…" BLOCKED items waiting only on PLAN items that are all DONE now ("" = none)
  plan_scan unblock
}
plan_scan() {
  # Items: a heading `## <ID> …` (2–4 #). The status is the last TODO/DONE/BLOCKED word in the heading after
  # the ID (the ID itself never counts: OPS-X-BLOCKED is an ID, not a status), or, for a heading without
  # one, the item's own `- 狀態：TODO` (`- status: TODO`) line below it (some repos keep the status there).
  # A word inside （…）/(…) is a note, not the status: `— TODO（原 BLOCKED）` is TODO.
  # The mode is a [獨占]/[共用] tag in the heading, else the item's `- 獨占：是|否` (`- exclusive: yes|no`)
  # field (for repos whose validator treats the whole heading as the ID). Resources (comma list, sorted,
  # ASCII lowercased) are the names in [獨占:<names>] tags and in a field whose value is not 是/否
  # (`- 獨占：手機`); the name 整機 (machine) in either means the machine slot exclusive.
  # Same round (SKILL.md 排輪): `- 同輪：<ID>、<ID>（note）` (`- same-round:`) names the other members; the
  # relation is read both ways. A round is a TODO item plus the members that follow it directly in PLAN
  # order — DONE/BLOCKED members are stepped over, any other item ends the round (a member placed apart
  # is not taken: it gets its own round). The round's mode is exclusive if any member is, else shared if
  # any member says so; its resources are the union.
  # Milestone: `- 里程碑：<name>｜完成後：…` (`- milestone:`) marks the item that completes a usable state;
  # once it is DONE and <ACCEPT_DIR>/<ID>.md does not exist, an accept round is due (mode accept).
  # Unblock: a BLOCKED item whose `- 阻擋：` (`- blocked-by:`) line names only PLAN items (ID-shaped words:
  # an uppercase letter, then -parts), every one of them DONE, and nothing waiting on the user (no
  # NEEDS-USER ID — it is not a PLAN item — and no 等使用者/NEEDS-USER), is not blocked any more: next and
  # rounds count it as TODO, and the implement round flips it back (implement.md step 2). A name that is
  # not a PLAN item (deleted, a typo, an acceptance ID) keeps it BLOCKED: only a sure case is released.
  perl -CSD -Mutf8 -e '
    my $want = shift; my (@it, %ix, $cur, $hs);
    sub names { my ($x, $v) = @_; my $fm; for (grep { length } split /[\s,，、]+/, $v) { if (/^(整機|整机|machine)$/i) { $fm = "exclusive" } else { $x->{res}{lc $_} = 1 } } $fm }
    while (<>) {
      if (/^#{2,4}\s+(\S+)/) { my $i = $1; $cur = { id => $i, st => "", m => /\[(獨占|独占|exclusive)\]/i ? "exclusive" : /\[(共用|shared)\]/i ? "shared" : "", fm => "", res => {}, grp => [] };
        while (/\[(?:獨占|独占|exclusive)\s*[:：]\s*([^\]]*)\]/gi) { my $x = names($cur, $1); $cur->{m} ||= $x if $x }
        (my $rest = $_) =~ s/^#{2,4}\s+\S+//; $rest =~ s/（[^）]*）|\([^)]*\)//g; my @w = $rest =~ /\b(TODO|DONE|BLOCKED)\b/g; $cur->{st} = $w[-1] if @w; $hs = @w ? 1 : 0;
        $ix{$i} //= scalar @it; push @it, $cur; next }
      next unless $cur;
      $cur->{st} = $1 if !$hs && /^\s*[-*]\s*(?:狀態|状态|status)\s*[:：]\s*\**(TODO|DONE|BLOCKED)\b/i;
      if (/^\s*[-*]\s*(?:獨占|独占|exclusive)\s*[:：]\s*\**(.*)/i) { my $v = $1; $v =~ s/\*+//g;
        if ($v =~ /^(是|yes|true|y|1)\b/i) { $cur->{fm} = "exclusive" } elsif ($v =~ /^(否|no|false|n|0)\b/i) { $cur->{fm} = "shared" }
        else { $v =~ s/[（(].*//; my $x = names($cur, $v); $cur->{fm} = $x if $x } }   # (a parenthesised note after the names is not a name)
      if (/^\s*[-*]\s*(?:里程碑|milestone)\s*[:：]\s*\**(.*)/i) { (my $v = $1) =~ s/\*+//g; $v =~ s/[｜|].*//; $v =~ s/\s+$//; $cur->{ms} = length $v ? $v : "-" }
      if (/^\s*[-*]\s*(?:同輪|同轮|same[- ]round)\s*[:：]\s*\**(.*)/i) { my $v = $1; $v =~ s/\*+//g; $v =~ s/[（(].*//; push @{$cur->{grp}}, grep { length } split /[\s,，、]+/, $v }
      if (/^\s*[-*]\s*(?:阻擋|阻挡|blocked[- ]by)\s*[:：]\s*(.*)/i) { $cur->{blk} = (defined $cur->{blk} ? "$cur->{blk} " : "") . $1 }
    }
    my @ub; for my $x (@it) { next unless $x->{st} eq "BLOCKED" && defined $x->{blk} && $x->{blk} !~ /等使用者|NEEDS-USER/i;
      my @t = $x->{blk} =~ /(?<![A-Za-z0-9_-])([A-Z][A-Z0-9]*(?:-[A-Za-z0-9]+)+)/g; next unless @t;
      next if grep { !defined $ix{$_} || $it[$ix{$_}]{st} ne "DONE" } @t; push @ub, $x }
    if ($want eq "unblock") { print join ",", map { $_->{id} } @ub; exit }
    $_->{st} = "TODO" for @ub;
    my %rel; for my $x (@it) { for (@{$x->{grp}}) { $rel{$x->{id}}{$_} = 1; $rel{$_}{$x->{id}} = 1 } }
    sub round { my $k = shift; my $h = $it[$k]; my @m = ($k);
      my %g = ($h->{id} => 1); for (my $j = $k + 1; $j < @it; $j++) { my $y = $it[$j]; last unless grep { $rel{$_}{$y->{id}} } keys %g; $g{$y->{id}} = 1; push @m, $j if $y->{st} eq "TODO" }
      @m }
    sub label { join "+", map { $it[$_]{id} } @_ }
    if ($want eq "next") {
      for my $k (0 .. $#it) { next unless $it[$k]{st} eq "TODO"; my @m = round($k); my (%r, $mode);
        for (@m) { my $x = $it[$_]; my $md = $x->{m} ne "" ? $x->{m} : $x->{fm}; $mode = "exclusive" if $md eq "exclusive"; $mode //= "shared" if $md eq "shared"; $r{$_} = 1 for keys %{$x->{res}} }
        print label(@m) . "|" . ($mode // "") . "|" . join(",", sort keys %r); exit }
    } elsif ($want eq "accept") {
      for (@it) { next unless defined $_->{ms} && $_->{st} eq "DONE"; next if -e "$ENV{AD}/$_->{id}.md"; print "$_->{id}|$_->{ms}"; exit }
    } else {
      my (%seen, @r); for my $k (0 .. $#it) { next if $seen{$k} || $it[$k]{st} ne "TODO"; my @m = round($k); $seen{$_} = 1 for @m; push @r, label(@m) }
      print scalar(@r) . "|@r" }' "$1" "$PL" 2>/dev/null
}
queue_mode() {  # resolved mode (may be an invalid value: the caller reports it)
  # --mode decides alone. Otherwise the PLAN item's tag, else LOOP_QUEUE_MODE, else shared — and then
  # a due load-sensitive gate tier (gate_due, below) raises it to exclusive, even over an explicit
  # [共用]: what the gate needs has nothing to do with what the item needs. `off` is never raised
  # (that repo is not in the queue at all).
  # A periodic round (--periodic) does no PLAN item: its mode is LOOP_QUEUE_MODE, raised to exclusive
  # when its tier is one LOOP_GATE_EXCLUSIVE names. Other rounds never run the periodic tier, so a due
  # periodic tier no longer raises them.
  local m=${QMODE_OPT:-}
  if [ -n "$m" ]; then echo "$m"; return; fi
  if [ -n "${PERIODIC_RUN:-}" ]; then
    m=${LOOP_QUEUE_MODE:-shared}
    case "$m" in exclusive|off) ;; *) spec_tiers "${LOOP_GATE_EXCLUSIVE:-}" | grep -qxF -- "$(periodic_tier)" && m=exclusive ;; esac
    echo "$m"; return
  fi
  m=$(plan_next | cut -d'|' -f2); [ -n "$m" ] || m=${LOOP_QUEUE_MODE:-shared}
  case "$m" in exclusive|off) ;; *) [ -z "$(gate_due "$(spec_without "${LOOP_GATE_EXCLUSIVE:-}" "$(periodic_tier)")")" ] || m=exclusive ;; esac
  echo "$m"
}
queue_res() {  # resources of the next implement round, comma list sorted ("" = none): --res, else the PLAN item's, else LOOP_QUEUE_RES
  local r=${QRES_OPT:-}; [ -n "$r" ] || [ -n "${PERIODIC_RUN:-}" ] || r=$(plan_next | cut -d'|' -f3); [ -n "$r" ] || r=${LOOP_QUEUE_RES:-}
  perl -CSDA -Mutf8 -e 'my %s; $s{lc $_} = 1 for grep { length } split /[\s,，、]+/, shift; print join ",", sort keys %s' "$r"
}
bad_res() {  # the first unusable name in a resource list ("" = all usable): letters, digits, _ . - (not first), at most 8 names
  perl -CSDA -Mutf8 -e 'my @r = grep { length } split /,/, shift; for (@r) { print, exit unless /^[\p{L}\p{N}_][\p{L}\p{N}_.-]*$/ } print "(more than 8)" if @r > 8' "$1"
}
live_runner() { os_alive "$1" && os_cmdline "$1" | grep -q 'run-round\.sh'; }   # pid is a live runner (not a reused pid)
queue_state() {  # queue_state <queue dir>: "held:<repo>/<mode>/<N>min … waiting:<n>" from the holder/ticket records of live runners; never deletes
  local h="" w=0 f p
  for f in "$1"/holders/*; do
    [ -f "$f" ] || continue; p=${f##*/}; live_runner "$p" || continue
    h="$h $(basename "$(sed -n 's/^repo=//p' "$f")")/$(sed -n 's/^mode=//p' "$f")/$(( ( $(date +%s) - $(sed -n 's/^since=//p' "$f" | cut -d. -f1) ) / 60 ))min"
  done
  for f in "$1"/waiting/*; do [ -f "$f" ] && live_runner "${f##*/}" && w=$(( w + 1 )); done
  echo "held:${h:-none} waiting:$w" | sed 's/held: /held:/'
}
machine_state() { queue_state "$MDIR"; }
oldest_ticket() {  # oldest_ticket <queue dir>: pid of the oldest live ticket in <queue dir>/waiting (by since, then pid); tickets of dead or reused pids are removed
  local f p s
  for f in "$1"/waiting/*; do   # (a quoted prefix: a directory name containing a space still works)
    [ -f "$f" ] || continue; p=${f##*/}; case "$p" in ''|*[!0-9]*) continue ;; esac
    s=$(sed -n 's/^since=//p' "$f" | head -1); case "$s" in ''|*[!0-9.]*) s=0 ;; esac
    if live_runner "$p"; then echo "$s $p"; else rm -f "$f"; fi
  done | perl -e 'my @t = map { [split " "] } grep { /\S/ } <STDIN>;
    @t = sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] } @t; print $t[0][1] if @t'
}
drop_dead_records() { local f; for f in "$MDIR"/holders/* "$MDIR"/waiting/* "$MDIR"/res/*/holders/* "$MDIR"/res/*/waiting/*; do [ -f "$f" ] && ! live_runner "${f##*/}" && rm -f "$f"; done; }
tickets_ahead() {  # tickets_ahead <queue dir> <pid>: live tickets in that line older than <pid>'s (read-only)
  local q=$1 me=$2 mine s f n=0
  mine=$(sed -n 's/^since=//p' "$q/waiting/$me" 2>/dev/null); [ -n "$mine" ] || { echo 0; return; }
  for f in "$q"/waiting/*; do
    [ -f "$f" ] && [ "${f##*/}" != "$me" ] && live_runner "${f##*/}" || continue
    s=$(sed -n 's/^since=//p' "$f"); awk -v a="$s" -v b="$mine" 'BEGIN { exit !(a + 0 < b + 0) }' && n=$(( n + 1 ))
  done
  echo $n
}
round_phase() {  # none | starting | the phase line, for this repo's round (see PHASE)
  local pid ph; pid=$(cat "$RUNLOCK" 2>/dev/null)
  [ -n "$pid" ] && os_alive "$pid" || { echo none; return; }
  ph=$(head -1 "$PHASE" 2>/dev/null)
  case "$ph" in "queued pid=$pid "*|"running pid=$pid "*) echo "$ph" ;; *) echo starting ;; esac
}
# phase_view: check's round-phase= — none | starting (round.pid is up, the phase not yet written) |
# queued <role> mode:<m> res:<r> for:<machine|resource> <N>min ahead:<n> held:<repo>/<mode>/<age> … waiting:<n> |
# running <role> mode:<m|none> res:<r> item:<ID> <N>min queued:<sec>s. ahead is the live tickets older than
# this round's in the line it waits in; waiting counts every ticket in it, this round's own included.
phase_view() {
  local ph w q; ph=$(round_phase); w=${ph%% *}
  case "$w" in queued|running) ;; *) echo "$w"; return ;; esac
  pf() { sed -nE "s/.*(^| )$1=([^ ]*).*/\\2/p" <<< "$ph"; }
  local age=$(( ( $(date +%s) - $(pf since) ) / 60 ))
  if [ "$w" = queued ]; then
    q=$MDIR; [ "$(pf for)" = machine ] || q=$MDIR/res/$(pf for)
    echo "queued $(pf role) mode:$(pf mode) res:$(pf res) for:$(pf for) ${age}min ahead:$(tickets_ahead "$q" "$(pf pid)") $(queue_state "$q")"
  else
    echo "running $(pf role) mode:$(pf mode) res:$(pf res) item:$(pf item) ${age}min queued:$(pf queued)"
  fi
}
# .autoloop/ must be gitignored, or it would make the tree look dirty to every check.
IGN=yes; git -C "$ROOT" check-ignore -q .autoloop/ 2>/dev/null || IGN=no
case "$ROLE" in check|wait-*) ;; *)
  [ "$IGN" = yes ] || { echo ".autoloop/ is not gitignored in $ROOT: run /autoloop init" >&2; exit 2; } ;;
esac
# wait-hold: the main session's wait for /autoloop resolve to finish writing (run.md "每一輪" step 0).
# Exit 0 as soon as .autoloop/hold is gone. Exit 1 when the marker stopped being touched: resolve
# heartbeats it with `touch -c` the whole time it holds it, so a marker whose mtime (or the start of
# this wait, whichever is later) is HOLD_IDLE seconds old is abandoned; also after HOLD_MAX seconds in
# all. Counting from the start of the wait matters: a marker legitimately placed early in a long round
# is old the moment the round ends, and must not be treated as abandoned then.
if [ "$ROLE" = wait-hold ]; then
  T0=$(date +%s); P=${POLL:-20}
  while [ -f "$HOLD" ]; do
    NOW=$(date +%s); M=$(os_mtime "$HOLD"); [ "$M" -gt "$T0" ] && B=$M || B=$T0
    if [ $(( NOW - B )) -ge "$HOLD_IDLE" ]; then echo "wait-hold: timeout — hold not touched for ${HOLD_IDLE}s (since $(os_iso_utc "$B"))"; exit 1; fi
    if [ $(( NOW - T0 )) -ge "$HOLD_MAX" ]; then echo "wait-hold: timeout — hold still present after ${HOLD_MAX}s"; exit 1; fi
    sleep "$P"
  done
  echo "wait-hold: hold gone after $(( $(date +%s) - T0 ))s"; exit 0
fi
# wait-parked: the main session's wait while parked for the user (run.md "停下等使用者" step 3).
# Exit 0 when .autoloop/parked is gone (resolve or the main session wrote the decision), 1 after
# PARKED_MAX seconds with the marker still there (the main session just waits again).
if [ "$ROLE" = wait-parked ]; then
  T0=$(date +%s); P=${POLL:-30}
  while [ -f "$PARKED" ] && [ $(( $(date +%s) - T0 )) -lt "$PARKED_MAX" ]; do sleep "$P"; done
  if [ -f "$PARKED" ]; then echo "wait-parked: timeout — parked still present after ${PARKED_MAX}s"; exit 1; fi
  echo "wait-parked: parked gone after $(( $(date +%s) - T0 ))s"; exit 0
fi
# wait-round: the main session's wait at the opening for a round it did not start (run-start.md: a
# takeover, or sweep answering BUSY). Exit 0 once round.pid is gone or names a dead process, 1 after
# RWAIT_MAX seconds with the round still running. It never kills anything and never touches STOP.
if [ "$ROLE" = wait-round ]; then
  T0=$(date +%s); P=${POLL:-30}
  round_live() { local p; p=$(cat "$RUNLOCK" 2>/dev/null); [ -n "$p" ] && os_alive "$p"; }
  while round_live && [ $(( $(date +%s) - T0 )) -lt "$RWAIT_MAX" ]; do sleep "$P"; done
  if round_live; then echo "wait-round: timeout — round pid $(cat "$RUNLOCK" 2>/dev/null) still running after ${RWAIT_MAX}s"; exit 1; fi
  echo "wait-round: no round running after $(( $(date +%s) - T0 ))s"; exit 0
fi
# wait-queue: the main session's wait for its implement round to get past the machine queue, so the
# sidebar can say 排隊中 while the round waits and 進行中 once the worker runs (run.md "每一輪").
# Exit 0 once the worker has started; 1 when it is still queued after --max seconds (0 = no limit);
# 3 when no round of this repo is running (it ended or never started: its own exit wakes the main
# session). The first 10 s count a missing round as starting: the main session calls this right after
# putting the round in the background, before the runner may have written round.pid.
if [ "$ROLE" = wait-queue ]; then
  T0=$(date +%s); P=${POLL:-2}
  while :; do
    PH=$(round_phase); E=$(( $(date +%s) - T0 ))
    case "${PH%% *}" in
      running) echo "wait-queue: started after ${E}s — $(phase_view)"; exit 0 ;;
      none) [ "$E" -lt 10 ] || { echo "wait-queue: no round running"; exit 3; } ;;
    esac
    if [ "$QWAIT_MAX" -gt 0 ] && [ "$E" -ge "$QWAIT_MAX" ]; then echo "wait-queue: still $(phase_view)"; exit 1; fi
    sleep "$P"
  done
fi
# wait-long: the main session's mid-round notice (run.md `start`): a background wait that exits 0 with one
# line once this repo's implement round has been running LOOP_ROUND_SOFT minutes, so the user hears of a
# long round while it runs, not after. Exit 3 when there is no round (after the 10 s start grace), the
# round is not an implement round, or LOOP_ROUND_SOFT is 0. Read-only.
if [ "$ROLE" = wait-long ]; then
  case "$ROUND_SOFT" in ''|*[!0-9]*) echo "LOOP_ROUND_SOFT must be whole minutes" >&2; exit 2 ;; esac
  case "$SOFT_S" in *[!0-9]*) echo "--soft must be whole seconds" >&2; exit 2 ;; esac
  [ -n "$SOFT_S" ] || SOFT_S=$(( ROUND_SOFT * 60 ))
  [ "$SOFT_S" -gt 0 ] || { echo "wait-long: off (LOOP_ROUND_SOFT=0)"; exit 3; }
  T0=$(date +%s); P=${POLL:-20}
  while :; do
    PH=$(round_phase); E=$(( $(date +%s) - T0 ))
    case "${PH%% *}" in
      running)
        R0=$(sed -nE 's/.*(^| )role=([^ ]*).*/\2/p' <<< "$PH"); S0=$(sed -nE 's/.*(^| )since=([0-9]*).*/\2/p' <<< "$PH")
        case "$R0" in implement|accept) ;; *) echo "wait-long: the running round is $R0"; exit 3 ;; esac
        [ $(( $(date +%s) - ${S0:-0} )) -lt "$SOFT_S" ] || { echo "wait-long: over $(( SOFT_S / 60 ))min — $(phase_view)"; exit 0; } ;;
      none) [ "$E" -lt 10 ] || { echo "wait-long: no round running"; exit 3; } ;;
    esac
    sleep "$P"
  done
fi
# state: the main session's own record (.autoloop/main.json). Each key=value is merged in: digits
# become numbers, true/false booleans, `key=` deletes the key, anything else is a string; updatedAt is
# set to now (UTC). Written to a temp file and renamed, so a reader never sees half a file. Prints
# the result as `saved: <json>` (not `state:`, which is next's line to copy). Needs no marker
# match, no hold check and no agent CLI: it starts nothing.
if [ "$ROLE" = state ]; then
  [ ${#STATE_ARGS[@]} -gt 0 ] || { echo "usage: run-round.sh state <key>=<value>..." >&2; exit 2; }
  mkdir -p "$STATE" || exit 2
  perl -MJSON::PP -MEncode -e '
    my $f = shift; my $j = {};   # values arrive as UTF-8 bytes: decode them so they mix with what decode_json read
    if (open my $in, "<", $f) { local $/; my $t = <$in>; $j = eval { decode_json($t) } // {}; $j = {} unless ref $j eq "HASH" }
    for (@ARGV) {
      my ($k, $v) = Encode::decode("UTF-8", $_) =~ /^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/s or do { print STDERR "state: not key=value: $_\n"; exit 2 };
      if ($v eq "") { delete $j->{$k} }
      elsif ($v =~ /^-?(0|[1-9][0-9]*)$/) { $j->{$k} = $v + 0 }
      elsif ($v eq "true" || $v eq "false") { $j->{$k} = $v eq "true" ? JSON::PP::true : JSON::PP::false }
      else { $j->{$k} = $v }
    }
    my @t = gmtime; $j->{updatedAt} = sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ", $t[5] + 1900, $t[4] + 1, @t[3, 2, 1, 0];
    my $out = JSON::PP->new->utf8->canonical->encode($j);
    open my $o, ">", "$f.tmp" or exit 2; print $o "$out\n"; close $o or exit 2;
    rename "$f.tmp", $f or exit 2; print "saved: $out\n";' "$STATE/main.json" "${STATE_ARGS[@]}"
  exit $?
fi
# gates: one gate run per tier per code tree. A worker used to rerun the same gate on the same code
# several times a round (after review fixes that only touched docs, after the commit, a milestone CI
# right after the periodic one on an unchanged tree: cloudtick lost 53 min to that one). The code tree
# is the working tree as `git add -A` would stage it (tracked + untracked, .gitignore respected) minus
# LOOP_GATE_IGNORE (space-separated pathspecs: docs, evidence the gates write; default `docs`) and the
# loop's own STOP / .loop.lock, hashed with `git write-tree` on a throwaway copy of the index (the real
# index and HEAD are untouched; the blobs land in the object store like any `git add`).
#   gates                       → `gates: tree=<hash> ignore=<pathspecs> max=<h>h`, then one
#                                 `pass: <tier> at=<ISO> age=<min>m note=<…>` per tier that passed on
#                                 this tree within LOOP_GATE_REUSE_MAX hours (default 24), or `pass: none`
#   gates run <tier> [--covered-by <tier>,…] [--note TEXT] -- <command…>
#        → a pass of <tier> (or of a covering tier) on this tree: print `gates: reuse …`, exit 0, run
#          nothing. Otherwise run the command; exit 0 with the code tree unchanged by it appends
#          `<tree> <tier> <epoch> <ISO> <note> | <command>` to .autoloop/gates.log. Exits with the
#          command's code. The worker runs every gate through this, so the check cannot be skipped
#          or done after the fact (case 87: a light worker told to "check first" ran the gate first),
#          and only a gate that really passed is ever recorded.
# Which tier covers which is the repo's instruction file's business; this only records and matches.
# Needs no marker match, no hold check and no agent CLI.
snapshot_tree() {  # snapshot_tree <pathspecs to leave out>: hash of the working tree as `git add -A` sees it
  local idx real rc p
  idx=$(mktemp "${TMPDIR:-/tmp}/autoloop-index.XXXXXX") || return 1
  real=$(git rev-parse --git-path index) && [ -f "$real" ] && cp "$real" "$idx" || rm -f "$idx"
  (
    export GIT_INDEX_FILE=$idx
    [ -f "$idx" ] || git read-tree --empty || exit 1
    git add -A -- . >/dev/null 2>&1 || exit 1
    for p in $1; do git rm -r -q --cached --ignore-unmatch -- "$p" >/dev/null 2>&1 || exit 1; done
    git write-tree
  )
  rc=$?; rm -f "$idx"; return $rc
}
code_tree() { snapshot_tree "${LOOP_GATE_IGNORE:-docs} STOP .loop.lock"; }
GLOG=$STATE/gates.log; MAXH=${LOOP_GATE_REUSE_MAX:-24}   # the gate ledger, shared with queue_mode's gate_due (the value is checked in the gates role)
# The user's 「這次不用」 for a due periodic check (`gates skip`): same line format as the ledger, in a file
# of its own so a skip never counts as a pass to reuse (gate_passes reads only GLOG). gate_due reads both:
# a skip moves the clock like a pass, so the check is due again only after the code changes and the
# threshold passes from the skip.
GSKIP=$STATE/gates.skip
# LOOP_GATE_PERIODIC: the periodic full check, one `<tier>[:<hours>h][:<slices>]` (same thresholds as
# gate_due; e.g. `full:24h`). Due-ness is computed from the ledger every time (check's periodic=), never
# kept as a list entry, so a reminder cannot get lost or go stale. Workers do not run it on their own:
# only an implement round started with --periodic (the main session, after the user said so) does.
spec_tiers() { perl -e 'for (grep { length } split /[\s,]+/, shift // "") { my @p = split /:/; pop @p while @p > 1 && $p[-1] =~ /^\d+h?$/i; print join(":", @p), "\n" }' "$1"; }
spec_without() { perl -e 'my ($spec, $drop) = @ARGV; print join " ", grep { my @p = split /:/; pop @p while @p > 1 && $p[-1] =~ /^\d+h?$/i; join(":", @p) ne $drop } grep { length } split /[\s,]+/, $spec // ""' "$1" "$2"; }
periodic_tier() { spec_tiers "${LOOP_GATE_PERIODIC:-}" | head -1; }
periodic_bad() {  # "" when LOOP_GATE_PERIODIC is unset or one usable spec; else the value
  local v=${LOOP_GATE_PERIODIC:-}
  [ -z "$v" ] && return 0
  [[ "$v" =~ ^[A-Za-z0-9_.-][A-Za-z0-9_.:-]*$ ]] && [ "$(spec_tiers "$v" | wc -l | tr -d ' ')" = 1 ] || echo "$v"
}
gate_passes() {  # gate_passes <tree> [<tier>,…] [<command>]: "<tier> <ISO> <age min> <note>" per tier, newest first
  # With <command>, a pass of the FIRST tier listed counts only if it ran that same command: one tier
  # name used for two different commands (each item's own gate in a multi-item round) must run both —
  # the sandbox's first real multi-item round reused T-01's pass for T-02 and T-03. Covering tiers
  # (the rest of the list) are other checks by design and count whatever they ran.
  [ -f "$GLOG" ] || return 0
  perl -e 'my ($tree, $want, $max, $now, $cmd) = splice @ARGV, 0, 5; my @w = grep { length } split /,/, $want; my %ok = map { $_ => 1 } @w; my %last;
    while (<>) { chomp; my ($t, $tier, $ep, $iso, $note) = split / /, $_, 5;
      next unless defined $ep && $t eq $tree && $ep =~ /^\d+$/ && $now - $ep < $max * 3600 && (!%ok || $ok{$tier});
      if (length $cmd && @w && $tier eq $w[0]) { my ($ran) = ($note // "") =~ /(?:^|\s)\| (.*)$/s; next unless defined $ran && $ran eq $cmd; }
      $last{$tier} = [$ep, $iso, $note // ""] }
    printf "%s %s %d %s\n", $_, $last{$_}[1], ($now - $last{$_}[0]) / 60, $last{$_}[2] for sort { $last{$b}[0] <=> $last{$a}[0] } keys %last' \
    "$1" "${2:-}" "$MAXH" "$(date +%s)" "${3:-}" "$GLOG"
}
# gate_due: the gate tier this round would run that needs the machine to itself ("" = none). A
# periodic full check is not a PLAN item, so it cannot carry a [獨占] tag: its slot used to follow
# whichever PLAN item happened to be on top, so it ran alone only by luck (cloudtick: Miri's 900 s
# timeout failed next to another repo's build). What needs the machine alone is a load-sensitive
# tier (a performance measurement, a test with a timeout), not a long one, and that is per repo: a
# full CI that is only lint + tests does not care. So the repo declares which tiers need it in
# LOOP_GATE_EXCLUSIVE, each as `<tier>[:<hours>h][:<slices>]` (space or comma separated), e.g.
# `full:24h` — the same thresholds its instruction file gives for the periodic check. The tier
# name may itself contain ':' (slice:lint), so only trailing `<n>h` / `<n>` parts are thresholds.
# Evaluated live, right before the round starts, exactly like a PLAN item's tag:
#   - this tier already passed on this very code tree inside LOOP_GATE_REUSE_MAX → `gates run` will
#     reuse it, so no gate will really run: not due.
#   - the code tree has not changed since the tier's last pass (however old): not due — a full check of
#     the same code a day later only re-proves it (web-games ran it again after idle days).
#   - never recorded → due; the last pass of it (on any tree) is <hours> old → due; <slices> or more
#     commits landed since that pass → due (commits, not rounds: a round of several items makes several,
#     so a time threshold alone is the better default).
#   - no thresholds given → <hours> defaults to LOOP_GATE_REUSE_MAX.
# Prints `<tier> <why>` (never, age=<h>h, slices=<n>) for the first due tier. Being late by a round
# costs a wait nobody needed; being early costs nothing but that wait, so the test is deliberately
# generous.
gate_due() {  # gate_due [<spec>]: the spec defaults to LOOP_GATE_EXCLUSIVE (`gates due` passes its own)
  local spec=${1-${LOOP_GATE_EXCLUSIVE:-}} tree
  [ -n "$spec" ] || return 0
  tree=$(cd "$ROOT" && code_tree) || return 0
  perl -e '
    my ($spec, $tree, $glog, $maxh, $now, $root, $gskip) = @ARGV;
    $maxh = 24 unless $maxh =~ /^\d+$/;
    my (%last, %fresh, %ltree);
    for my $f ($glog, $gskip) {   # a skip (gates skip) moves the clock like a pass
      open my $in, "<", $f or next;
      while (<$in>) { chomp; my ($t, $tier, $ep) = split / /, $_, 4;
        next unless defined $ep && $ep =~ /^\d+$/;
        if (!defined $last{$tier} || $ep >= $last{$tier}) { $last{$tier} = $ep; $ltree{$tier} = $t }
        $fresh{$tier} = 1 if $f eq $glog && $t eq $tree && $now - $ep < $maxh * 3600 }
      close $in;
    }
    for my $item (grep { length } split /[\s,]+/, $spec) {
      my @p = split /:/, $item; my ($hours, $slices);
      while (@p > 1) {
        if ($p[-1] =~ /^(\d+)h$/i) { $hours = $1; pop @p }
        elsif ($p[-1] =~ /^(\d+)$/) { $slices = $1; pop @p }
        else { last }
      }
      my $tier = join ":", @p; next unless length $tier;
      $hours = $maxh unless defined $hours or defined $slices;
      next if $fresh{$tier} || (defined $ltree{$tier} && $ltree{$tier} eq $tree);
      unless (defined $last{$tier}) { print "$tier never\n"; exit }
      my $age = $now - $last{$tier};
      if (defined $hours && $age >= $hours * 3600) { printf "%s age=%dh\n", $tier, $age / 3600; exit }
      if (defined $slices) {
        my @cmd = ("git", "-C", $root, "rev-list", "--count", "--since=\@" . $last{$tier}, "HEAD");
        my $pid = open my $out, "-|"; next unless defined $pid;
        unless ($pid) { open STDERR, ">", "/dev/null"; exec @cmd; exit 127 }
        my $n = <$out>; close $out; chomp $n if defined $n;
        if (defined $n && $n =~ /^\d+$/ && $n >= $slices) { print "$tier slices=$n\n"; exit }
      }
    }' "$spec" "$tree" "$GLOG" "$MAXH" "$(date +%s)" "$ROOT" "$GSKIP"
}
if [ "$ROLE" = gates ]; then
  case "$MAXH" in ''|*[!0-9]*) echo "LOOP_GATE_REUSE_MAX must be whole hours: $MAXH" >&2; exit 2 ;; esac
  GUSAGE="usage: run-round.sh gates | run-round.sh gates run <tier> [--covered-by <tier>,...] [--note TEXT] -- <command...> | run-round.sh gates due <tier> [<hours>h] | run-round.sh gates skip [<tier>]"
  # gates due <tier> [<hours>h]: is the periodic check of this tier due? Same rule as the machine slot's
  # (gate_due): never passed → due; the code tree changed since its last pass and that pass is <hours>
  # old (default 24) → due; the same code tree as its last pass → not due, however old. Exit 0 due, 1 not.
  if [ "${GATES_ARGS[0]:-}" = due ]; then
    DT=${GATES_ARGS[1]:-}; DH=${GATES_ARGS[2]:-24h}
    case "$DT" in ''|*[!A-Za-z0-9_.:-]*) echo "$GUSAGE" >&2; exit 2 ;; esac
    H=${DH%h}; { [ "$H" != "$DH" ] && [ -n "$H" ] && [ -z "${H//[0-9]/}" ]; } || { echo "gates due: the threshold is <hours>h: $DH" >&2; exit 2; }
    DUE=$(gate_due "$DT:$DH")
    if [ -n "$DUE" ]; then echo "gates: due ${DUE}"; exit 0; fi
    echo "gates: not due $DT (passed on this code tree, or less than $DH since its last pass)"; exit 1
  fi
  # gates skip [<tier>]: the user said 「這次不用」 to a due periodic check (run.md): record this code tree
  # as skipped for the tier (default: LOOP_GATE_PERIODIC's), so it is due again only after the code
  # changes and the threshold passes. Not a pass: nothing reuses it.
  if [ "${GATES_ARGS[0]:-}" = skip ]; then
    ST=${GATES_ARGS[1]:-$(periodic_tier)}
    case "$ST" in ''|*[!A-Za-z0-9_.:-]*) echo "gates skip: name the tier, or set LOOP_GATE_PERIODIC" >&2; exit 2 ;; esac
    TREE=$(code_tree) && [ -n "$TREE" ] || { echo "gates: cannot hash the code tree in $ROOT" >&2; exit 2; }
    mkdir -p "$STATE" && echo "$TREE $ST $(date +%s) $(date -u +%Y-%m-%dT%H:%M:%SZ) skipped by the user" >> "$GSKIP" || exit 2
    echo "gates: skipped $ST on tree $TREE (due again after the code changes and its threshold passes)"; exit 0
  fi
  if [ ${#GATES_ARGS[@]} -gt 0 ]; then   # parse before hashing: a bad call changes nothing
    [ "${GATES_ARGS[0]}" = run ] && [ ${#GATES_ARGS[@]} -ge 2 ] || { echo "$GUSAGE" >&2; exit 2; }
    TIER=${GATES_ARGS[1]}; COVER=""; GNOTE=""; CMD=(); i=2
    while [ $i -lt ${#GATES_ARGS[@]} ]; do
      case "${GATES_ARGS[$i]}" in
        --covered-by) COVER=${GATES_ARGS[$(( i + 1 ))]:-}; i=$(( i + 2 )) ;;
        --note) GNOTE=${GATES_ARGS[$(( i + 1 ))]:-}; i=$(( i + 2 )) ;;
        --) CMD=("${GATES_ARGS[@]:$(( i + 1 ))}"); break ;;
        *) echo "$GUSAGE" >&2; exit 2 ;;
      esac
    done
    [ ${#CMD[@]} -gt 0 ] || { echo "$GUSAGE" >&2; exit 2; }
    case "$TIER" in ''|*[!A-Za-z0-9_.:-]*) echo "gates: the tier is one name of [A-Za-z0-9_.:-] (covering tiers go in --covered-by): $TIER" >&2; exit 2 ;; esac
    case "$COVER" in *[!A-Za-z0-9_.:,-]*) echo "gates: --covered-by is a comma list of [A-Za-z0-9_.:-] names: $COVER" >&2; exit 2 ;; esac
  fi
  TREE=$(code_tree) && [ -n "$TREE" ] || { echo "gates: cannot hash the code tree in $ROOT" >&2; exit 2; }
  if [ ${#GATES_ARGS[@]} -eq 0 ]; then
    echo "gates: tree=$TREE ignore=${LOOP_GATE_IGNORE:-docs} max=${MAXH}h"
    P=$(gate_passes "$TREE")
    [ -n "$P" ] && echo "$P" | while read -r t iso age note; do echo "pass: $t at=$iso age=${age}m note=$note"; done || echo "pass: none"
    exit 0
  fi
  CMDTXT=$(printf '%s ' "${CMD[@]}" | tr '\n' ' ' | sed 's/ *$//' | cut -c1-200)
  HIT=$(gate_passes "$TREE" "$TIER${COVER:+,$COVER}" "$CMDTXT" | head -1)
  if [ -n "$HIT" ]; then
    read -r t iso age note <<< "$HIT"
    echo "gates: reuse $TIER — $t passed on this code tree at=$iso (${age}m ago) note=$note; not running: $CMDTXT"
    exit 0
  fi
  echo "gates: run $TIER tree=$TREE: $CMDTXT"
  "${CMD[@]}"; RC=$?
  if [ $RC -ne 0 ]; then echo "gates: $TIER FAIL (exit $RC), not recorded"; exit $RC; fi
  POST=$(code_tree)
  if [ "$POST" != "$TREE" ]; then echo "gates: $TIER passed but not recorded — the gate changed the code tree ($TREE → ${POST:-?})"; exit 0; fi
  mkdir -p "$STATE" || exit 2
  GN=$(echo "$GNOTE" | tr '\n' ' ' | sed 's/ *$//')
  echo "$TREE $TIER $(date +%s) $(date -u +%FT%TZ) ${GN:+$GN }| $CMDTXT" >> "$GLOG" || exit 2
  echo "gates: recorded $TIER tree=$TREE"; exit 0
fi
# review-package [--since <tree>]: the reviewer's view of the slice as one file, made by a script so
# the writer hands over a path and never a description of its own change (the writer's summary is
# exactly what an independent review must not lean on). The working tree is hashed like code_tree
# but keeps the docs (the reviewer checks the slice record and PLAN too); only STOP and .loop.lock
# are left out. The package is the stat and `git diff -U10` from HEAD to that tree, so untracked
# files show up as additions and nothing is missed; with --since <tree> (a tree an earlier package
# printed) it is only what changed since that review: the fix, for the scoped re-review.
# Prints `review-package: wrote <path> from=<rev> tree=<hash> files=<n> bytes=<n>`; exit 3 when
# there is nothing to review. Writes only .autoloop/review/; the index, HEAD and the tree are untouched.
# items: one round, several PLAN items (SKILL.md 排輪; - 同輪：). Nothing is committed before the round's
# one review (review-package diffs HEAD against the working tree), so each item's change is kept apart
# as a patch while the round goes on and committed item by item once the review has passed:
#   items save <ID> -m <msg> -- <path…>  this item's change for those paths (working tree against the index,
#                                       untracked files included) → .autoloop/items/NN-<ID>.patch, then staged.
#                                       Save again after more edits to the same item: a further patch.
#   items drop <ID>                     take the item out of the round: its patches reversed off the index
#                                       and the working tree (all checked first; nothing changes on a conflict)
#                                       and kept under .autoloop/items/dropped/ for the slice record
#   items list                          the saved patches in order
#   items commit                        unstage everything, then per saved patch in order: apply it to the
#                                       index and commit it with its message (hooks run as usual). What is
#                                       left in the working tree afterwards — review fixes, docs — is the
#                                       writer's to commit. Prints `items: committed <ID> <hash>` per commit.
#   items reset                         forget the saved patches (index and working tree untouched)
# Between saves the writer stages nothing itself: each patch is relative to the index the previous saves left.
# Exit 0 done, 2 usage, 3 nothing to save / nothing saved / unknown ID, 4 a patch or commit did not go through.
if [ "$ROLE" = items ]; then
  IUSAGE="usage: run-round.sh items <save <ID> -m MSG -- <path...>|drop <ID>|list|commit|reset>"
  ID_DIR=$STATE/items; ORD=$ID_DIR/order
  git rev-parse --verify -q HEAD >/dev/null || { echo "items: no commit yet in $ROOT" >&2; exit 2; }
  set -- "${ITEMS_ARGS[@]}"; SUB=${1:-}; shift || true
  case "$SUB" in
    save)
      IID=${1:-}; shift || true; IMSG=""
      [ "${1:-}" = -m ] && { IMSG=${2:-}; shift 2 || true; }
      [ "${1:-}" = -- ] && shift
      [ -n "$IID" ] && [ -n "$IMSG" ] && [ $# -gt 0 ] || { echo "$IUSAGE" >&2; exit 2; }
      case "$IID" in */*|*[[:space:]]*) echo "items: bad ID '$IID'" >&2; exit 2 ;; esac
      mkdir -p "$ID_DIR" || exit 2
      git ls-files -z --others --exclude-standard -- "$@" | xargs -0 git add -N -- 2>/dev/null
      N=$(( $( [ -f "$ORD" ] && wc -l < "$ORD" || echo 0 ) + 1 )); NN=$(printf %02d "$N")
      PF=$ID_DIR/$NN-$IID.patch
      git diff --binary -- "$@" > "$PF" || { rm -f "$PF"; exit 2; }
      [ -s "$PF" ] || { rm -f "$PF"; echo "items: nothing to save for $IID in: $*"; exit 3; }
      git add -A -- "$@" || { rm -f "$PF"; echo "items: could not stage $*" >&2; exit 4; }
      printf '%s\t%s\t%s\n' "$NN" "$IID" "$IMSG" >> "$ORD"
      echo "items: saved $IID $PF files=$(grep -c '^diff --git' "$PF")"; exit 0 ;;
    list)
      [ -s "$ORD" ] || { echo "items: none"; exit 0; }
      while IFS=$'\t' read -r NN IID IMSG; do echo "item: $IID patch=$ID_DIR/$NN-$IID.patch files=$(grep -c '^diff --git' "$ID_DIR/$NN-$IID.patch") msg=$IMSG"; done < "$ORD"
      ls "$ID_DIR"/dropped/*.patch 2>/dev/null | sed 's/^/dropped: /'; exit 0 ;;
    drop)
      IID=${1:-}; [ -n "$IID" ] || { echo "$IUSAGE" >&2; exit 2; }
      [ -s "$ORD" ] && cut -f2 "$ORD" | grep -qxF "$IID" || { echo "items: $IID was not saved"; exit 3; }
      PS=$(awk -F'\t' -v id="$IID" '$2 == id { print $1 "-" $2 ".patch" }' "$ORD" | sort -r)
      for P in $PS; do
        git apply -R --check --cached --binary "$ID_DIR/$P" 2>/dev/null && git apply -R --check --binary "$ID_DIR/$P" 2>/dev/null \
          || { echo "items: cannot take $IID out cleanly ($P no longer reverses: a later item or edit touched the same lines); nothing changed"; exit 4; }
      done
      mkdir -p "$ID_DIR/dropped" || exit 2; DTS=$(date +%Y%m%d-%H%M%S)
      for P in $PS; do
        git apply -R --cached --binary "$ID_DIR/$P" && git apply -R --binary "$ID_DIR/$P" || { echo "items: reversing $P failed half-way; see git status" >&2; exit 4; }
        mv "$ID_DIR/$P" "$ID_DIR/dropped/$DTS-$P"; echo "items: dropped $IID $ID_DIR/dropped/$DTS-$P"
      done
      awk -F'\t' -v id="$IID" '$2 != id' "$ORD" > "$ORD.tmp" && mv "$ORD.tmp" "$ORD"; exit 0 ;;
    commit)
      [ -s "$ORD" ] || { echo "items: nothing saved"; exit 3; }
      git reset -q || exit 4
      while [ -s "$ORD" ]; do
        IFS=$'\t' read -r NN IID IMSG < "$ORD"; P=$ID_DIR/$NN-$IID.patch
        if git apply -R --check --cached --binary "$P" 2>/dev/null; then   # already in HEAD: the writer committed it by hand (e.g. after a hook refused the message)
          echo "items: $IID already committed ($(git rev-parse --short HEAD)), skipped"; rm -f "$P"; tail -n +2 "$ORD" > "$ORD.tmp" && mv "$ORD.tmp" "$ORD"; continue
        fi
        git apply --cached --binary "$P" || { echo "items: $IID ($P) does not apply to the index; committed so far stay, the rest is still saved"; exit 4; }
        git commit -q -m "$IMSG" || { echo "items: commit of $IID was refused (hook?); its change is staged: commit it yourself with a fixed message, then run items commit again for the rest"; exit 4; }
        echo "items: committed $IID $(git rev-parse --short HEAD)"
        rm -f "$P"; tail -n +2 "$ORD" > "$ORD.tmp" && mv "$ORD.tmp" "$ORD"
      done
      rm -f "$ORD"; LEFT=$(git status --porcelain | wc -l | tr -d ' ')
      echo "items: done; left in the working tree: $LEFT path(s) (review fixes, docs: commit them yourself)"; exit 0 ;;
    reset) rm -f "$ORD" "$ID_DIR"/[0-9]*-*.patch; echo "items: forgot the saved patches (index and working tree untouched)"; exit 0 ;;
    *) echo "$IUSAGE" >&2; exit 2 ;;
  esac
fi
if [ "$ROLE" = review-package ]; then
  RUSAGE="usage: run-round.sh review-package [--since <tree>]"
  FROM=HEAD
  case "${#RP_ARGS[@]}" in
    0) ;;
    2) [ "${RP_ARGS[0]}" = --since ] || { echo "$RUSAGE" >&2; exit 2; }
       [ "$(git cat-file -t "${RP_ARGS[1]}" 2>/dev/null)" = tree ] || { echo "review-package: --since takes a tree hash printed by an earlier review-package: ${RP_ARGS[1]}" >&2; exit 2; }
       FROM=${RP_ARGS[1]} ;;
    *) echo "$RUSAGE" >&2; exit 2 ;;
  esac
  git rev-parse --verify -q HEAD >/dev/null || { echo "review-package: no commit yet in $ROOT" >&2; exit 2; }
  RTREE=$(snapshot_tree "STOP .loop.lock") && [ -n "$RTREE" ] || { echo "review-package: cannot hash the working tree in $ROOT" >&2; exit 2; }
  NF=$(git diff --name-only "$FROM" "$RTREE" | wc -l | tr -d ' ')
  [ "$NF" -gt 0 ] || { echo "review-package: nothing to review — the working tree is the same as $FROM"; exit 3; }
  mkdir -p "$STATE/review" || exit 2
  case "$FROM" in HEAD) TAG=head-$(git rev-parse --short HEAD) ;; *) TAG=since-$(echo "$FROM" | cut -c1-7) ;; esac
  RPF=$STATE/review/$TAG-$(echo "$RTREE" | cut -c1-7).diff
  {
    echo "# Review package: $FROM → working tree $RTREE"
    echo "# HEAD $(git log -1 --format='%h %s' HEAD)"
    case "$PROFILE" in
      explore) echo "# Profile: explore — review as reviewer.md「探索模式」says (only what would make later rounds go wrong)." ;;
      strict) echo "# Profile: strict" ;;
      *) echo "# Profile: $PROFILE (not strict or explore: review as strict)" ;;
    esac
    [ "$FROM" = HEAD ] && echo "# Whole slice: every change since HEAD, untracked files included as additions." \
                       || echo "# Fix only: what changed since the review that saw tree $FROM."
    echo; echo "## Files"; git diff --name-status "$FROM" "$RTREE"
    echo; echo "## Stat"; git diff --stat "$FROM" "$RTREE"
    echo; echo "## Diff"; git diff -U10 "$FROM" "$RTREE"
  } > "$RPF" || exit 2
  echo "review-package: wrote $RPF from=$FROM tree=$RTREE files=$NF bytes=$(wc -c < "$RPF" | tr -d ' ')"
  exit 0
fi
# settings: every loop setting of this repo as one table in a fixed order, so the report of each init
# reads the same and two inits can be compared line by line. Values and their source: the environment
# (only what it held before this script loaded the files), .autoloop/local.json, .autoloop.json; then
# the agent adapter's own rows (subagent files, allow rule) and the install state. Read-only.
if [ "$ROLE" = settings ]; then
  SETTINGS_ENVKEYS=$ENV_LOOP_KEYS SETTINGS_DEFAULT_AGENT=$DEFAULT_AGENT perl -CSD -Mutf8 -MJSON::PP -e '
    my (%env, %src);
    for my $f (@ARGV) {   # .autoloop.json first, local.json over it
      open my $h, "<:raw", $f or next; local $/; my $j = eval { JSON::PP->new->utf8->decode(<$h>) };
      next unless ref $j eq "HASH";
      my $name = $f =~ m{/\.autoloop/local\.json$} ? ".autoloop/local.json" : ".autoloop.json";
      for (grep { /^LOOP_[A-Z0-9_]+$/ } keys %$j) { $env{$_} = $j->{$_}; $src{$_} = $name }
    }
    for (split " ", $ENV{SETTINGS_ENVKEYS} // "") { next unless /^LOOP_[A-Z0-9_]+$/; my $v = $ENV{$_}; utf8::decode($v); $env{$_} = $v; $src{$_} = "環境變數" }
    my @rows = (
      [LOOP_PROFILE => "strict", "模式：strict 嚴謹、explore 探索"],
      [LOOP_AGENT_IMPLEMENT => "$ENV{SETTINGS_DEFAULT_AGENT}", "實作輪的 agent"], [LOOP_AGENT_DECIDE => "$ENV{SETTINGS_DEFAULT_AGENT}", "決策輪、驗收輪的 agent"],
      [LOOP_MODEL_IMPLEMENT => "未設（不能開輪）", "實作輪模型"], [LOOP_EFFORT_IMPLEMENT => "未設（不能開輪）", "實作輪強度"],
      [LOOP_MODEL_DECIDE => "未設（不能開輪）", "決策輪、驗收輪、resolve、audit 的模型"], [LOOP_EFFORT_DECIDE => "未設（不能開輪）", "同上的強度"],
      [LOOP_MODEL_MAIN => "未設", "run 主 session 模型"], [LOOP_EFFORT_MAIN => "未設", "run 主 session 強度"],
      (map { ["LOOP_MODEL_$_" => "跟角色走", "子代理覆寫"], ["LOOP_EFFORT_$_" => "跟角色走", "子代理覆寫"] } qw(REVIEWER DECIDER EXPLORER VISUAL_QA)),
      [LOOP_WORKER_AUTH => "inherit（照環境）", "工作者用金鑰（api-key）還是訂閱登入（subscription）"],
      [LOOP_BUDGET => "20", "每輪費用上限（美元；api-key 時是真的會花掉的錢）"], [LOOP_STALL => "1800", "沒進展多久算停滯（秒）"],
      [LOOP_WAIT_MAX => "7200", "只有等待心跳最多撐多久（秒）"], [LOOP_BASH_MAX => "7200", "單次指令上限（秒）"],
      [LOOP_ROUND_SOFT => "60", "時間檢查點（分鐘，0 關）"], [LOOP_ROUND_MAX => "0", "單輪硬上限（分鐘，0 不設）"],
      [LOOP_DISK_MIN => "5G", "可用空間低於這個就不開輪（0 關）"], [LOOP_SCRATCH_KEEP => "2", "沒正常結束的輪留幾份暫存目錄"],
      [LOOP_LOG_DAYS => "30", "logs／review 留幾天（摘要行不刪，0 不刪）"],
      [LOOP_MAIN_CTX => "300000", "主 session 上下文門檻（token）"], [LOOP_WORKER_CTX => "400000", "工作者上下文門檻（token）"],
      [LOOP_GATE_IGNORE => "docs", "算程式碼樹時扣掉的路徑"], [LOOP_GATE_REUSE_MAX => "24", "gate PASS 沿用多久（小時）"],
      [LOOP_GATE_PERIODIC => "無（沒有定期完整檢查）", "定期完整檢查的級別與門檻；到期只提醒，使用者說了才跑"],
      [LOOP_GATE_EXCLUSIVE => "無", "要獨占整機的 gate 級別"], [LOOP_PRODUCT_IDS => "無（沒有大局提醒）", "產品項目 ID 的 regex"],
      [LOOP_PROPOSAL_TTL => "7", "提案放幾天算逾期（0 關）"], [LOOP_QUEUE_MODE => "共用（標 [獨占] 的那輪獨占）", "整機槽位"],
      [LOOP_QUEUE_RES => "無", "每輪都鎖的裝置"], [LOOP_MACHINE_DIR => "~/.cache/autoloop", "槽位目錄"],
      [LOOP_SWEEP_PATTERN => "內建清單", "每輪結束清掉的程序"], [LOOP_BACKGROUND_TASKS => "關", "工作者能不能用背景"],
      [LOOP_NOTIFY_CMD => "無（桌面 app 推播）", "通知指令"], [LOOP_LOG_DIR => "docs/progress/log", "切片記錄目錄"],
      [LOOP_ACCEPT_DIR => "docs/progress/accept", "驗收報告目錄"], [LOOP_PLAN_FILE => "docs/progress/PLAN.md", "PLAN"],
      [LOOP_STATUS_FILE => "docs/progress/STATUS.md", "STATUS"], [LOOP_NEEDS_USER => "docs/progress/NEEDS-USER.md", "NEEDS-USER"],
    );
    my %known = map { $_->[0] => 1 } @rows;
    my $cell = sub { my $v = shift // ""; $v =~ s/\|/\\|/g; $v =~ s/\n/ /g; $v };
    print "| 設定 | 值 | 來源 | 說明 |\n|---|---|---|---|\n";
    for my $r (@rows) { my ($k, $d, $why) = @$r;
      if (exists $env{$k}) { printf "| %s | %s | %s | %s |\n", $k, $cell->($env{$k}), $src{$k}, $why }
      else { printf "| %s | %s | 預設 | %s |\n", $k, $d, $why } }
    for my $k (sort grep { /^LOOP_/ && !$known{$_} } keys %env) { printf "| %s | %s | %s | 本 repo 自己的 |\n", $k, $cell->($env{$k}), $src{$k} }
  ' "$CONFIG" "$LOCAL_CONFIG"
  agent_settings_rows "$(marker_field assets)"
  printf '| 安裝狀態 | %s / %s | .autoloop/install.json | skill 是 %s / %s%s |\n' "${MV:-none}" "$MB" "$VERSION" "$BUILD" \
    "$( [ "${MV:-none}/$MB" = "$VERSION/$BUILD" ] && echo '，一致' || echo '，不一致：要重跑 init')"
  exit 0
fi
# next: the run main session's decision table, in next.pl so it is code (testable, immune to context
# compaction) rather than prose the model has to re-apply every round. It reads this script's own
# check, the newest summary and main.json, and prints the action; it writes nothing.
if [ "$ROLE" = next ]; then
  CK=$(LOOP_ROOT=$ROOT bash "${BASH_SOURCE[0]}" check 2>/dev/null) || { echo "next: check failed" >&2; exit 2; }
  NEXT_CHECK=$CK NEXT_ROOT=$ROOT perl "$LOOP_HOME/next.pl" ${NEXT_ARGS[@]+"${NEXT_ARGS[@]}"}
  exit $?
fi
if [ "$ROLE" != check ] && [ "$ROLE" != sweep ]; then
  [ -f "$CONFIG" ] || { echo "no $CONFIG: run /autoloop init" >&2; exit 2; }
  [ -f "$INSTALL" ] || { echo "no $INSTALL (install state of this machine): run /autoloop init" >&2; exit 2; }
  if [ "$MV" != "$VERSION" ] || [ "$MB" != "$BUILD" ]; then
    echo "MISMATCH: repo install state version=$MV build=$MB, skill version=$VERSION build=$BUILD — the skill was reinstalled; run /autoloop init, then open a new /autoloop run" >&2; exit 77
  fi
fi
if [ -f "$HOLD" ] && [ "$ROLE" != check ] && [ "$ROLE" != sweep ]; then
  echo "HOLD: $(head -c 200 "$HOLD" | tr '\n' ' ') — not starting a round" >&2; exit 76
fi
if [ "$ROLE" != check ]; then
LOGDIR=$STATE/logs; mkdir -p "$LOGDIR"
TS=$(date +%Y%m%d-%H%M%S)
OUT=$LOGDIR/$TS-$ROLE.json; ERR=$LOGDIR/$TS-$ROLE.err; SUM=$LOGDIR/$TS-$ROLE.summary

# --- one round per repo -------------------------------------------------------
if [ -f "$RUNLOCK" ]; then
  OLD=$(cat "$RUNLOCK" 2>/dev/null)
  if [ -n "$OLD" ] && os_alive "$OLD"; then
    echo "BUSY: round pid $OLD is still running (lock $RUNLOCK)" >&2; exit 75
  fi
  # The previous round's runner is dead, so no round is running: its .loop.lock is stale
  # whatever its mtime says (the 30-minute heartbeat rule is for rounds we don't own).
  echo "stale $RUNLOCK (pid $OLD dead) removed" >&2; rm -f "$RUNLOCK" "$PHASE" "$ROOT/.loop.lock"
fi
echo $$ > "$RUNLOCK"
fi

# --- processes this script must never kill: itself and its ancestors ---------
SAFE=" $$ "
p=$PPID
while [ "$p" -gt 1 ] 2>/dev/null; do SAFE="$SAFE$p "; p=$(os_ppid "$p"); [ -z "$p" ] && break; done
# ...nor anything in the caller's own job (e.g. `run-round.sh implement | tail -1`): same process group.
# The worker runs in its own group (os_group_exec), so its leftovers are still swept.
MYPGID=$(os_pgid $$)

# Leftover policy: a process is swept only if its cwd is inside this repo AND its command
# looks like a build/test/server tool. Shells, editors, every agent's own app and CLI (each adapter's
# agent_protected) and this script's own process tree are never touched, so a terminal the user left
# open in the repo survives.
SWEEP_PATTERN=${LOOP_SWEEP_PATTERN:-'(^|/)(vite|node|npm|npx|pnpm|yarn|tsc|esbuild|blender|cargo|rustc|playwright|chrom[a-z]*|python3?|tail|watchman)( |$)'}
KILLED=""
PROTECTED=()   # command-line fragments of every known agent's app and CLI
while IFS= read -r l; do [ -n "$l" ] && PROTECTED+=("$l"); done < <(for a in $(agent_names); do ( . "$LOOP_HOME/agents/$a.sh" && agent_protected ) 2>/dev/null; done)
sweep() {  # sets KILLED="<pid>(<cmd>) ..." — no subshell, so the list survives
  KILLED=""
  while read -r pid cwd; do
    [ -z "$pid" ] && continue
    case "$SAFE" in *" $pid "*) continue ;; esac
    [ -n "$MYPGID" ] && [ "$(os_pgid "$pid")" = "$MYPGID" ] && continue
    local cmd pr skip=""; cmd=$(os_cmdline "$pid")
    [ -z "$cmd" ] && continue
    for pr in ${PROTECTED[@]+"${PROTECTED[@]}"}; do case "$cmd" in *"$pr"*) skip=1; break ;; esac; done
    [ -z "$skip" ] || continue
    echo "$cmd" | grep -qE "$SWEEP_PATTERN" || continue
    local tag; tag="$pid($(echo "$cmd" | cut -c1-30 | tr ' ' '_'))"
    if [ "${1:-}" = dry ]; then KILLED="$KILLED $tag"; continue; fi
    os_signal TERM "$pid" && KILLED="$KILLED $tag"
  done < <(os_cwds | awk -v root="$ROOT" '
      {pid=$1; d=substr($0, length($1)+2); if (d==root || index(d, root "/")==1) print pid, d}')
  if [ -n "$KILLED" ] && [ "${1:-}" != dry ]; then sleep 2; for k in $KILLED; do os_signal KILL "${k%%(*}"; done; fi
}

if [ "$ROLE" = check ]; then  # init's diagnosis: same rules as a real round, nothing changed
  P=missing; command -v perl >/dev/null && perl -MJSON::PP -e1 2>/dev/null && P=ok
  # agent=[implement:<name>:<CLI path|missing> decide:<name>:<CLI path|missing>]: each worker role's agent and its CLI
  C=""; for RA in implement:${LOOP_AGENT_IMPLEMENT:-$DEFAULT_AGENT} decide:${LOOP_AGENT_DECIDE:-$DEFAULT_AGENT}; do
    A=${RA#*:}
    if [ -f "$LOOP_HOME/agents/$A.sh" ]; then X=$( ( . "$LOOP_HOME/agents/$A.sh" && agent_bin ) 2>/dev/null ); X=${X:-missing}; else X=no-adapter; fi
    C="$C ${RA%%:*}:$A:$X"; done; C=${C# }
  B=no; [ -f "$RUNLOCK" ] && os_alive "$(cat "$RUNLOCK" 2>/dev/null)" && B="pid $(cat "$RUNLOCK")"
  L=none; [ -f "$ROOT/.loop.lock" ] && L="$(( ( $(date +%s) - $(os_mtime "$ROOT/.loop.lock") ) / 60 ))min-old"
  # stop=no|user|resolve|run|decide|accept|supervisor|other: who wrote STOP (its `by=` field).
  # No by= at all (e.g. `touch STOP`) = the user; a by= nobody knows = other (someone's write in progress).
  S=no
  if [ -e "$ROOT/STOP" ]; then
    S=$(sed -nE 's/.*(^|[[:space:]])by=([A-Za-z]+).*/\2/p' "$ROOT/STOP" 2>/dev/null | head -1)
    case "$S" in resolve|run|decide|accept|supervisor) ;; "") S=user ;; *) S=other ;; esac
  fi
  # hold=none|<minutes>min-old; hold-session=<id> from the marker, so resolve can check it still owns it.
  H=none; HS=none
  if [ -f "$HOLD" ]; then
    H="$(( ( $(date +%s) - $(os_mtime "$HOLD") ) / 60 ))min-old"
    HS=$(sed -nE 's/.*"session" *: *"([^"]*)".*/\1/p' "$HOLD" 2>/dev/null | head -1); [ -n "$HS" ] || HS=unknown
  fi
  K=none; [ -f "$PARKED" ] && K="$(( ( $(date +%s) - $(os_mtime "$PARKED") ) / 60 ))min-old"
  M="implement:${LOOP_MODEL_IMPLEMENT:-unset}/${LOOP_EFFORT_IMPLEMENT:-unset} decide:${LOOP_MODEL_DECIDE:-unset}/${LOOP_EFFORT_DECIDE:-unset} main:${LOOP_MODEL_MAIN:-unset}/${LOOP_EFFORT_MAIN:-unset}"
  # Subagent overrides (optional, chosen at init): listed only when set, with the effective pair
  # (the unset half inherits the subagent's role, same as the agents= comparison below).
  for SA in reviewer:REVIEWER:DECIDE decider:DECIDER:DECIDE explorer:EXPLORER:IMPLEMENT visual-qa:VISUAL_QA:IMPLEMENT; do
    IFS=: read -r SN SK SR <<<"$SA"; OM=LOOP_MODEL_$SK; OE=LOOP_EFFORT_$SK; RM=LOOP_MODEL_$SR; RE=LOOP_EFFORT_$SR
    [ -n "${!OM:-}${!OE:-}" ] && M="$M $SN:${!OM:-${!RM:-unset}}/${!OE:-${!RE:-unset}}"
  done
  # What the main loop decides on, parsed here so it never hand-rolls grep/awk:
  #   open=[new:N waiting:N halt:N]  OPEN items in NEEDS-USER: not yet triaged by a decision round /
  #                                  waiting for the user with "- 等使用者：擋住 …" / "- 等使用者：全停 …"
  #                                  (judged by the first word after the colon, so "擋住 X（不全停）" waits;
  #                                  a line starting with anything else counts as new: the next decision
  #                                  round rewrites it). An item's status is the last OPEN/RESOLVED/APPLIED
  #                                  word of its heading outside （…）/(…), so a title saying OPEN is not one.
  #   new-ids=[NU-010 NU-011]        the IDs behind open's new: (what a decision round is about to triage)
  #   resolved=N  RESOLVED items in NEEDS-USER (an implement round applies them first)
  #   next=<ID>[+<ID>…]|none  the topmost TODO item in PLAN (BLOCKED skipped; status from the heading or the
  #                   `- 狀態：` line under it) and the same-round members right after it: what an implement round will do
  #   pending=N   lines "- [" under "## 等你" in STATUS, minus the answered ones;   answered=N   those whose
  #               first ID (NU-12, UI-97…) is in .autoloop/hold's "items": the user has answered them and
  #               resolve is waiting for a gap to write (web-games: 20 of 29 "waiting for you" were answered);
  #   stale=[N: <ID> …]  the pending `[核准]` lines whose 「提於 YYYY-MM-DD」 is LOOP_PROPOSAL_TTL days old or
  #               more (part of pending=, not on top of it; [0:] when TTL is 0)
  #   dirty=yes|no   git status --porcelain
  #   ctx=<tokens>|?  context use of the calling session (ctx-usage.sh: an agent session it recognises)
  #   caller=<session id>|none window-tool=yes|no  who called (ctx-usage.sh's session=) and whether its host
  #                   has its own context tool (next then requires --ctx)
  #   host=<name>|none  the interactive host of the caller (ctx-usage.sh's host=): its capability table is
  #                   hosts/<name>.md, which the protocols read with themselves
  #   compacted=<n>|? reread=yes|no  compactions in the caller's transcript; reread=yes when the caller is
  #                   the main session recorded in .autoloop/main.json and n is above its "compacted"
  #                   (then a second line spells out what to do, since the protocol it needs was compacted away)
  NU=$ROOT/${LOOP_NEEDS_USER:-docs/progress/NEEDS-USER.md}; ST=$ROOT/${LOOP_STATUS_FILE:-docs/progress/STATUS.md}
  if [ ! -f "$NU" ]; then O=missing; NI=""; RS=0; else   # open=[missing]: no NEEDS-USER file (fine where the protocol drops an empty file; otherwise LOOP_NEEDS_USER is wrong)
  O=$(perl -CSD -Mutf8 -ne '
    if (my ($id) = /^#{2,4}\s+(NU-\d+)/) { (my $h = $_) =~ s/^#{2,4}\s+NU-\d+//; $h =~ s/（[^）]*）|\([^)]*\)//g;
      my $s = ($h =~ /\b(OPEN|RESOLVED|APPLIED)\b/g)[-1] // ""; push @i, {id => $id, open => $s eq "OPEN", res => $s eq "RESOLVED", w => ""}; next }
    if (@i && /^#{1,4}\s/) { push @i, {id => "", open => 0, res => 0, w => ""}; next }
    if (@i && /^-\s*等使用者[：:]\s*[*`]*(\S{2})/) { $i[-1]{w} = $1 eq "全停" ? "halt" : $1 eq "擋住" ? "wait" : "" }
    END { my %n = (new => 0, waiting => 0, halt => 0); my @new;
          for (grep { $_->{open} } @i) { my $k = $_->{w} eq "halt" ? "halt" : $_->{w} eq "wait" ? "waiting" : "new"; $n{$k}++; push @new, $_->{id} if $k eq "new" }
          my $r = grep { $_->{res} } @i;
          print "new:$n{new} waiting:$n{waiting} halt:$n{halt}|@new|$r" }' "$NU" 2>/dev/null || echo 'new:? waiting:? halt:?||?')
  IFS='|' read -r O NI RS <<< "$O"; fi
  NX=$(plan_next | cut -d'|' -f1); [ -n "$NX" ] || NX=none
  # rounds=[<N>: <round> …]: the rounds not started yet (TODO items, a same-round group counted once as
  # A+B), what resolve and the main session look at before adding PLAN items (SKILL.md 排輪).
  # accept=<ID>|none: the first DONE milestone item (`- 里程碑：`) whose acceptance report
  # (LOOP_ACCEPT_DIR, default docs/progress/accept/<ID>.md) is not there yet: next.pl starts an accept round.
  AC=$(plan_accept | cut -d'|' -f1); [ -n "$AC" ] || AC=none
  # unblock=<ID>,<ID>…|none: BLOCKED items whose 阻擋 line names only PLAN items that are all DONE now
  # (plan_scan): next=/rounds= already count them as TODO; the implement round flips them back.
  UB=$(plan_unblock); [ -n "$UB" ] || UB=none
  # round-cost=[n:<N> p25:<min>min/$<cost> median:<min>min/$<cost>]|none: the last 20 implement rounds that
  # finished a slice (LOOP-STATUS: CONTINUE, not an apply-only "PLAN 沒有 TODO" round), from .autoloop/logs
  # summaries. p25 is about one round's fixed cost (build, gates, review, record): what a round that is
  # not merged costs extra (SKILL.md 排輪); median is a usual round, for "does it fit in one round".
  RC2=$(cd "$STATE/logs" 2>/dev/null && ls -1 -- *-implement.summary 2>/dev/null | sort | tail -n 200 | perl -ne '
    chomp; open my $f, "<", $_ or next; my $l = <$f>; close $f; next unless defined $l;
    next unless $l =~ /\| LOOP-STATUS: CONTINUE/ && $l !~ /沒有 TODO|no TODO/;
    my ($t) = $l =~ / exit=\d+ (\d+)s /; my ($c) = $l =~ / cost=\$([\d.]+) /; next unless defined $t && defined $c && $c > 0;
    push @r, [$t, $c];
    END { @r = @r[-20 .. -1] if @r > 20; exit unless @r; my @t = sort { $a <=> $b } map { $_->[0] } @r; my @c = sort { $a <=> $b } map { $_->[1] } @r;
      my $q = sub { my ($a, $p) = @_; $a->[int($p * $#$a + 0.5)] };
      printf "[n:%d p25:%dmin/\$%.2f median:%dmin/\$%.2f]", scalar @r, $q->(\@t, .25) / 60 + .5, $q->(\@c, .25), $q->(\@t, .5) / 60 + .5, $q->(\@c, .5) }')
  [ -n "$RC2" ] || RC2=none
  RN=$(plan_rounds); RNL=${RN#*|}; RNS="[${RN%%|*}:${RNL:+ $RNL}]"; [ -n "$RN" ] || RNS="[?]"
  # machine=[mode:<exclusive|shared|off> held:<repo>/<mode>/<age> … waiting:<n>]: the mode this repo's
  # next implement round would take, and who holds / waits for the machine slot right now.
  # res=[none | <name> held:<repo>/exclusive/<age> waiting:<n> | …]: the named resources this repo's next
  # implement round would lock, each with its own holders and line; none under mode off.
  QM=$(queue_mode); case "$QM" in exclusive|shared|off) ;; *) QM="invalid($QM)" ;; esac
  QG=none; [ "$QM" = off ] || QG=$(gate_due "$(spec_without "${LOOP_GATE_EXCLUSIVE:-}" "$(periodic_tier)")"); QG=${QG:-none}; QG=${QG// /:}   # the due load-sensitive gate tier, if any
  MS=$(machine_state)
  QRV=none; QR=""; [ "$QM" = off ] || QR=$(queue_res); BR=$(bad_res "$QR")
  if [ -n "$BR" ]; then QRV="invalid($BR)"; elif [ -n "$QR" ]; then
    QRV=""; IFS=, read -ra RL <<< "$QR"; for r in "${RL[@]}"; do QRV="$QRV${QRV:+ | }$r $(queue_state "$MDIR/res/$r")"; done
  fi
  HI=$(perl -CSD -Mutf8 -0777 -ne 'print $1 if /"items"\s*:\s*"([^"]*)"/' "$HOLD" 2>/dev/null)
  read -r PN AN SN <<< "$(HI=$HI TTL=$PROPOSAL_TTL perl -CSD -Mutf8 -MTime::Local=timegm -ne 'BEGIN { %a = map { $_ => 1 } ($ENV{HI} // "") =~ /\b([A-Z][A-Z0-9]*-\d+[a-z]?)\b/g;
      ($ttl) = ($ENV{TTL} // "") =~ /^\s*(\d+)\s*$/; $ttl //= 7; my @t = localtime; $today = timegm(0, 0, 0, $t[3], $t[4], $t[5]) }
    $f = 1, next if /^##\s+等你/; $f = 0 if /^##\s/; next unless $f && /^- \[/;
    my ($id) = /\b([A-Z][A-Z0-9]*-\d+[a-z]?)\b/; if (defined $id && $a{$id}) { $d++; next } $n++;
    if ($ttl > 0 && /^- \[核准\]/ && /提於\s*(\d{4})-(\d{2})-(\d{2})/) {
      my $at = eval { timegm(0, 0, 0, $3, $2 - 1, $1) }; if (defined $at && ($today - $at) / 86400 >= $ttl) { $s++; push @s, $id if defined $id } }
    END { print $n + 0, " ", $d + 0, " [", $s + 0, ":", join("", map { " $_" } @s), "]" }' "$ST" 2>/dev/null || echo "? ? [?]")"
  D=no; [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ] && D=yes
  CX='?'; CC='?'; RD=no
  CU=$(bash "$LOOP_HOME/ctx-usage.sh" 2>/dev/null)
  CALLER=$(sed -nE 's/.*(^| )session=([^ ]+).*/\2/p' <<< "$CU"); CALLER=${CALLER:-none}
  WTOOL=$(sed -nE 's/.*(^| )window-tool=(yes|no).*/\2/p' <<< "$CU"); WTOOL=${WTOOL:-no}
  HOST=$(sed -nE 's/.*(^| )host=([a-z0-9-]+).*/\2/p' <<< "$CU"); HOST=${HOST:-none}
  if [ "$CALLER" != none ]; then
    CX=$(sed -nE 's/^ctx=([0-9]+|\?).*/\1/p' <<< "$CU"); CC=$(sed -nE 's/.*compacted=([0-9]+).*/\1/p' <<< "$CU")
    [ -n "$CX" ] || CX='?'; [ -n "$CC" ] || CC='?'
    if [ "$CC" != '?' ]; then
      RC0=$(CALLER=$CALLER perl -MJSON::PP -0777 -ne 'my $j = eval { decode_json($_) } or exit; print $j->{compacted} // 0 if ($j->{sessionId} // "") eq $ENV{CALLER}' "$ROOT/.autoloop/main.json" 2>/dev/null)
      [ -n "$RC0" ] && [ "$CC" -gt "$RC0" ] 2>/dev/null && RD=yes
    fi
  fi
  # recent=[product:N other:N streak:N]: slice records by mtime (ID = file name without .md).
  # product/other count the newest 5 (ID matches LOOP_PRODUCT_IDS or not); streak = consecutive
  # non-product slices from the newest, over the newest 20. Without LOOP_PRODUCT_IDS: the ID-prefix
  # histogram of the newest 5 ("OPS:3 WF:2"). [none] when there are no slice records. README.md is not one.
  LOGD=$ROOT/${LOOP_LOG_DIR:-docs/progress/log}
  RC=$(ls -t "$LOGD"/*.md 2>/dev/null | grep -vi '/README\.md$' | head -20 | perl -ne '
    chomp; s{.*/}{}; s/\.md$//; push @ids, $_;
    END { print("none"), exit unless @ids;
      my @w = @ids[0 .. ($#ids < 4 ? $#ids : 4)]; my $re = $ENV{LOOP_PRODUCT_IDS};
      if (defined $re && length $re) {
        my $prod = grep { /$re/ } @w; my ($streak, $seen) = (0, 0);
        for (@ids) { if (/$re/) { $seen = 1 } else { $streak++ unless $seen } }
        printf "product:%d other:%d streak:%d", $prod, @w - $prod, $streak;
      } else {
        my %h; $h{ (/^([^-]+)/)[0] // "?" }++ for @w;
        print join " ", map { "$_:$h{$_}" } sort keys %h;
      } }' 2>/dev/null || echo "?")
  # agents=ok|none|<name>:<field>=<actual>≠<expected> …: the subagent files' model/effort against the
  # policy init applies (agent_subagents_check in the implement agent's adapter). Reported only; the
  # main session reminds once at start-up, init realigns.
  AG=$(agent_subagents_check); AG=${AG:-?}
  # waits=ok|<NAME>=<sec>≥<stall|wait-max>… : the repo's wait limits (env keys with a WAIT word, e.g.
  # LOOP_LOAD_WAIT; *_MS in milliseconds) that reach LOOP_STALL (a script that waits that long without
  # writing $LOOP_WAIT_BEAT is killed as stalled) or LOOP_WAIT_MAX (killed even with the heartbeat).
  # Values as the settings resolve (environment, .autoloop/local.json, .autoloop.json: loaded above).
  WT=$(perl -e '
    my %v = %ENV;
    my $num = sub { my $x = shift; defined $x && $x =~ /^\s*(\d+)\s*$/ ? $1 : undef };
    my $stall = $num->($v{LOOP_STALL}) // 1800; my $max = $num->($v{LOOP_WAIT_MAX}) // 7200; $max = $stall if $max < $stall;
    my @w;
    for my $k (sort keys %v) {
      next unless $k =~ /(^|_)WAIT(_|$)/i && $k ne "LOOP_WAIT_MAX" && $k ne "LOOP_WAIT_BEAT";
      my $n = $num->($v{$k}) // next; $n = int($n / 1000) if $k =~ /_MS$/i;
      push @w, "$k=$n≥" . ($n >= $max ? "wait-max:$max" : "stall:$stall") if $n >= $stall;
    }
    print @w ? join(" ", @w) : "ok"' 2>/dev/null || echo "?")
  sweep dry
  # worker-auth=<mode>:<how a worker would sign in>: LOOP_WORKER_AUTH and the adapter's answer in the
  # environment a worker gets (agent_auth: no request is sent), or invalid(<value>). next stops before a
  # round when a mode other than inherit does not match.
  # periodic=[none] | [tier:<t> due:<never|age=<h>h|slices=<n>> mode:<m>] | [tier:<t> ok mode:<m>] |
  # [invalid(<value>)]: LOOP_GATE_PERIODIC and whether it is due on this code tree (gate_due, counting
  # passes and the user's skips); mode is what a --periodic round would take. next reminds when due.
  PB=$(periodic_bad)
  if [ -n "$PB" ]; then PV="invalid($PB)"
  elif [ -z "${LOOP_GATE_PERIODIC:-}" ]; then PV=none
  else
    PT=$(periodic_tier); PD=$(gate_due "$LOOP_GATE_PERIODIC"); PM=$(PERIODIC_RUN=1 queue_mode)
    if [ -n "$PD" ]; then PV="tier:$PT due:${PD##* } mode:$PM"; else PV="tier:$PT ok mode:$PM"; fi
  fi
  case "$WORKER_AUTH" in inherit|api-key|subscription) WAV="$WORKER_AUTH:$(agent_auth "$WORKER_AUTH")" ;; *) WAV="invalid($WORKER_AUTH)" ;; esac
  MK=missing; [ -f "$INSTALL" ] && MK="${MV:-none}/$MB"
  CF=missing; [ -f "$CONFIG" ] && CF=ok
  PF=$PROFILE; case "$PF" in strict|explore) ;; *) PF="invalid($PF)" ;; esac
  echo "check: version=$VERSION build=$BUILD marker=$MK config=$CF root=$ROOT perl=$P agent=[$C] bgtasks=$BGTASKS round-running=$B round-phase=[$(phase_view)] loop-lock=$L stop=$S hold=$H hold-session=$HS parked=$K ignored=$IGN models=[$M] profile=$PF agents=[$AG] waits=[$WT] open=[$O] new-ids=[$NI] resolved=$RS next=$NX rounds=$RNS accept=$AC unblock=$UB round-cost=$RC2 pending=$PN answered=${AN:-0} stale=${SN:-[?]} recent=[$RC] dirty=$D disk=$(disk_view) periodic=[$PV] worker-auth=$WAV ctx=$CX compacted=$CC reread=$RD caller=$CALLER window-tool=$WTOOL host=$HOST machine=[mode:$QM gate:$QG $MS] res=[$QRV] would-kill=[${KILLED# }]"
  [ "$WT" = ok ] || [ "$WT" = '?' ] || echo "warn: wait limit at or above the stall window: $WT — a repo script waiting that long without writing \$LOOP_WAIT_BEAT is killed as stalled (LOOP_STALL); past LOOP_WAIT_MAX it is killed even with the heartbeat. Make the script write the heartbeat while it waits, or lower its limit."
  [ "$RD" = yes ] && echo "reread: this session was compacted (compacted=$CC, main.json records $RC0). Before anything else: Read $LOOP_HOME/run.md and $LOOP_HOME/hosts/$HOST.md in full and follow run.md's section 上下文被壓縮之後 (〔載入工具〕 again, then record compacted=$CC with the state subcommand; next reads the counters and a pending 停 from .autoloop/main.json itself)."
  exit 0
fi

if [ "$ROLE" = sweep ]; then
  sweep; NOTE=""
  drop_dead_records
  if [ -f "$ROOT/.loop.lock" ]; then NOTE=" lock=removed($(head -c 120 "$ROOT/.loop.lock" | tr '\n' ' '))"; rm -f "$ROOT/.loop.lock"; fi
  rm -f "$RUNLOCK" "$PHASE"
  echo "sweep: killed=[${KILLED# }]$NOTE"; exit 0
fi

# --milestone <ID>: which milestone an accept round checks (default: check's accept=, the first DONE
# `- 里程碑：` item without a report). The prompt gets a last line `ACCEPT-MILESTONE: <ID>`.
if [ "$ROLE" = accept ]; then
  [ -n "${MILESTONE:-}" ] || MILESTONE=$(plan_accept | cut -d'|' -f1)
  [ -n "$MILESTONE" ] || { echo "accept: no DONE milestone item without a report (PLAN \`- 里程碑：\`, reports in ${ACCEPT_DIR#"$ROOT"/})" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2; }
elif [ -n "${MILESTONE:-}" ]; then echo "--milestone is for accept rounds only" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2
fi
# --periodic: this implement round runs only the periodic full check (LOOP_GATE_PERIODIC), the user
# having asked for it. The prompt gets a last line `PERIODIC-GATE: <spec>`; the summary's item= is periodic:<tier>.
if [ -n "${PERIODIC_RUN:-}" ]; then
  [ "$ROLE" = implement ] || { echo "--periodic is for implement rounds only" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2; }
  [ -n "${LOOP_GATE_PERIODIC:-}" ] && [ -z "$(periodic_bad)" ] || { echo "--periodic needs LOOP_GATE_PERIODIC as <tier>[:<hours>h][:<slices>] (is '${LOOP_GATE_PERIODIC:-}')" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2; }
fi
# --- machine slot and named resources (implement and accept; see MDIR above) ---------------
QMODE=none; QRES=""; QUEUED=0; HOLDERS=()
if [ "$ROLE" = accept ]; then   # it builds and drives the product: in the machine queue like an implement round
  QMODE=${QMODE_OPT:-${LOOP_QUEUE_MODE:-shared}}
  case "$QMODE" in exclusive|shared|off) ;; *) echo "bad queue mode '$QMODE' (--mode or LOOP_QUEUE_MODE): exclusive, shared or off" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2 ;; esac
  [ "$QMODE" = off ] || QRES=$(perl -CSDA -Mutf8 -e 'my %s; $s{lc $_} = 1 for grep { length } split /[\s,，、]+/, shift; print join ",", sort keys %s' "${QRES_OPT:-${LOOP_QUEUE_RES:-}}")
  BADR=$(bad_res "$QRES")
  [ -z "$BADR" ] || { echo "bad resource name '$BADR' (--res or LOOP_QUEUE_RES)" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2; }
fi
if [ "$ROLE" = implement ]; then
  QMODE=$(queue_mode)
  case "$QMODE" in exclusive|shared|off) ;; *) echo "bad queue mode '$QMODE' (--mode, PLAN tag or LOOP_QUEUE_MODE): exclusive, shared or off" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2 ;; esac
  [ "$QMODE" = off ] || QRES=$(queue_res)
  BADR=$(bad_res "$QRES")
  [ -z "$BADR" ] || { echo "bad resource name '$BADR' ([獨占:<名稱>] tag, - 獨占： field, --res or LOOP_QUEUE_RES): letters, digits, _ . - (not first), at most 8 names" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2; }
fi
if { [ "$ROLE" = implement ] || [ "$ROLE" = accept ]; } && [ "$QMODE" != off ]; then
  IFS=, read -ra RL <<< "$QRES"
  # (checked with touch first: a failed redirection on exec would end a non-interactive shell outright)
  QDIRS=("$MDIR"); for r in ${RL[@]+"${RL[@]}"}; do QDIRS+=("$MDIR/res/$r"); done
  for q in "${QDIRS[@]}"; do
    if ! mkdir -p "$q/holders" "$q/waiting" 2>/dev/null || ! touch "$q/slot" 2>/dev/null; then
      echo "machine slot dir not usable: $q (set LOOP_MACHINE_DIR, or LOOP_QUEUE_MODE=off)" >&2; rm -f "$RUNLOCK" "$PHASE"; exit 2
    fi
  done
  T0=$(date +%s); TICKET=""; WAITFOR="the machine slot"
  on_wait_signal() {   # TaskStop / kill while waiting: nothing was started, leave nothing behind
    trap - TERM INT HUP; kill "${SP:-}" 2>/dev/null; wait "${SP:-}" 2>/dev/null; rm -f "$RUNLOCK" "$PHASE" ${TICKET:+"$TICKET"} ${HOLDERS[@]+"${HOLDERS[@]}"}
    echo "$TS $ROLE $MODEL exit=130 0s queued=$(( $(date +%s) - T0 ))s interrupted | LOOP-STATUS: INTERRUPTED — run-round was stopped while waiting for $WAITFOR; no worker started" | tee "$SUM"
    exit 130
  }
  SP=; trap on_wait_signal TERM INT HUP
  # try_lock <fd> <mode>: non-blocking LOCK_SH (shared) or LOCK_EX (exclusive) on the fd. A lock taken
  # here stays with this process after perl exits (it belongs to the open file, which the fd keeps).
  try_lock() {
    os_try_lock "$1" "$2"
  }
  # acquire <queue dir> <mode> <fd> <what>: wait in line for <queue dir>/slot (already open on <fd>).
  # The ticket goes down before the first try, so a round that arrives while others wait never
  # overtakes them, whatever the lock would allow right now. since= is microseconds (Time::HiRes).
  # Only the oldest live ticket tries, every 5 s; polling instead of a blocking flock lets the wait
  # notice STOP and hold, and leaves no blocked child behind when this process is killed outright.
  # Returns 1 with ABORT=stop|hold when it gives up; on success writes the holder record.
  ABORT=""
  acquire() {
    local q=$1 m=$2 fd=$3 said="" since
    WAITFOR=$4; TICKET=$q/waiting/$$; since=$(perl -MTime::HiRes=time -e 'printf "%.6f", time')
    printf 'repo=%s\nmode=%s\npid=%s\nsince=%s\n' "$ROOT" "$m" "$$" "$since" > "$TICKET"
    while ! { [ "$(oldest_ticket "$q")" = "$$" ] && try_lock "$fd" "$m"; }; do
      if [ -z "$said" ]; then
        if [ "$q" = "$MDIR" ]; then echo "QUEUED: waiting for the machine slot (mode=$m; $(queue_state "$q"))"; else echo "QUEUED: waiting for $WAITFOR ($(queue_state "$q"))"; fi
        local f=machine; [ "$q" = "$MDIR" ] || f=${q#"$MDIR/res/"}
        set_phase queued "$T0" mode=$QMODE res=${QRES:-none} for=$f
        said=1
      fi
      # STOP appeared (the user, or a new main session taking over): the worker would only report
      # STOPPED, so report it here and start nothing. A hold: resolve wants the gap, exit 76 like a
      # round that never started (the main session waits for the hold, then starts over).
      if [ -e "$ROOT/STOP" ]; then ABORT=stop; elif [ -f "$HOLD" ]; then ABORT=hold; fi
      [ -z "$ABORT" ] || { rm -f "$TICKET"; TICKET=""; return 1; }
      sleep 5 & SP=$!; wait "$SP"; SP=
      # removed by mistake (a transient ps failure elsewhere)? same place in line
      [ -f "$TICKET" ] || printf 'repo=%s\nmode=%s\npid=%s\nsince=%s\n' "$ROOT" "$m" "$$" "$since" > "$TICKET"
    done
    rm -f "$TICKET"; TICKET=""
    HOLDERS+=("$q/holders/$$"); printf 'repo=%s\nmode=%s\npid=%s\nsince=%s\n' "$ROOT" "$m" "$$" "$(date +%s)" > "$q/holders/$$"
  }
  # Resources first (fds 10–17, sorted names), then the machine slot (fd 9): see MDIR above.
  FD=10
  for r in ${RL[@]+"${RL[@]}"}; do
    eval "exec $FD>>\"\$MDIR/res/\$r/slot\""
    acquire "$MDIR/res/$r" exclusive "$FD" "resource $r" || break
    FD=$(( FD + 1 ))
  done
  exec 9>>"$MDIR/slot"
  [ -n "$ABORT" ] || acquire "$MDIR" "$QMODE" 9 "the machine slot"
  trap - TERM INT HUP
  QUEUED=$(( $(date +%s) - T0 ))
  if [ "$ABORT" = hold ]; then
    echo "HOLD: $(head -c 200 "$HOLD" | tr '\n' ' ') — not starting a round (waited ${QUEUED}s for $WAITFOR)" >&2
    rm -f "$RUNLOCK" "$PHASE" ${HOLDERS[@]+"${HOLDERS[@]}"}; exit 76
  elif [ "$ABORT" = stop ]; then
    BY=$(sed -nE 's/.*(^|[[:space:]])by=([A-Za-z]+).*/\2/p' "$ROOT/STOP" 2>/dev/null | head -1); [ -n "$BY" ] || BY=user
    D=no; [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ] && D=yes
    echo "$TS $ROLE $MODEL exit=0 0s queued=${QUEUED}s turns=0 cost=\$0 is_error=false denials=0 subagents=[none] dirty=$D killed=[] | LOOP-STATUS: STOPPED — STOP (by=$BY) appeared while waiting for $WAITFOR; worker not started" | tee "$SUM"
    rm -f "$RUNLOCK" "$PHASE" ${HOLDERS[@]+"${HOLDERS[@]}"}; exit 0
  fi
  drop_dead_records   # records of runners that died without cleaning up (kill -9)
  # The slot may have been won between the last hold check and now: honour a hold placed meanwhile.
  if [ -f "$HOLD" ]; then
    echo "HOLD: $(head -c 200 "$HOLD" | tr '\n' ' ') — not starting a round (waited ${QUEUED}s for the machine slot${QRES:+ and $QRES})" >&2
    rm -f "$RUNLOCK" "$PHASE" ${HOLDERS[@]+"${HOLDERS[@]}"}; exit 76
  fi
fi

# --- disk and scratch (see LOOP_DISK_MIN above) ------------------------------------
# Old scratch first (it is the loop's own and may be what filled the disk), then old logs, then measure.
SCRATCH_DIR=$STATE/scratch
if [ -d "$SCRATCH_DIR" ]; then
  ls -1 "$SCRATCH_DIR" 2>/dev/null | sort -r | tail -n +$(( SCRATCH_KEEP + 1 )) | while IFS= read -r d; do
    [ -n "$d" ] && rm -rf "${SCRATCH_DIR:?}/$d"; done
fi
if [ "$LOG_DAYS" -gt 0 ]; then
  find "$LOGDIR" -type f ! -name '*.summary' -mtime +"$LOG_DAYS" -delete 2>/dev/null
  [ -d "$STATE/review" ] && find "$STATE/review" -type f -mtime +"$LOG_DAYS" -delete 2>/dev/null
fi
DISK=$(disk_view)
case "$DISK" in low:*)
  DV=${DISK#low:}; echo "DISK: only ${DV%%<*} free on the repo's disk, LOOP_DISK_MIN is ${DV#*<} — not starting a round" >&2
  rm -f "$RUNLOCK" "$PHASE" ${HOLDERS[@]+"${HOLDERS[@]}"}; exit 78 ;;
esac
SCRATCH=$SCRATCH_DIR/$TS-$ROLE
mkdir -p "$SCRATCH" || { echo "cannot create $SCRATCH" >&2; rm -f "$RUNLOCK" "$PHASE" ${HOLDERS[@]+"${HOLDERS[@]}"}; exit 2; }
scratch_done() {  # remove this round's scratch when the round ended normally (or left it empty)
  case "${1:-}" in "LOOP-STATUS: CONTINUE"*) rm -rf "$SCRATCH" ;; *) rmdir "$SCRATCH" 2>/dev/null ;; esac; return 0
}

# --- launch the worker in its own process group --------------------------------
START=$(date +%s)
ROUND_BASE=$(git rev-parse --verify -q HEAD 2>/dev/null || true)
# The adapter fixes the worker's session id in advance where the agent allows it (its transcript is the
# stall check's progress signal) and sets the worker's own environment (background tasks, command cap).
agent_prepare; SID=${AGENT_SID:-}
# The PLAN item this round is about (what an implement round will do; the summary's item=, which
# next.pl uses to tell a second stall on the same item from a first).
ITEM=-; if [ "$ROLE" = implement ]; then ITEM=$(plan_next | cut -d'|' -f1); [ -n "$ITEM" ] || ITEM=none; fi
[ "$ROLE" = accept ] && ITEM=$MILESTONE
[ -n "${PERIODIC_RUN:-}" ] && ITEM="periodic:$(periodic_tier)"
# The shell the worker's command tool runs in is the user's (agent_shell), and the worker cannot tell:
# it writes bash habits (web-games PERF-37: `for p in $SRV` under zsh kept two pids as one word, `kill`
# failed, the cleanup `wait` hung for 30 min). Say which one it is.
WSHELL=$(agent_shell)
case "$WSHELL" in
  zsh) SHELL_LINE="BASH-SHELL: zsh — Bash 工具跑在 zsh：沒加引號的 \$變數不會照空白拆成多個字（\`for p in \$PIDS\` 只跑一次）、glob 沒有符合會直接報錯；起停服務、watcher 照「背景程序與腳本」寫成 #!/bin/bash 腳本檔。" ;;
  bash) SHELL_LINE="BASH-SHELL: bash" ;;
  *) WSHELL=unknown; SHELL_LINE="BASH-SHELL: unknown (SHELL=${SHELL:-unset}) — 先跑 \`$(os_shell_probe)\` 看是哪一種；起停服務、watcher 照「背景程序與腳本」寫成 #!/bin/bash 腳本檔。" ;;
esac
# The agent's note (agents/<name>.md: how subagents, the command tool and context work on this agent)
# follows the role prompt, which only uses neutral words.
PROMPT_TEXT="$(cat "$PROMPT")"
[ -f "$LOOP_HOME/agents/$AGENT.md" ] && PROMPT_TEXT="$PROMPT_TEXT

$(cat "$LOOP_HOME/agents/$AGENT.md")"
PROMPT_TEXT="$PROMPT_TEXT

$SHELL_LINE"
[ -n "$STALLED_TAIL" ] && PROMPT_TEXT="$PROMPT_TEXT

STALLED-CASE: $STALLED_TAIL"
[ "$ROLE" = accept ] && PROMPT_TEXT="$PROMPT_TEXT

ACCEPT-MILESTONE: $MILESTONE"
[ -n "${PERIODIC_RUN:-}" ] && PROMPT_TEXT="$PROMPT_TEXT

PERIODIC-GATE: $LOOP_GATE_PERIODIC"
rm -f "$BEAT"
# fd 9 (the slot) and 10–17 (resources) are closed for the worker: a leftover child must not carry a
# lock after this process is gone. LOOP_MACHINE_SLOT and LOOP_MACHINE_RES tell the repo's harness
# what the slot guarantees this round and which resources it holds;
# LOOP_RUNNER is this script, for the worker's `gates` calls; LOOP_WAIT_BEAT is the wait heartbeat;
# LOOP_SCRATCH is this round's scratch directory; LOOP_ROUND_BASE is HEAD when the round started, so the
# repo's checks (instruction file 「完成條件」) can tell what this round changed: `git diff --name-only $LOOP_ROUND_BASE`;
# LOOP_SESSION_ID is the worker's own session id (what it writes into STOP), LOOP_AGENT its agent.
# LOOP_PERIODIC_GATE is the PERIODIC-GATE spec in a --periodic round and empty otherwise, so the repo's
# start script lets that round start with no PLAN TODO (the user asked for it; init.md, start script).
[ -n "$SOFT_S" ] || SOFT_S=$(( ROUND_SOFT * 60 )); [ -n "$CAP_S" ] || CAP_S=$(( ROUND_MAX * 60 ))
export LOOP_PROFILE=$PROFILE LOOP_WORKER_CTX=$WORKER_CTX LOOP_ROUND_START=$START LOOP_ROUND_BASE=$ROUND_BASE LOOP_ROUND_SOFT=$(( SOFT_S / 60 )) LOOP_WAIT_BEAT=$BEAT LOOP_SCRATCH=$SCRATCH LOOP_MACHINE_SLOT=$QMODE LOOP_MACHINE_RES=$QRES LOOP_RUNNER=$LOOP_HOME/run-round.sh LOOP_SESSION_ID=$SID LOOP_AGENT=$AGENT LOOP_PERIODIC_GATE=${PERIODIC_RUN:+$LOOP_GATE_PERIODIC}
agent_exec "$PROMPT_TEXT" > "$OUT" 2> "$ERR" < /dev/null 9>&- 10>&- 11>&- 12>&- 13>&- 14>&- 15>&- 16>&- 17>&- &
PID=$!
set_phase running "$START" mode=$QMODE res=${QRES:-none} item=$ITEM queued=${QUEUED}s
echo "round started: role=$ROLE agent=$AGENT model=$MODEL effort=$EFFORT pid=$PID item=$ITEM stall=${STALL}s wait-max=${WAIT_MAX}s soft=${SOFT_S}s cap=${CAP_S}s budget=\$$BUDGET bgtasks=$BGTASKS bash-max=${AGENT_BASH_MAX:-$BASH_MAX}s slot=$QMODE queued=${QUEUED}s res=${QRES:-none} shell=$WSHELL session=${SID:-unknown} worker-ctx=$WORKER_CTX profile=$PROFILE log=$OUT"
# If this script is stopped (TaskStop, Ctrl-C, kill), take the worker group down with it.
# The stopper (TaskStop) may SIGKILL this script moments after the TERM, so do the
# cheap, important things first: free the locks and write the summary; sweep last.
on_signal() {
  trap - TERM INT HUP
  os_signal_group TERM "$PID"
  rm -f "$ROOT/.loop.lock" "$RUNLOCK" "$PHASE" "$LEDGER" "$LEDGER.tmp" "$BEAT" ${HOLDERS[@]+"${HOLDERS[@]}"}
  echo "$TS $ROLE $MODEL exit=130 $(( $(date +%s) - START ))s queued=${QUEUED}s interrupted | LOOP-STATUS: INTERRUPTED — run-round was stopped by a signal; worker group $PID killed" | tee "$SUM"
  scratch_done "LOOP-STATUS: INTERRUPTED"
  os_signal_group KILL "$PID"
  sweep
  exit 130
}
trap on_signal TERM INT HUP

# progress: "<newest transcript write> <CPU seconds used by the worker's descendants so far>". The
# worker's own CPU is left out on purpose: an idle or wedged agent process still ticks; its children
# (commands, gates, builds) only use CPU when real work runs. Transcript writes (agent_activity) cover
# the model's own turns and its subagents.
# The CPU figure is a ledger, not a snapshot: a process's CPU vanishes from the process table when it
# exits, and a gate that runs every test in its own short-lived process (nextest) under idle parents
# (cargo, python) never shows 1 s of growth between two snapshots however hard it works (cloudtick: ten
# 170 s test runs killed as stalled). So every 2 s the loop samples the descendants and adds what each
# pid gained since it was last seen (all of it for a new pid); CPU already counted is never lost.
# A child is counted up to the last sample it was alive in, so one that lives well under 2 s is only
# partly counted (a gate of 1 s CPU-bound children still shows ~6 s per 30 s, well over the 1 s bar).
# Children reparented away from the worker (orphans) are not followed.
progress() {  # `progress sample` only updates the ledger; plain `progress` also prints the line
  local total
  total=$(os_proc_cpu | perl -e '
    my ($root, $ledger) = @ARGV; my (%kids, %cpu, %prev);
    while (<STDIN>) { my ($p, $pp, $s) = split " "; next unless defined $s; push @{ $kids{$pp} }, $p; $cpu{$p} = $s }
    my $total = 0;
    if (open my $in, "<", $ledger) { $total = <$in> + 0; while (<$in>) { my ($p, $c) = split " "; $prev{$p} = $c } }
    my %now; my @q = @{ $kids{$root} // [] };
    while (@q) { my $p = shift @q; $now{$p} = $cpu{$p} // 0; push @q, @{ $kids{$p} // [] } }
    for my $p (keys %now) {   # less than last time = the pid was reused by a new process
      my $gain = $now{$p} - ($prev{$p} // 0); $total += $gain >= 0 ? $gain : $now{$p};
    }
    if (open my $out, ">", "$ledger.tmp") {
      printf $out "%.2f\n", $total; printf $out "%s %.2f\n", $_, $now{$_} for keys %now;
      close $out; rename "$ledger.tmp", $ledger;
    }
    printf "%.2f", $total;' "$PID" "$LEDGER")
  [ "${1:-}" = sample ] && return 0
  echo "$(agent_activity) ${total:-0}"
}
# What the machine looked like at a kill, for the tail file: the worker's process tree (pid, elapsed,
# CPU, command) and the load averages.
proc_tree() {
  os_proc_list | perl -e '
    my $root = shift; my (%kids, %line);
    while (<STDIN>) { my ($p, $pp, $e, $t, $c) = /^\s*(\d+)\s+(\d+)\s+(\S+)\s+(\S+)\s+(.*)$/ or next; push @{ $kids{$pp} }, $p; $line{$p} = "$p elapsed=$e cpu=$t " . substr($c, 0, 160) }
    my @q = ([$root, 0]); my $n = 0;
    while (@q && $n < 25) { my ($p, $d) = @{ shift @q }; next unless $line{$p}; print "  ", "  " x $d, $line{$p}, "\n"; $n++; unshift @q, map { [$_, $d + 1] } @{ $kids{$p} // [] } }' "$1"
}
rm -f "$LEDGER"
# LAST_MOVE: last progress of any kind (a fresh wait beat included); LAST_REAL: last transcript write or CPU.
STALLED=0; WHY=""; LAST_MOVE=$START; LAST_REAL=$START; LAST_M=0; LAST_CPU=0; LAST_B=0; N=0
while os_alive "$PID"; do
  N=$(( N + 1 ))
  if [ $(( N % 15 )) -eq 0 ]; then   # every ~30 s
    read -r M CPU <<< "$(progress)"
    NOW=$(date +%s)
    B=0; [ -f "$BEAT" ] && B=$(os_mtime "$BEAT")
    if [ "${M:-0}" -gt "$LAST_M" ] || perl -e 'exit !($ARGV[0] - $ARGV[1] >= 1)' "${CPU:-0}" "$LAST_CPU"; then
      LAST_MOVE=$NOW; LAST_REAL=$NOW
    elif [ "$B" -gt "$LAST_B" ]; then
      LAST_MOVE=$NOW
    fi
    LAST_M=${M:-0}; LAST_CPU=${CPU:-0}; LAST_B=$B
    if [ $(( NOW - LAST_MOVE )) -ge "$STALL" ]; then WHY="no progress for ${STALL}s"
    elif [ $(( NOW - LAST_REAL )) -ge "$WAIT_MAX" ]; then WHY="no progress for ${WAIT_MAX}s, only wait heartbeats (LOOP_WAIT_MAX)"
    elif [ "$CAP_S" -gt 0 ] && [ $(( NOW - START )) -ge "$CAP_S" ]; then WHY="over the round cap LOOP_ROUND_MAX ($(( CAP_S / 60 ))min)"
    fi
    if [ -n "$WHY" ]; then
      case "$WHY" in over*) echo "STALLED: $WHY: killing process group $PID" >&2 ;;
        *) echo "STALLED: $WHY (no transcript write, no CPU in the worker's descendants): killing process group $PID" >&2 ;; esac
      KILL_AT=$NOW; KILL_SINCE=$(( NOW - LAST_REAL )); KILL_LOAD=$(os_loadavg); KILL_TREE=$(proc_tree "$PID")
      KILL_MACHINE="slot=$QMODE"; case "$QMODE" in exclusive|shared) KILL_MACHINE="$KILL_MACHINE $(queue_state "$MDIR")" ;; esac
      KILL_BEAT=none; [ "$B" -gt 0 ] && KILL_BEAT="$(( NOW - B ))s ago: $(head -c 200 "$BEAT" 2>/dev/null | tr '\n' ' ')"
      os_signal_group TERM "$PID"; sleep 5; os_signal_group KILL "$PID"
      STALLED=1; break
    fi
  else
    progress sample
  fi
  sleep 2
done
wait "$PID" 2>/dev/null; EXIT=$?
os_signal_group KILL "$PID"   # anything left in the group
ELAPSED=$(( $(date +%s) - START ))

# --- cleanup --------------------------------------------------------------------
sweep
LOCK_NOTE=""
if [ -f "$ROOT/.loop.lock" ]; then LOCK_NOTE=" lock=removed($(head -c 120 "$ROOT/.loop.lock" | tr '\n' ' '))"; rm -f "$ROOT/.loop.lock"; fi
rm -f "$RUNLOCK" "$PHASE" "$LEDGER" "$LEDGER.tmp" "$BEAT" ${HOLDERS[@]+"${HOLDERS[@]}"}

# --- tail file: where a stalled worker was ---------------------------------------
# The killed worker printed no result, so the summary alone said only STALLED (web-games UI-2c: the
# answer was in the transcript). agent_tool_tail reads the worker's last tool calls, main and
# subagents: when each started, what it ran, whether it returned. Its first line is "LAST <one-line
# description>" for the summary.
TAIL=""
if [ "$STALLED" = 1 ]; then
  TAIL=$LOGDIR/$TS-$ROLE.tail.txt
  TT=$(agent_tool_tail "$KILL_AT"); LAST=$(sed -n '1s/^LAST //p' <<< "$TT")
  {
    echo "stalled: $WHY; killed after $(( KILL_AT - START ))s; last transcript write or CPU ${KILL_SINCE}s before the kill"
    echo "item: $ITEM"
    echo "load (1m 5m 15m) at the kill: ${KILL_LOAD:-?}"
    echo "machine at the kill: $KILL_MACHINE${QRES:+ res=$QRES}"
    echo "wait heartbeat (LOOP_WAIT_BEAT): $KILL_BEAT"
    echo "last tool call: $LAST"
    echo "tool calls (oldest first, main transcript and subagents; time is when the call started):"
    sed '1d' <<< "$TT"
    echo "worker processes at the kill (pid, elapsed, CPU, command):"
    echo "${KILL_TREE:-  (none)}"
    echo "git status --porcelain after the kill:"
    git -C "$ROOT" status --porcelain 2>/dev/null | sed 's/^/  /'
  } > "$TAIL"
fi

# --- summary --------------------------------------------------------------------
if [ "$STALLED" = 1 ]; then
  STATUS="LOOP-STATUS: STALLED ($WHY; killed after ${ELAPSED}s; last: ${LAST:-?}; load=${KILL_LOAD%% *}; tail=${TAIL#"$ROOT"/})"
  IS_ERR=true; DENIALS=0; COST=0; TURNS=0; SUBAGENTS=none; AUTH="?"
elif PARSED=$(agent_result "$OUT"); then
  IFS=$'\t' read -r IS_ERR DENIALS COST TURNS SUBAGENTS AUTH STATUS <<< "$PARSED"
else
  # a worker that wrote nothing at all is most often a full disk: say how much was free at the end
  STATUS="LOOP-STATUS: ERROR (no JSON; exit=$EXIT; stderr: $(head -c 200 "$ERR" | tr '\n' ' '); disk=$(disk_view))"
  IS_ERR=true; DENIALS=0; COST=0; TURNS=0; SUBAGENTS=none; AUTH="?"
fi
# dirty=yes|no: the worker left uncommitted changes (a half-done slice nobody recorded, or the
# protocol's own stop record alongside its leftovers; the main loop tells them apart via check's open=).
DIRTY=no; [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ] && DIRTY=yes
SUMMARY="$TS $ROLE $MODEL exit=$EXIT ${ELAPSED}s queued=${QUEUED}s slot=$QMODE res=${QRES:-none} turns=$TURNS cost=\$$COST auth=${AUTH:-?} is_error=$IS_ERR denials=$DENIALS subagents=[$SUBAGENTS] dirty=$DIRTY item=$ITEM killed=[${KILLED# }]$LOCK_NOTE | $STATUS"
echo "$SUMMARY" | tee "$SUM"
scratch_done "$STATUS"
[ "$STALLED" = 1 ] && exit 124
exit 0
