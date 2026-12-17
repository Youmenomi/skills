# agents/claude.sh — agent adapter for Claude Code (`claude -p` workers), sourced by run-round.sh.
# The contract (what each function gets and prints) is in RUNNER.md 「agent 轉接」; agents/claude.md is
# the note appended to every worker prompt, agents/claude-ctx.sh measures a Claude Code session's context.
# Inputs from the runner: MODEL EFFORT BUDGET BGTASKS BASH_MAX ROOT; os_* from the OS adapter.

AGENT_NAME=claude
AGENT_BIN=${CLAUDE_BIN:-$HOME/.local/bin/claude}
AGENT_CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
AGENT_SID=""

agent_bin() { [ -x "$AGENT_BIN" ] && echo "$AGENT_BIN"; }   # the CLI, or nothing (exit 1) when missing
# Command-line fragments sweep never kills (the desktop app, the CLI and its helpers).
agent_protected() { printf '%s\n' Claude.app "Claude Helper" claude-code/ "$AGENT_BIN"; }
# The shell the worker's Bash tool runs in (Claude Code: CLAUDE_CODE_SHELL, else $SHELL), basename.
agent_shell() { local s=${CLAUDE_CODE_SHELL:-${SHELL:-}}; echo "${s##*/}"; }

# agent_prepare: right before the launch. Sets AGENT_SID (the worker's session id, known in advance so
# its transcript can be watched) and AGENT_BASH_MAX (seconds one foreground command may take).
# Workers get no background tasks unless LOOP_BACKGROUND_TASKS=1: a `claude -p` worker that backgrounds a
# subagent or a command and ends its turn loses it, since the process exits with the turn. Without them a
# gate must finish inside one foreground Bash call, so that cap is raised to LOOP_BASH_MAX and the default
# a call gets when it names no timeout to 10 minutes.
agent_prepare() {
  AGENT_SID=$(os_uuid)
  [ "$BGTASKS" = on ] || export CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1
  export BASH_MAX_TIMEOUT_MS=${BASH_MAX_TIMEOUT_MS:-$(( BASH_MAX * 1000 ))} BASH_DEFAULT_TIMEOUT_MS=${BASH_DEFAULT_TIMEOUT_MS:-600000}
  AGENT_BASH_MAX=$(( BASH_MAX_TIMEOUT_MS / 1000 ))
}
# How a worker signs in (LOOP_WORKER_AUTH, the runner's WORKER_AUTH): inherit | api-key | subscription.
# A `claude` started from a desktop-app session inherits CLAUDE_CODE_ENTRYPOINT=claude-desktop, and with
# it the CLI uses the claude.ai login even when ANTHROPIC_API_KEY is set (2.1.340, measured 2026-12-14; a
# terminal has no such variable, so a test there misleads). api-key drops that variable; subscription
# drops the key variables, so a key in the shell profile is never used. Found by behaviour, not
# documented: the round's result (agent_result's auth) and check's worker-auth= report what really happened.
# agent_auth_unset <mode>: the variable names the worker's environment loses in that mode.
agent_auth_unset() {
  case "$1" in api-key) echo CLAUDE_CODE_ENTRYPOINT ;; subscription) echo ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ;; esac
}
# agent_auth <mode>: how a worker started in that mode would sign in, without a request:
# api-key | subscription | missing-key (api-key mode and no ANTHROPIC_API_KEY) | ? | <the CLI's own word>.
agent_auth() {
  local u=() v
  [ "$1" = api-key ] && [ -z "${ANTHROPIC_API_KEY:-}" ] && { echo missing-key; return; }
  [ -x "$AGENT_BIN" ] || { echo "?"; return; }
  for v in $(agent_auth_unset "$1"); do u+=(-u "$v"); done
  env ${u[@]+"${u[@]}"} "$AGENT_BIN" auth status 2>/dev/null | perl -MJSON::PP -0777 -ne '
    my $j = eval { JSON::PP->new->decode($_) }; my $m = ref $j eq "HASH" ? $j->{authMethod} // "" : "";
    print $m eq "api_key" ? "api-key" : $m eq "claude.ai" ? "subscription" : $m =~ /^\S+$/ ? $m : "?"' || echo "?"
}
# agent_exec <prompt>: replace this background shell with the worker, in its own process group. The
# runner redirects stdout (the result JSON), stderr and stdin, and closes its lock fds.
agent_exec() {
  local u=() v
  for v in $(agent_auth_unset "${WORKER_AUTH:-inherit}"); do u+=(-u "$v"); done
  os_group_exec env ${u[@]+"${u[@]}"} "$AGENT_BIN" -p "$1" ${AGENT_SID:+--session-id "$AGENT_SID"} \
    --permission-mode auto --permission-prompts none \
    --model "$MODEL" --effort "$EFFORT" --max-budget-usd "$BUDGET" --output-format json
}

# The worker's transcripts: the main one and its subagents' (they run in-process and write under
# <session>/subagents/). Printed one per line.
agent_transcripts() {
  [ -n "$AGENT_SID" ] || return 0
  perl -MFile::Glob=:bsd_glob -e '
    my ($cfg, $sid) = @ARGV; my @todo = (glob("$cfg/projects/*/$sid.jsonl"), glob("$cfg/projects/*/$sid"));
    while (@todo) { my $f = shift @todo;
      if (-d $f) { opendir my $dh, $f or next; push @todo, map { "$f/$_" } grep { !/^\.\.?$/ } readdir $dh } elsif ($f =~ /\.jsonl$/) { print "$f\n" } }' "$AGENT_CFG" "$AGENT_SID"
}
# agent_activity: epoch of the worker's newest transcript write (0 when none): the model's own progress.
agent_activity() {
  local m=0 t f
  while IFS= read -r f; do t=$(os_mtime "$f"); [ "$t" -gt "$m" ] && m=$t; done < <(agent_transcripts)
  echo "$m"
}
# agent_tool_tail <kill epoch>: the worker's last tool calls, main transcript and subagents. First line
# "LAST <one-line description>", then up to 10 lines "  <ts> [<source>] <tool>: <what> — <state>".
agent_tool_tail() {
  agent_transcripts | perl -MJSON::PP -MTime::Local=timegm -e '
    my ($sid, $killat) = @ARGV; my (@uses, %done); my @files = map { chomp; $_ } <STDIN>;
    for my $f (@files) {
      (my $src = $f) =~ s{.*/}{}; $src =~ s/\.jsonl$//; $src = "main" if $src eq $sid;
      open my $in, "<", $f or next;
      while (<$in>) {
        my $j = eval { decode_json($_) } or next; my $c = ref $j->{message} eq "HASH" ? $j->{message}{content} : undef;
        next unless ref $c eq "ARRAY";
        for my $b (@$c) {
          next unless ref $b eq "HASH";
          if (($b->{type} // "") eq "tool_use") {
            my $i = ref $b->{input} eq "HASH" ? $b->{input} : {};
            my ($what) = grep { defined && !ref && length } @$i{qw(command file_path pattern description prompt url)};
            $what //= ""; $what =~ s/\s+/ /g; $what = substr($what, 0, 200);
            push @uses, { ts => $j->{timestamp} // "", id => $b->{id} // "", name => $b->{name} // "?", what => $what, src => $src };
          } elsif (($b->{type} // "") eq "tool_result") { $done{ $b->{tool_use_id} // "" } = $j->{timestamp} // "" }
        }
      }
    }
    sub epoch { my ($y, $mo, $d, $h, $mi, $s) = (shift // "") =~ /^(\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)/ or return; timegm($s, $mi, $h, $d, $mo - 1, $y) }
    # A result written at or after the kill is the kill itself (Claude Code records the killed call
    # as a result, exit 137), not the call returning: web-games PERF-37 hung for 30 min in a cleanup
    # `wait` and the tail said "returned".
    for my $id (keys %done) { my $t = epoch($done{$id}); delete $done{$id} if defined $t && $t >= $killat }
    @uses = sort { $a->{ts} cmp $b->{ts} } @uses;
    unless (@uses) { print "LAST no tool call in the transcript", (@files ? "" : " (no transcript found)"), "\n"; exit }
    my ($last) = grep { !exists $done{ $_->{id} } } reverse @uses; $last //= $uses[-1];
    my $st = sub { my $u = shift; my $t = epoch($u->{ts}); exists $done{ $u->{id} } ? "returned" : "no result, running " . (defined $t ? $killat - $t : "?") . "s at the kill" };
    (my $short = $last->{what}) =~ s/^(.{100}).+/$1…/;
    print "LAST $last->{name} \"$short\" (" . $st->($last) . ($last->{src} eq "main" ? "" : ", in $last->{src}") . ")\n";
    my @show = @uses > 10 ? @uses[-10 .. -1] : @uses;
    print "  $_->{ts} [$_->{src}] $_->{name}: $_->{what} — " . $st->($_) . "\n" for @show;' "${AGENT_SID:-none}" "$1"
}
# agent_result <stdout file>: the worker's result as one tab-separated line
# "<is_error true|false> <denials> <cost USD> <turns> <subagents> <auth> <LOOP-STATUS line>"; exit 1 when the
# file holds no result at all. subagents is "spawned:N bg:N killed:N" or "none". auth is how the round
# was billed: credential_expires_at holding a time = the claude.ai login; the field missing (2.1.340,
# measured 2026-12-14 in a real round) or null = the API key, but only when the worker's environment had
# a key or token (a CLI that never writes the field must not read as the key); otherwise "?".
# (the init event's apiKeySource says ANTHROPIC_API_KEY either way: useless here).
agent_result() {
  local key=0
  [ "${WORKER_AUTH:-inherit}" != subscription ] && { [ -n "${ANTHROPIC_API_KEY:-}" ] || [ -n "${ANTHROPIC_AUTH_TOKEN:-}" ]; } && key=1
  AR_KEY=$key perl -MJSON::PP -0777 -ne '
    my $j = eval { JSON::PP->new->utf8->decode($_) }; ref $j eq "HASH" or exit 1;
    binmode STDOUT, ":encoding(UTF-8)";
    my $r = $j->{result} // "";
    my ($st) = grep { /^LOOP-STATUS:/ } reverse split /\n/, $r;
    # No status line = the worker ended its turn without reporting (typically it backgrounded a
    # subagent and "waited" for a wake-up that never comes in -p mode). That is an error, not unknown.
    unless (defined $st) { (my $h = substr($r, 0, 200)) =~ tr/\n/ /; $st = "LOOP-STATUS: ERROR (no status line: the worker ended its turn without reporting; result: $h)"; }
    my $s = $j->{subagent_stats}; my $sa = "none";   # killed = all causes summed
    if (ref $s eq "HASH") {
      my $k = $s->{killed}; my $kn = ref $k eq "HASH" ? (($k->{parent} // 0) + ($k->{user} // 0) + ($k->{system} // 0)) : ($k // 0);
      $sa = sprintf "spawned:%d bg:%d killed:%d", $s->{spawned} // 0, $s->{started_in_background} // 0, $kn;
    }
    my $au = defined $j->{credential_expires_at} ? "subscription" : $ENV{AR_KEY} ? "api-key" : "?";
    printf "%s\t%d\t%.2f\t%d\t%s\t%s\t%s\n", ($j->{is_error} ? "true" : "false"),
      scalar @{ $j->{permission_denials} // [] }, $j->{total_cost_usd} // 0, $j->{num_turns} // 0, $sa, $au, $st;
  ' "$1" 2>/dev/null
}
# agent_subagents_check: check's agents= — none (no subagent files) | ok | <name>:<field>=<actual>≠<expected> …
# The subagent files' model/effort against the policy init applies: by default each subagent equals one
# of the three roles exactly — reviewer, decider = decide round; explorer and visual-qa (optional: only
# repos with screens have it; it reads only its checklist file, so it is independent of the writer by
# isolation, not by a different model) = implement round. LOOP_MODEL_<SUBAGENT>/LOOP_EFFORT_<SUBAGENT>
# (REVIEWER, DECIDER, EXPLORER, VISUAL_QA), when set, replace that half of the expectation.
agent_subagents_check() {
  ls "$ROOT"/.claude/agents/*.md >/dev/null 2>&1 || { echo none; return; }
  perl -CSD -Mutf8 -e '
    my %exp;
    for (["reviewer", "REVIEWER", "DECIDE"], ["decider", "DECIDER", "DECIDE"], ["explorer", "EXPLORER", "IMPLEMENT"], ["visual-qa", "VISUAL_QA", "IMPLEMENT"]) {
      my ($n, $k, $r) = @$_; my ($om, $oe) = ($ENV{"LOOP_MODEL_$k"}, $ENV{"LOOP_EFFORT_$k"});
      $exp{$n} = [defined $om && length $om ? $om : $ENV{"LOOP_MODEL_$r"}, defined $oe && length $oe ? $oe : $ENV{"LOOP_EFFORT_$r"}];
    }
    my @bad;
    for my $f (@ARGV) {
      (my $n = $f) =~ s{.*/}{}; $n =~ s/\.md$//; my $e = $exp{$n} or next; my ($em, $ee) = @$e;
      next unless defined $em && length $em;   # role not configured: nothing to compare
      open my $fh, "<", $f or next; local $/; my $t = <$fh>; my ($fm) = $t =~ /\A---\r?\n(.*?)\r?\n---/s; $fm //= "";
      my ($m) = $fm =~ /^model:[ \t]*"?([^"\r\n]+?)"?[ \t]*$/m; my ($ef) = $fm =~ /^effort:[ \t]*"?([^"\r\n]+?)"?[ \t]*$/m;
      push @bad, "$n:model=" . ($m // "unset") . "≠$em" unless defined $m && (lc $m eq lc $em || index(lc $em, lc $m) >= 0);
      push @bad, "$n:effort=" . ($ef // "unset") . "≠$ee" if defined $ee && length $ee && !(defined $ef && lc $ef eq lc $ee);
    }
    print @bad ? join(" ", @bad) : "ok"' "$ROOT"/.claude/agents/*.md 2>/dev/null || echo "?"
}
# agent_settings_rows <assets path>: this agent's rows of the settings table (`| 設定 | 值 | 來源 | 說明 |`):
# each subagent file's model / effort / tools, and whether the repo's allow rule for the runner is there.
agent_settings_rows() {
  SETTINGS_ROOT=$ROOT SETTINGS_ASSETS=$1 perl -CSD -Mutf8 -MJSON::PP -e '
    my $root = $ENV{SETTINGS_ROOT}; my $cell = sub { my $v = shift // ""; $v =~ s/\|/\\|/g; $v =~ s/\n/ /g; $v };
    for my $a (qw(reviewer decider explorer visual-qa)) {
      my $f = "$root/.claude/agents/$a.md";
      if (open my $h, "<", $f) { local $/; my $t = <$h>; my ($fm) = $t =~ /\A---\n(.*?)\n---/s; $fm //= "";
        my ($m) = $fm =~ /^model:\s*(\S+)/m; my ($e) = $fm =~ /^effort:\s*(\S+)/m; my ($tl) = $fm =~ /^tools:\s*(.+)$/m;
        printf "| 子代理 %s | %s / %s | .claude/agents/%s.md | 工具：%s |\n", $a, $m // "沒寫", $e // "沒寫", $a, $cell->($tl // "沒寫") }
      else { printf "| 子代理 %s | 沒有這個檔 | — | %s |\n", $a, $a eq "visual-qa" ? "只有有畫面的 repo 才建" : "實作輪會拿到通用子代理" } }
    my $asset = $ENV{SETTINGS_ASSETS} // ""; my $rule = "Bash(bash $asset/run-round.sh *)"; my $has = "沒有";
    if (open my $h, "<:raw", "$root/.claude/settings.json") { local $/; my $j = eval { JSON::PP->new->utf8->decode(<$h>) };
      my $al = ref $j eq "HASH" && ref $j->{permissions} eq "HASH" ? $j->{permissions}{allow} : undef;
      $has = "有" if ref $al eq "ARRAY" && grep { $_ eq $rule } @$al }
    printf "| 允許規則 | %s | .claude/settings.json | %s |\n", $has, $cell->($asset ? $rule : "安裝狀態沒有 assets");
  '
}
