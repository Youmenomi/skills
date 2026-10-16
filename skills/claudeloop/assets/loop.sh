#!/bin/bash
# claudeloop loop.sh — the main session's only shell helper. It starts no worker: workers are
# desktop-app sessions the main session opens with start_session. Everything here is read-only
# except `sweep`.
#
#   loop.sh check                      one line: marker, STOP, dirty, open=[new waiting halt], pending, next TODO
#   loop.sh find <title>               "<cli-session-id> <pid> <status>" of the live session titled <title>
#   loop.sh watch <title> [--stall SEC] [--tokens N] [--since EPOCH]
#                                      block until that worker is finished, stalled or over budget (see codes)
#   loop.sh status <cli-session-id> [--since EPOCH]
#                                      the worker's last LOOP-STATUS line, read from its transcript (only
#                                      messages at or after --since: a cleared session gets a new id, but a
#                                      session whose clear was refused still carries the previous round)
#   loop.sh usage <cli-session-id>     "tokens=<total> output=<n> turns=<n>" summed over its transcript
#   loop.sh sweep                      kill leftover build/test/server processes whose cwd is inside this repo
#
# watch exit codes:  0 finished: idle, no live Bash command, status line present
#                   10 ended without reporting: idle, no live Bash command, no LOOP-STATUS (2 samples)
#                  124 stalled: no transcript write and no CPU in its commands for --stall seconds
#                  125 over budget: transcript tokens > --tokens
#                    3 session not found in `claude agents --json` (archived, stopped or never started)
#                    2 usage
#
# How a worker's state is read (nothing here depends on the app's internal tools):
#   - `claude agents --json` lists every session on this machine with its title as `name`, its
#     CLI session id and its pid. The app's own ids (local_…) never appear here; the title is the join key.
#   - the worker's transcript is ~/.claude/projects/*/<cli-session-id>.jsonl (+ a same-named dir for
#     subagents). Its mtime is the progress signal; its assistant messages carry the LOOP-STATUS line
#     and the usage figures.
#   - a live Bash tool command is a descendant of the worker's pid whose command line contains
#     `shell-snapshots` (that is how Claude Code wraps every Bash call). The app reports a session idle
#     as soon as its turn ends, even while a backgrounded command still runs, so idleness alone never
#     means finished.
set -u
A=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=${CLOOP_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}
cd "$ROOT" || exit 2
CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
CLAUDE=${CLAUDE_BIN:-$HOME/.local/bin/claude}; [ -x "$CLAUDE" ] || CLAUDE=$(command -v claude || echo "$CLAUDE")
VERSION=$(cat "$A/VERSION" 2>/dev/null || echo none)
BUILD=$(cat "$A/BUILD" 2>/dev/null || echo none)
MARKER=$ROOT/.claude/claudeloop.json
STATE=$ROOT/.claudeloop
NU=$ROOT/${CLOOP_NEEDS_USER:-docs/progress/NEEDS-USER.md}
ST=$ROOT/${CLOOP_STATUS_FILE:-docs/progress/STATUS.md}
PL=$ROOT/${CLOOP_PLAN:-docs/progress/PLAN.md}

CMD=${1:-}; shift || true
usage() { sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }

# --- session lookup ---------------------------------------------------------------
agents_json() { "$CLAUDE" agents --json 2>/dev/null || echo '[]'; }
find_session() {  # $1 title → "sid pid status" or nothing
  agents_json | perl -MJSON::PP -MEncode -0777 -e '
    my ($t, $root) = map { decode("UTF-8", $_) } @ARGV; my $j = eval { decode_json(<STDIN>) } || [];
    for (@$j) { next unless ($_->{name} // "") eq $t && ($_->{cwd} // "") eq $root;
      printf "%s %s %s\n", $_->{sessionId} // "?", $_->{pid} // 0, $_->{status} // "?"; last }' "$1" "$ROOT"
}
transcript_mtime() {  # $1 sid → newest mtime among <sid>.jsonl and <sid>/ (subagents)
  perl -MFile::Glob=:bsd_glob -e '
    my ($cfg, $sid) = @ARGV; my $m = 0;
    my @todo = (glob("$cfg/projects/*/$sid.jsonl"), glob("$cfg/projects/*/$sid"));
    while (@todo) { my $f = shift @todo; my $t = (stat $f)[9] // 0; $m = $t if $t > $m;
      if (-d $f && opendir my $dh, $f) { push @todo, map { "$f/$_" } grep { !/^\.\.?$/ } readdir $dh } }
    print "$m\n"' "$CFG" "$1"
}
descendants() {  # $1 pid → "cpu_seconds live_bash_count" over all descendants
  ps -axo pid=,ppid=,time=,command= 2>/dev/null | perl -e '
    my $root = shift; my (%kids, %cpu, %cmd);
    while (<STDIN>) {
      my ($p, $pp, $t, $c) = /^\s*(\d+)\s+(\d+)\s+(\S+)\s+(.*)$/ or next;
      my $d = $t =~ s/^(\d+)-// ? $1 : 0; my $s = 0; $s = $s * 60 + $_ for split /:/, $t;
      push @{ $kids{$pp} }, $p; $cpu{$p} = $d * 86400 + $s; $cmd{$p} = $c;
    }
    my ($sum, $live, @q) = (0, 0, @{ $kids{$root} // [] });
    while (@q) { my $p = shift @q; $sum += $cpu{$p} // 0; $live++ if ($cmd{$p} // "") =~ /shell-snapshots/;
      push @q, @{ $kids{$p} // [] } }
    printf "%.2f %d\n", $sum, $live' "$1"
}
transcript_file() { ls "$CFG"/projects/*/"$1".jsonl 2>/dev/null | head -1; }

# --- subcommands --------------------------------------------------------------------
case "$CMD" in
find)
  [ -n "${1:-}" ] || usage
  r=$(find_session "$1"); [ -n "$r" ] && echo "$r" || { echo "not found: $1" >&2; exit 3; } ;;

status)
  SID=${1:?cli-session-id}; shift; SINCE=0
  while [ $# -gt 0 ]; do case "$1" in --since) SINCE=$2; shift 2;; *) usage;; esac; done
  f=$(transcript_file "$SID"); [ -n "$f" ] || { echo "no transcript for $SID" >&2; exit 3; }
  SINCE=$SINCE perl -MJSON::PP -MTime::Local -ne '
    BEGIN { binmode STDOUT, ":utf8"; $since = $ENV{SINCE} || 0 }
    my $j = eval { decode_json($_) } or next; next unless ($j->{type} // "") eq "assistant";
    if ($since > 0) { my @t = ($j->{timestamp} // "") =~ /^(\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)/ or next;
      next if timegm($t[5], $t[4], $t[3], $t[2], $t[1] - 1, $t[0]) < $since }
    my $c = $j->{message}{content}; next unless ref $c eq "ARRAY";
    for my $b (@$c) { next unless ref $b eq "HASH" && ($b->{type} // "") eq "text";
      for (split /\n/, $b->{text} // "") { $last = $_ if /^LOOP-STATUS:/ } }
    END { print "$last\n" if defined $last }' "$f" ;;

usage)
  f=$(transcript_file "${1:?cli-session-id}"); [ -n "$f" ] || { echo "tokens=0 output=0 turns=0"; exit 0; }
  perl -MJSON::PP -ne '
    my $j = eval { decode_json($_) } or next; next unless ($j->{type} // "") eq "assistant";
    my $u = $j->{message}{usage} or next; $n++;
    $t += ($u->{input_tokens} // 0) + ($u->{cache_creation_input_tokens} // 0) + ($u->{cache_read_input_tokens} // 0) + ($u->{output_tokens} // 0);
    $o += $u->{output_tokens} // 0;
    END { printf "tokens=%d output=%d turns=%d\n", $t // 0, $o // 0, $n // 0 }' "$f" ;;

watch)
  TITLE=${1:-}; shift || true; [ -n "$TITLE" ] || usage
  STALL=${CLOOP_STALL:-1800}; TOKENS=${CLOOP_TOKENS:-0}; SINCE=0
  while [ $# -gt 0 ]; do case "$1" in --stall) STALL=$2; shift 2;; --tokens) TOKENS=$2; shift 2;; --since) SINCE=$2; shift 2;; *) usage;; esac; done
  LAST_MOVE=$(date +%s); LAST_M=0; LAST_CPU=0; QUIET=0; SID=""; MISS=0
  while :; do
    r=$(find_session "$TITLE")
    if [ -z "$r" ]; then
      # a just-started session takes a moment to appear; one seen before and now gone has ended
      MISS=$(( MISS + 1 ))
      if [ -n "$SID" ] || [ "$MISS" -ge 6 ]; then echo "watch: session '$TITLE' not listed" >&2; exit 3; fi
      sleep 20; continue
    fi
    MISS=0
    read -r SID PID STATUS <<< "$r"
    M=$(transcript_mtime "$SID"); read -r CPU LIVE <<< "$(descendants "$PID")"
    NOW=$(date +%s)
    if [ "${M:-0}" -gt "$LAST_M" ] || perl -e 'exit !($ARGV[0] - $ARGV[1] >= 1)' "${CPU:-0}" "$LAST_CPU"; then LAST_MOVE=$NOW; fi
    LAST_M=${M:-0}; LAST_CPU=${CPU:-0}
    if [ "$STATUS" = idle ] && [ "${LIVE:-0}" -eq 0 ]; then
      if [ -n "$("$0" status "$SID" --since "$SINCE" 2>/dev/null)" ]; then echo "watch: finished sid=$SID"; exit 0; fi
      QUIET=$(( QUIET + 1 ))
      if [ "$QUIET" -ge 2 ]; then echo "watch: idle without LOOP-STATUS sid=$SID" >&2; exit 10; fi
    else QUIET=0; fi
    if [ "$TOKENS" -gt 0 ]; then
      T=$("$0" usage "$SID" | sed -nE 's/^tokens=([0-9]+).*/\1/p')
      if [ "${T:-0}" -gt "$TOKENS" ]; then echo "watch: over budget tokens=$T > $TOKENS sid=$SID" >&2; exit 125; fi
    fi
    if [ $(( NOW - LAST_MOVE )) -ge "$STALL" ]; then echo "watch: stalled ${STALL}s sid=$SID pid=$PID" >&2; exit 124; fi
    sleep 30
  done ;;

check)
  MV=$(sed -nE 's/.*"version" *: *"([^"]*)".*/\1/p' "$MARKER" 2>/dev/null | head -1)
  MB=$(sed -nE 's/.*"build" *: *"([^"]*)".*/\1/p' "$MARKER" 2>/dev/null | head -1); [ -n "$MB" ] || MB=none
  MK=missing; [ -f "$MARKER" ] && MK="${MV:-none}/$MB"
  IGN=yes; git -C "$ROOT" check-ignore -q .claudeloop/ 2>/dev/null || IGN=no
  S=no
  if [ -e "$ROOT/STOP" ]; then
    S=$(sed -nE 's/.*(^|[[:space:]])by=([A-Za-z]+).*/\2/p' "$ROOT/STOP" 2>/dev/null | head -1)
    case "$S" in main|worker|advise) ;; "") S=user ;; *) S=other ;; esac
  fi
  L=none; [ -f "$ROOT/.loop.lock" ] && L="$(( ( $(date +%s) - $(stat -c %Y "$ROOT/.loop.lock" 2>/dev/null || stat -f %m "$ROOT/.loop.lock") ) / 60 ))min-old"
  D=no; [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ] && D=yes
  # open=[new:N waiting:N halt:N]: OPEN items in NEEDS-USER not yet triaged / waiting / halting
  O=$(perl -CSD -Mutf8 -ne '
    if (/^#{2,4}\s+NU-\d+/) { push @i, {open => (/\bOPEN\b/ ? 1 : 0), w => ""}; next }
    if (@i && /^#{1,4}\s/) { push @i, {open => 0, w => ""}; next }
    $i[-1]{w} = /全停/ ? "halt" : "wait" if @i && /^-\s*等使用者[：:]/;
    END { my %n = (new => 0, waiting => 0, halt => 0);
          for (grep { $_->{open} } @i) { $n{ $_->{w} eq "halt" ? "halt" : $_->{w} eq "wait" ? "waiting" : "new" }++ }
          print "new:$n{new} waiting:$n{waiting} halt:$n{halt}" }' "$NU" 2>/dev/null || echo "new:? waiting:? halt:?")
  PN=$(perl -CSD -Mutf8 -ne '$f = 1, next if /^##\s+等你/; $f = 0 if /^##\s/; $n++ if $f && /^- \[/; END { print $n + 0 }' "$ST" 2>/dev/null || echo "?")
  # next=<ID>|none: first TODO whose 前置 are all DONE (BLOCKED skipped); todo=N counts every TODO
  NX=$(perl -CSD -Mutf8 -ne '
    if (/^#{2,4}\s+.*?\b([A-Z][A-Z0-9]*-\d+)\b.*\b(TODO|DONE|BLOCKED)\b/) { push @i, {id => $1, st => $2, dep => []}; next }
    push @{ $i[-1]{dep} }, ($1 =~ /([A-Z][A-Z0-9]*-\d+)/g) if @i && /^-\s*前置[：:]\s*(.*)$/;
    END { my %done = map { $_->{id} => 1 } grep { $_->{st} eq "DONE" } @i; my $todo = grep { $_->{st} eq "TODO" } @i;
          my ($n) = grep { $_->{st} eq "TODO" && !grep { !$done{$_} } @{ $_->{dep} } } @i;
          print "next=", ($n ? $n->{id} : "none"), " todo=$todo" }' "$PL" 2>/dev/null || echo "next=? todo=?")
  M="implement:${CLOOP_MODEL_IMPLEMENT:-unset}/${CLOOP_EFFORT_IMPLEMENT:-unset} advise:${CLOOP_MODEL_ADVISE:-unset}/${CLOOP_EFFORT_ADVISE:-unset} main:${CLOOP_MODEL_MAIN:-unset}/${CLOOP_EFFORT_MAIN:-unset}"
  C=missing; [ -x "$CLAUDE" ] && C=$CLAUDE
  W=none; [ -f "$STATE/state.json" ] && W=$(sed -nE 's/.*"title" *: *"([^"]*)".*/\1/p' "$STATE/state.json" | head -1); [ -n "$W" ] || W=none
  WS=none; [ "$W" != none ] && { r=$(find_session "$W"); [ -n "$r" ] && WS=$(echo "$r" | awk '{print $3}') || WS=gone; }
  # autoloop=no|pid N: autoloop's own round runner (.autoloop/round.pid) alive in this repo. The two
  # skills share the harness (STOP, .loop.lock, progress files), so neither may start while the other runs.
  AL=no; [ -f "$ROOT/.autoloop/round.pid" ] && kill -0 "$(cat "$ROOT/.autoloop/round.pid" 2>/dev/null)" 2>/dev/null && AL="pid $(cat "$ROOT/.autoloop/round.pid")"
  # recent=[product:N other:N streak:N]: slice records by mtime (ID = file name without .md).
  # product/other count the newest 5 (ID matches CLOOP_PRODUCT_IDS or not); streak = consecutive
  # non-product slices from the newest, over the newest 20. Without CLOOP_PRODUCT_IDS: the ID-prefix
  # histogram of the newest 5. [none] when there are no slice records.
  LOGD=$ROOT/${CLOOP_LOG_DIR:-docs/progress/log}
  RC=$(ls -t "$LOGD"/*.md 2>/dev/null | head -20 | perl -ne '
    chomp; s{.*/}{}; s/\.md$//; push @ids, $_;
    END { print("none"), exit unless @ids;
      my @w = @ids[0 .. ($#ids < 4 ? $#ids : 4)]; my $re = $ENV{CLOOP_PRODUCT_IDS};
      if (defined $re && length $re) {
        my $prod = grep { /$re/ } @w; my ($streak, $seen) = (0, 0);
        for (@ids) { if (/$re/) { $seen = 1 } else { $streak++ unless $seen } }
        printf "product:%d other:%d streak:%d", $prod, @w - $prod, $streak;
      } else {
        my %h; $h{ (/^([^-]+)/)[0] // "?" }++ for @w;
        print join " ", map { "$_:$h{$_}" } sort keys %h;
      } }' 2>/dev/null || echo "?")
  # agents=ok|none|<name>:<field>=<actual>≠<expected> …: .claude/agents/*.md frontmatter model/effort
  # against init's policy: each subagent equals one of the three roles exactly — reviewer, decider =
  # advisor; explorer = worker; doc-writer = main session. Reported only; run reminds once, init realigns.
  AG=none
  if ls "$ROOT"/.claude/agents/*.md >/dev/null 2>&1; then
    AG=$(perl -CSD -Mutf8 -e '
      my %exp = (reviewer => [$ENV{CLOOP_MODEL_ADVISE}, $ENV{CLOOP_EFFORT_ADVISE}], decider => [$ENV{CLOOP_MODEL_ADVISE}, $ENV{CLOOP_EFFORT_ADVISE}],
                 explorer => [$ENV{CLOOP_MODEL_IMPLEMENT}, $ENV{CLOOP_EFFORT_IMPLEMENT}], "doc-writer" => [$ENV{CLOOP_MODEL_MAIN}, $ENV{CLOOP_EFFORT_MAIN}]);
      my @bad;
      for my $f (@ARGV) {
        (my $n = $f) =~ s{.*/}{}; $n =~ s/\.md$//; my $e = $exp{$n} or next; my ($em, $ee) = @$e;
        next unless defined $em && length $em;
        open my $fh, "<", $f or next; local $/; my $t = <$fh>; my ($fm) = $t =~ /\A---\r?\n(.*?)\r?\n---/s; $fm //= "";
        my ($m) = $fm =~ /^model:[ \t]*"?([^"\r\n]+?)"?[ \t]*$/m; my ($ef) = $fm =~ /^effort:[ \t]*"?([^"\r\n]+?)"?[ \t]*$/m;
        push @bad, "$n:model=" . ($m // "unset") . "≠$em" unless defined $m && (lc $m eq lc $em || index(lc $em, lc $m) >= 0);
        push @bad, "$n:effort=" . ($ef // "unset") . "≠" . ($ee // "unset") unless defined $ef && lc $ef eq lc($ee // "");
      }
      print @bad ? join(" ", @bad) : "ok"' "$ROOT"/.claude/agents/*.md 2>/dev/null || echo "?")
  fi
  echo "check: version=$VERSION build=$BUILD marker=$MK root=$ROOT claude=$C ignored=$IGN stop=$S loop-lock=$L dirty=$D open=[$O] pending=$PN $NX recent=[$RC] worker=[$W: $WS] autoloop=$AL models=[$M] agents=[$AG]" ;;

sweep)
  SAFE=" $$ "; p=$PPID
  while [ "$p" -gt 1 ] 2>/dev/null; do SAFE="$SAFE$p "; p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' '); [ -z "$p" ] && break; done
  PATTERN=${CLOOP_SWEEP_PATTERN:-'(^|/)(vite|node|npm|npx|pnpm|yarn|tsc|esbuild|blender|cargo|rustc|playwright|chrom[a-z]*|python3?|tail|watchman)( |$)'}
  KILLED=""
  while read -r pid cwd; do
    [ -z "$pid" ] && continue
    case "$SAFE" in *" $pid "*) continue ;; esac
    cmd=$(ps -o command= -p "$pid" 2>/dev/null); [ -z "$cmd" ] && continue
    case "$cmd" in *Claude.app*|*"Claude Helper"*|*claude-code/*|*"$CLAUDE"*) continue ;; esac
    echo "$cmd" | grep -qE "$PATTERN" || continue
    kill -TERM "$pid" 2>/dev/null && KILLED="$KILLED $pid($(echo "$cmd" | cut -c1-30 | tr ' ' '_'))"
  done < <( { if [ -e /proc/self/cwd ]; then for d in /proc/[0-9]*; do [ -O "$d" ] || continue; c=$(readlink "$d/cwd" 2>/dev/null) || continue; echo "${d#/proc/} $c"; done
             else lsof -a -d cwd -u "$(id -un)" -Fpn 2>/dev/null | awk '/^p/ {pid=substr($0,2)} /^n/ {print pid, substr($0,2)}'; fi; } \
           | awk -v root="$ROOT" '{pid=$1; d=substr($0, length($1)+2); if (d==root || index(d, root "/")==1) print pid, d}')
  if [ -n "$KILLED" ]; then sleep 2; for k in $KILLED; do kill -KILL "${k%%(*}" 2>/dev/null; done; fi
  NOTE=""; [ -f "$ROOT/.loop.lock" ] && { NOTE=" lock=removed"; rm -f "$ROOT/.loop.lock"; }
  echo "sweep: killed=[${KILLED# }]$NOTE" ;;

*) usage ;;
esac
