#!/usr/bin/perl
# next.pl — what the run main session does next. Called as `run-round.sh next [--start] [--exit N]
# [--hold-timeout] [--ctx TOKENS]`, which passes its own `check` output in NEXT_CHECK and runs this from
# the repo root. --ctx is the session's context use in tokens, as the host's 〔量上下文〕 reports it;
# without it, check's ctx= (the agent's transcript, read by ctx-usage.sh).
#
# Read-only and deterministic: it reads `check`, the newest round summary (.autoloop/logs/*.summary),
# .autoloop/main.json and .autoloop/parked, and prints what to do. It writes nothing; every counter
# it wants kept comes out on the `state:` line, which the main session passes to `run-round.sh state`.
# Called twice on the same files it gives the same answer, so a repeated call is harmless.
#
# Output, one key per line (only `next:` and `then:` always appear):
#   next:    action=<reread|need-ctx|stop|close|busy|queued|wait-hold|clear-hold|parked|park|retry-later|interrupted|start>
#            [role=implement|decide round=<n> preview=<…>] reason=<…>
#   worker:  the last round's LOOP-STATUS text (after a round)
#   summary: the round's one-line summary; {一句} is for the main session to fill in (after a round)
#   notify:  new-pending <n> | streak <n> | denials <n> | periodic-due <tier> <why> | periodic-none   (non-stop notifications, `;`-separated)
#   agents:, waits:  check's agents=/waits= when not ok (--start only; run-start.md says what to tell the user)
#   title:   the session title to set (〔改標題〕)
#   parked:  the line to write into .autoloop/parked (action=park)
#   state:   key=value… to pass to `run-round.sh state`, before anything else
#   then:    what to do, in one sentence
use strict; use warnings;
use JSON::PP;
binmode STDOUT, ":encoding(UTF-8)";
use utf8;

my %opt = (start => 0, exit => undef, holdtimeout => 0, ctx => undef);
while (@ARGV) {
  my $a = shift @ARGV;
  if ($a eq "--start") { $opt{start} = 1 }
  elsif ($a eq "--hold-timeout") { $opt{holdtimeout} = 1 }
  elsif ($a eq "--exit") { $opt{exit} = shift @ARGV; die "next: --exit needs a number\n" unless defined $opt{exit} && $opt{exit} =~ /^\d+$/ }
  elsif ($a eq "--ctx") { $opt{ctx} = shift @ARGV; die "next: --ctx needs a token count or none\n" unless defined $opt{ctx} && $opt{ctx} =~ /^(\d+|none)$/ }
  else { print STDERR "usage: run-round.sh next [--start] [--exit N] [--hold-timeout] [--ctx TOKENS|none]\n"; exit 2 }
}
# --ctx none = 〔量上下文〕 was tried but could not say; fall back to check's ctx= like a CLI run
my $ctxasked = defined $opt{ctx};
$opt{ctx} = undef if $ctxasked && $opt{ctx} eq "none";

# Main-session context threshold, in tokens (LOOP_MAIN_CTX, default 300000). It is about quality (a long
# context makes rules easier to miss), not about compaction: an idle compaction is survivable (state lives
# in files, run.md says how to recover), so the loop does not stop to avoid it. A token count, not a share
# of the window: the window a host reports moves with its settings (the desktop app's auto-compact window).
my $THRESH = $ENV{LOOP_MAIN_CTX} // "";
my $badthresh = length $THRESH && $THRESH !~ /^[1-9][0-9]{3,}$/ ? $THRESH : undef;
$THRESH = 300000 if !length $THRESH || defined $badthresh;
sub kt { my $n = shift; $n >= 1000 ? int($n / 1000) . "k" : $n }   # 312345 → 312k
my $ROOT = $ENV{NEXT_ROOT} // ".";
my $STATE = "$ROOT/.autoloop";
(my $REPO = $ROOT) =~ s{.*/}{};

# --- inputs ----------------------------------------------------------------------
my $ck = $ENV{NEXT_CHECK} // "";
utf8::decode($ck);
my ($line) = $ck =~ /^(check:.*)$/m;
die "next: no check line\n" unless defined $line;
sub f { my $k = shift; return $1 if $line =~ /(?:^|\s)\Q$k\E=\[([^\]]*)\]/; return $1 if $line =~ /(?:^|\s)\Q$k\E=(\S+)/; return "" }
my %c = map { $_ => f($_) } qw(version build marker config round-running round-phase machine res stop hold hold-session parked ignored models profile
  agents waits open new-ids resolved next accept pending answered recent dirty disk ctx compacted reread caller window-tool worker-auth periodic);
my %open = (new => 0, waiting => 0, halt => 0);
$open{$1} = $2 while $c{open} =~ /(new|waiting|halt):(\d+)/g;
my $opentotal = $open{new} + $open{waiting} + $open{halt};
# worker-auth=<mode>:<actual> (LOOP_WORKER_AUTH and how a worker would sign in) or invalid(<value>)
my ($wamode, $waact) = $c{"worker-auth"} =~ /^(inherit|api-key|subscription):(\S*)$/ ? ($1, $2) : ("", "");
my %billname = ("api-key" => "金鑰", subscription => "訂閱");
# periodic=[tier:<t> due:<why> mode:<m>] | [tier:<t> ok mode:<m>] | [none] | [invalid(<v>)]: the periodic
# full check (LOOP_GATE_PERIODIC). Due-ness is recomputed by check every time, so the reminder cannot get
# lost; workers never run it on their own, only a round the user asked for (periodicNext in main.json).
my ($ptier) = $c{periodic} =~ /(?:^|\s)tier:(\S+)/;
my ($pwhy) = $c{periodic} =~ /(?:^|\s)due:(\S+)/;
my ($pmode) = $c{periodic} =~ /(?:^|\s)mode:(\S+)/;
my $pdue = defined $ptier && defined $pwhy;
sub pwhytext { my $w = $pwhy // ""; $w eq "never" ? "從沒跑過" : $w =~ /^age=(\d+)h$/ ? "上次通過 $1 小時前" : $w =~ /^slices=(\d+)$/ ? "之後已有 $1 個 commit" : $w }
# what every stop and park adds to its push and its words while the check is due
my $ptail = $pdue ? "；推播與說明尾端加一句「另有：定期完整檢查 $ptier 到期（" . pwhytext() . "），要跑就說「完整檢查」，不用就說「這次不用」」" : "";
my @newids = split ' ', $c{"new-ids"};
my $ctx = defined $opt{ctx} ? $opt{ctx} : $c{ctx} =~ /^\d+$/ ? $c{ctx} : undef;
my $pending = $c{pending} =~ /^\d+$/ ? $c{pending} : 0;
my $answered = $c{answered} =~ /^\d+$/ ? $c{answered} : 0;   # answered in resolve, waiting for a gap to be written
my $person = ($pending > 0 ? " · 👤$pending" : "") . ($answered > 0 ? " · ✍$answered" : "");
# An implement round's slot as the titles show it: [獨占] / [共用] / [獨占:手機] / [獨占:整機,手機]; ""
# when it takes none (a decision round, mode off). The mode and resources come from check: machine=/res=
# before the round (the same PLAN parse the runner uses), round-phase= (the runner's own record) during it.
sub slotlabel {
  my ($mode, $res) = @_; $res //= ""; $res = "" if $res eq "none" || $res =~ /^invalid/;
  return "" unless ($mode // "") =~ /^(exclusive|shared)$/;
  return $mode eq "exclusive" ? "[獨占]" : "[共用]" if $res eq "";
  return "[獨占:" . ($mode eq "exclusive" ? "整機," : "") . "$res]";
}
my ($nextmode) = $c{machine} =~ /mode:(\S+)/;
my $nextres = $c{res} eq "none" || $c{res} =~ /^invalid/ ? "" : join ",", map { (split " ")[0] // () } split /\s*\|\s*/, $c{res};
my $nextlabel = slotlabel($nextmode, $nextres);
# round-phase=[queued <role> mode: res: for: <N>min ahead: held:<repo>/<mode>/<age> … waiting:] or [running <role> mode: res: item: <N>min queued:<sec>s]
my ($phase, %ph) = ("");
if ($c{"round-phase"} =~ /^(queued|running)\s+(\S+)/) {
  ($phase, $ph{role}) = ($1, $2);
  $ph{$1} = $2 while $c{"round-phase"} =~ /(?:^|\s)(mode|res|for|item|ahead|queued):(\S+)/g;
  ($ph{min}) = $c{"round-phase"} =~ /\s(\d+)min(?:\s|$)/;
  ($ph{held}) = $c{"round-phase"} =~ /held:(.*?)\s+waiting:/;
}
sub waitfor {   # what a queued round waits for, for the title and the one sentence: 等 web-games 獨占 12m，前面 1 輪
  my @h = map { my ($r, $md, $a) = split m{/}; [$r, $md eq "exclusive" ? "獨占" : "共用", ($a // "") =~ s/min$/m/r] }
    grep { length && $_ ne "none" } split " ", $ph{held} // "";
  my $f = $ph{for} // "machine"; my $t;
  if ($f eq "machine") { $t = @h ? "等 " . join("、", map { "$_->[0] $_->[1] $_->[2]" } @h) : "等整機槽位" }
  else { $t = "等$f" . (@h ? "（" . join("、", map { "$_->[0] 在用 $_->[2]" } @h) . "）" : "") }
  $t .= "，前面 $ph{ahead} 輪" if ($ph{ahead} // 0) =~ /^\d+$/ && $ph{ahead} > 0;
  $t
}

my $m = {};
if (open my $fh, "<", "$STATE/main.json") { local $/; my $t = <$fh>; $m = eval { JSON::PP->new->utf8->decode($t) } // {}; $m = {} unless ref $m eq "HASH" }
my $round = $m->{round} // 0; $round = 0 unless $round =~ /^\d+$/;
my $sid = $c{caller} eq "none" ? "" : $c{caller};   # the calling session (ctx-usage.sh via check)

my @sums = sort glob("$STATE/logs/*.summary");
my $newest = @sums ? $sums[-1] : "";
(my $newestbase = $newest) =~ s{.*/}{};
my $fresh = $newest ne "" && !$opt{start} && ($m->{lastSummary} // "") ne $newestbase;
my %s;
if ($fresh && open my $fh, "<:encoding(UTF-8)", $newest) {
  my $t = <$fh> // ""; chomp $t;
  # killed=[<pid>(<cmd>)] and lock=removed(<lock text>) quote arbitrary text: split at the status line
  # itself, not at the first " | ", and keep the first occurrence of each field
  my ($head, $status) = split / \| (?=LOOP-STATUS:)/, $t, 2; $status //= "";
  my @h = split ' ', $head // "";
  %s = (ts => $h[0] // "", role => $h[1] // "", status => $status);
  $s{$1} //= $2 while ($head // "") =~ /(?:^|\s)(exit|queued|slot|res|cost|auth|denials|dirty|item)=(\S+)/g;
  ($s{elapsed}) = ($head // "") =~ /exit=\S+ (\d+s)/;
  ($s{killed}) = ($head // "") =~ /subagents=\[[^\]]*killed:(\d+)/;
  ($s{word}) = $status =~ /LOOP-STATUS:\s*([A-Z_]+)/;
  $s{word} //= "ERROR";
}

# --- output helpers --------------------------------------------------------------------
my (@state, @notify, %out);
sub st { push @state, map { "$_" } @_ }
sub title { $out{title} = shift }
sub emit {
  my ($action, $reason, %kv) = @_;
  my @parts = ("action=$action");
  push @parts, map { "$_=$kv{$_}" } grep { defined $kv{$_} } qw(role round preview);
  push @parts, "reason=$reason";
  # the summary line gets dropped when it is only mentioned in run.md: say it where the action is
  $out{then} = "先在對話裡寫出 summary: 那一整行（只把 {一句} 換成你的一句話，其他欄位照抄）；然後" . $out{then} if defined $out{summary};
  print "next: @parts\n";
  for my $k (qw(worker summary agents waits)) { print "$k: $out{$k}\n" if defined $out{$k} }
  print "notify: ", join("; ", @notify), "\n" if @notify;
  print "title: $out{title}\n" if defined $out{title};
  print "parked: $out{parked}\n" if defined $out{parked};
  print "state: @state\n" if @state;
  print "then: $out{then}\n";
  exit 0;
}
sub then { $out{then} = shift }
my $ctxover = defined $ctx && $ctx >= $THRESH;
sub ctxnote { defined $ctx ? "上下文 " . kt($ctx) : "" }

sub stop {   # notify-and-stop, no parked marker (the cases a single decision does not fix); $mark ✓ for a normal finish
  my ($why, $mark) = @_;
  title(($mark // "⚠") . " loop $REPO · $why");
  then("通知並停：〔設未讀〕、〔推播〕一則（使用者剛說過話也照發，不自己判斷使用者在不在）、在對話裡說明原因（$why）與使用者該做什麼$ptail，結束 turn；不放停靠標記。使用者說「繼續」時再跑 next。");
  emit("stop", $why);
}
sub park {   # stop and wait for a decision: parked marker + background wait
  my ($why) = @_;
  $why .= " / " . ctxnote() if $ctxover && $why !~ /上下文/;
  st("ctxNotified=true") if $ctxover;
  my $at = do { my @t = gmtime; sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ", $t[5] + 1900, $t[4] + 1, @t[3, 2, 1, 0] };
  my %p = (by => "run", session => $sid, at => $at, reason => $why);
  $p{app} = $m->{appSessionId} if ($m->{appSessionId} // "") =~ /^local_/;   # the desktop app id resolve messages
  $out{parked} = JSON::PP->new->canonical->encode(\%p);
  title("⏸ loop $REPO · 等你：$why");
  then("停下等使用者：把 parked: 那行寫進 .autoloop/parked；〔推播〕一則、〔設未讀〕（使用者剛說過話也照做，不自己判斷使用者在不在）；在對話裡列出要使用者決定的項目（全停的項目、理由、supervisor 建議）與其他等使用者的項目$ptail；背景執行 bash \$RR wait-parked，結束 turn。");
  emit("park", $why);
}

# --- the order of checks --------------------------------------------------------------
if (defined $opt{exit} && $opt{exit} == 2) { stop("run-round 用法或檔案錯誤（結束碼 2）") }
if ($c{reread} eq "yes") {
  then("先照 run.md「上下文被壓縮之後」做（Read run.md、重新載入工具、從 main.json 恢復、state compacted=$c{compacted}），再跑一次 next。");
  emit("reread", "上下文被壓縮過（compacted=$c{compacted}）");
}
# Where the host knows the real window only through its own tool (check's window-tool=yes, e.g. the
# desktop app's 〔量上下文〕), a call without --ctx is a forgotten step (case 81: every next after a
# compaction dropped it), so refuse rather than skip the threshold silently.
if (!$ctxasked && $c{"window-tool"} eq "yes") {
  my @args = grep { defined } ($opt{start} ? "--start" : undef, defined $opt{exit} ? "--exit $opt{exit}" : undef,
    $opt{holdtimeout} ? "--hold-timeout" : undef);
  then("先〔量上下文〕，再跑 bash \$RR next " . join(" ", @args, "--ctx <n>") . "（量不到就帶 --ctx none）；這次的輸出不算，什麼都不做。");
  emit("need-ctx", "這個 host 跑 next 要帶 --ctx");
}
if (defined $opt{exit} && $opt{exit} == 79) { stop("工作者的登入方式和 LOOP_WORKER_AUTH 不符，沒開輪（check 的 worker-auth=$c{'worker-auth'}）") }
if (defined $badthresh) { stop("LOOP_MAIN_CTX 要是 token 數（1000 以上），現在是 $badthresh") }
if ($c{config} eq "missing") { stop("沒有 .autoloop.json，請先跑 /autoloop init") }
if ($c{marker} eq "missing") { stop("這台機器還沒在這個 repo 跑過 init（沒有 .autoloop/install.json），請先跑 /autoloop init") }
if ($c{marker} ne "$c{version}/$c{build}") {
  title("⚠ loop $REPO · skill 已更新，請重跑 init");
  then("通知並停：〔設未讀〕、〔推播〕一則；告訴使用者 repo 是 $c{marker}、skill 是 $c{version}/$c{build}，請重跑 /autoloop init 後開新的 run session（本 session 載的是舊協定，不再開輪）；結束 turn。");
  emit("stop", "skill 已更新");
}
if ($c{ignored} eq "no" || $c{models} =~ /unset/) { stop("設定不完整（ignored=$c{ignored} models=[$c{models}]），請先跑 /autoloop init") }
if (($c{profile} // "strict") =~ /^invalid/) { stop("LOOP_PROFILE 的值不對（$c{profile}），要是 strict 或 explore：請重跑 /autoloop init") }
# Another main session took over (run-start.md 接手 writes its own sessionId through next --start):
# this one starts nothing and touches no file, so the new session's main.json and parked stay intact.
if (!$opt{start} && $sid ne "" && ($m->{sessionId} // "") ne "" && $m->{sessionId} ne $sid) {
  title("■ loop $REPO · 已交給另一個主 session");
  then("另一個主 session（$m->{sessionId}）已接手：不開輪、不寫 state、不刪任何檔案、不〔推播〕；在對話裡說一句「loop 已由另一個主 session 接手，本 session 不再開輪；如果其實沒有別的主 session（例如這個 session 的 id 換了），在這裡重新執行 /autoloop run 就會接回」，結束 turn。");
  emit("stop", "已由另一個主 session 接手");
}
if ($c{"round-running"} ne "no" || (defined $opt{exit} && $opt{exit} == 75)) {
  # An implement round still in the machine queue: the sidebar says what it waits for, and a background
  # wait-queue wakes the main session when the worker starts, so the title can turn to 進行中.
  if ($phase eq "queued") {
    my $lab = slotlabel($ph{mode}, $ph{res}); my $w = waitfor();
    my $tag = $lab ne "" ? " $lab" : "";
    title("🚦 loop $REPO · 第${round}輪 實作" . ($c{next} ne "none" ? " $c{next}" : "") . "$tag 排隊：$w$person");
    then("輪次還在排隊：背景執行 bash \$RR wait-queue（背景已經有一個 wait-queue 在跑就不要再開），結束 turn，說一句「第 $round 輪（實作$tag）排隊中：$w」。wait-queue 結束碼 0 → 再跑 next；結束碼 3 → 什麼都不做（輪次結束時會叫醒你）。");
    emit("queued", "輪次在排隊（已 " . ($ph{min} // "?") . " 分）");
  }
  if ($phase eq "running" && $ph{role} eq "implement") {
    my $lab = slotlabel($ph{mode}, $ph{res});
    my ($qs) = ($ph{queued} // "") =~ /^(\d+)s$/; my $qm = int((($qs // 0) + 59) / 60);
    title("▶ loop $REPO · 第${round}輪 實作" . (($ph{item} // "none") !~ /^(none|-)$/ ? " $ph{item}" : "") . ($lab ne "" ? " $lab" : "") . " 進行中$person");
    then("輪次進行中（已 " . ($ph{min} // "?") . " 分）：照 title: 改標題，不做別的，結束 turn；它結束時你會被叫醒。是 wait-queue 叫醒你的，說一句「第 $round 輪開始執行（排了 $qm 分）」。");
    emit("busy", "輪次進行中");
  }
  then("已經有輪次在跑（round-running=$c{'round-running'}）：不做任何事，結束 turn；它結束時你會被叫醒。");
  emit("busy", "輪次進行中");
}
if ($opt{holdtimeout}) {
  if ($c{hold} ne "none") {
    if ($c{stop} eq "no") {
      then("resolve 沒醒來：rm -f .autoloop/hold，留一行摘要「hold 逾時清除（$c{'hold-session'}）」，再跑 next；不通知、不問。");
      emit("clear-hold", "hold 逾時且沒有 STOP");
    }
    stop("hold 逾時且有 STOP（$c{stop}）");
  }
}

# --- opening: start fresh counters, take the newest summary as already handled ------------------
if ($opt{start}) {
  st("sessionId=$sid") if $sid ne "";
  st("lastSummary=$newestbase") if $newestbase ne "";
  st("pending=$pending", "ctxNotified=", "errStreak=", "denStreak=", "decideRetry=", "stallItem=", "stopAfterRound=", "periodicNext=", "periodicSince=");
  delete @$m{qw(ctxNotified errStreak denStreak decideRetry stallItem stopAfterRound periodicNext periodicSince)};
  # main.json may carry the previous session's compaction count; this session counts from its own transcript
  my $cc = $c{compacted} =~ /^\d+$/ ? $c{compacted} : "";
  st("compacted=$cc", "notedCompacted=$cc");
  $m->{compacted} = $m->{notedCompacted} = $cc;
  $out{agents} = $c{agents} if $c{agents} ne "ok" && $c{agents} ne "none" && $c{agents} ne "";
  $out{waits} = $c{waits} if $c{waits} ne "ok" && $c{waits} ne "?" && $c{waits} ne "";
}

# --- after a round: judge its summary --------------------------------------------------
my $stallcase = "";   # log base of a stalled implement round a decision round should judge (see below)
if ($fresh) {
  st("lastSummary=$newestbase");
  my $w = $s{word};
  my $err = ($w =~ /^(ERROR|STALLED)$/) || (($s{exit} // "0") ne "0" && $w ne "INTERRUPTED");
  my $dirty = $c{dirty} eq "yes";
  (my $wtext = $s{status}) =~ s/^LOOP-STATUS:\s*//;
  $out{worker} = length($wtext) > 400 ? substr($wtext, 0, 400) . "…" : $wtext;

  # the one-line summary
  my $recent = $c{recent};
  my $r5 = $recent =~ /product:(\d+) other:(\d+)/ ? "近5=產品$1/其他$2" : $recent eq "none" || $recent eq "" ? "近5=-" : do { (my $x = $recent) =~ s/:(\d+)/$1/g; "近5=$x" };
  my $q = ($s{queued} // "0s") =~ /^(\d+)s$/ && $1 > 0 ? "（排隊 " . int(($1 + 59) / 60) . "m）" : "";
  my $cost = $s{cost} // "?"; $cost =~ s/^\$//;
  $cost .= "（$billname{$s{auth}}）" if $billname{$s{auth} // ""};
  my @notes;
  push @notes, "subagents killed:$s{killed}" if ($s{killed} // 0) > 0;
  push @notes, "dirty" if $dirty;
  push @notes, "上下文已超過 " . kt($THRESH) if $ctxover && $m->{ctxNotified};
  push @notes, "主 session 與設定不符（目前 $m->{mainMismatch}）" if $m->{mainMismatch};
  push @notes, "完整檢查到期" . (($m->{periodicSince} // "") =~ /^\d+$/ && $round > $m->{periodicSince} ? "（+" . ($round - $m->{periodicSince}) . " 輪）" : "") if $pdue;
  my $cn = $m->{compacted} // ""; my $noted = $m->{notedCompacted} // 0;
  if ($cn =~ /^\d+$/ && $cn > ($noted =~ /^\d+$/ ? $noted : 0)) { push @notes, "上下文被壓縮過（第 $cn 次），已重讀協定"; st("notedCompacted=$cn") }
  my $note = @notes ? "（" . join("、", @notes) . "）" : "";
  my $lab = slotlabel($s{slot}, $s{res});
  $out{summary} = sprintf "#%d %s%s %s%s US＄%s %s — {一句}%s | OPEN=%d 待你=%d %s ctx=%s",
    $round, $s{role}, $lab ne "" ? " $lab" : "", $s{elapsed} // "?", $q, $cost, $w, $note, $opentotal, $pending, $r5, defined $ctx ? kt($ctx) : "?";

  # LOOP_WORKER_AUTH says how workers must be billed; a round that was billed the other way is an error
  # the user has to see (a key that stopped working, an agent update that changed the rule), not a retry
  if ($wamode =~ /^(api-key|subscription)$/ && ($s{auth} // "?") =~ /^(api-key|subscription)$/ && $s{auth} ne $wamode) {
    stop("第 $round 輪走了$billname{$s{auth}}，但 LOOP_WORKER_AUTH=$wamode");
  }

  # non-stop notifications and counters
  my $prevpending = $m->{pending} // 0; $prevpending = 0 unless $prevpending =~ /^\d+$/;
  push @notify, "new-pending " . ($pending - $prevpending) if $pending > $prevpending;
  st("pending=$pending");
  my ($streak) = $recent =~ /streak:(\d+)/;
  if (defined $streak && $streak >= 3 && !$m->{streakNotified}) { push @notify, "streak $streak"; st("streakNotified=true") }
  elsif (defined $streak && $streak == 0 && $m->{streakNotified}) { st("streakNotified=") }
  my $den = ($s{denials} // 0) =~ /^\d+$/ ? $s{denials} : 0;
  if ($den > 0) { my $n = ($m->{denStreak} // 0) + 1; st("denStreak=$n"); push @notify, "denials $n" if $n >= 3 }
  elsif ($m->{denStreak}) { st("denStreak=") }

  my $planempty = $c{next} eq "none" && $c{stop} eq "no";
  if ($w eq "INTERRUPTED") {
    title("⚠ loop $REPO · 輪次被中斷");
    then("是你自己〔停背景工作〕的 → 照使用者的指令處理；不是 → 通知並停（〔設未讀〕、〔推播〕一則、在對話裡說明），結束 turn。");
    emit("interrupted", "輪次被中斷");
  }
  if ($w eq "STOPPED" && $c{stop} ne "no") {
    if ($c{stop} eq "user") { title("■ loop $REPO · 已結束（$round 輪）"); then("使用者放了 STOP：照 run.md「使用者指令」的「收掉」做。"); emit("close", "STOP（使用者）") }
    if ($c{stop} eq "decide" || $c{stop} eq "accept") {   # both write docs under STOP (decide.md step 4, accept.md)
      my $who = $c{stop} eq "decide" ? "決策輪" : "驗收輪";
      if ($m->{decideRetry}) { st("decideRetry="); stop("${who}的 STOP 連續兩次沒清掉：多半是它的 docs commit 失敗，請看 STOP 內容與 git 暫存區，處理後刪掉 STOP 再說「繼續」") }
      st("decideRetry=1");
      then("${who}的 STOP 殘留：等 60 秒再跑一次 next。");
      emit("retry-later", "${who}的 STOP 殘留");
    }
    stop("STOP（$c{stop}）別人寫到一半");
  }
  st("decideRetry=") if $m->{decideRetry};
  # An implement round that stops for the user leaves its items untriaged, and nobody has checked its
  # reading of them. A decision round looks first (decide.md: verify the stated cause; a measurement fix
  # is settled there and the next round resumes) and only what it leaves as 全停 parks. web-games NU-054:
  # a wrong cause and a criterion that could not fail went straight to the user, parked 50 minutes.
  my $triage = $w eq "ASK_USER" && $s{role} eq "implement" && $open{new} > 0 && $open{halt} == 0;
  if (($w eq "ASK_USER" && !$triage) || $open{halt} > 0) { park($open{halt} > 0 ? "有全停的項目" : "工作者要你決定") }
  # An implement round killed as stalled leaves its half-done work without a stop record. The first
  # time for an item, a decision round judges from the runner's tail file whether the next round can
  # pick it up (killed in a gate, build or wait; the dirty paths inside the item); the second stall
  # in a row on the same item waits for the user (web-games UI-2c sat parked 10 h on the first one).
  if ($w eq "STALLED" && $s{role} eq "implement" && $dirty) {
    my $item = $s{item} // "?";
    (my $base = $newestbase) =~ s/\.summary$//;
    if (($m->{stallItem} // "") eq $item) { park("$item 連續兩次停滯被殺，工作樹留著半成品") }
    if (-f "$STATE/logs/$base.tail.txt") { st("stallItem=$item"); $stallcase = $base }
  } elsif ($s{role} eq "implement" && $w ne "STALLED" && $m->{stallItem}) { st("stallItem=") }
  # the decision round that judged it resumable: the half-done work now has a RESOLVED stop record
  my $resume = $s{role} eq "decide" && $w eq "CONTINUE" && $m->{stallItem};
  if ($open{waiting} > 0 && $dirty && !$stallcase && !$resume && !$triage) { park("工作樹有半成品，等你決定") }
  if (($w eq "ERROR" || $w eq "STALLED") && $dirty && $open{new} == 0 && !$stallcase) { park("工作者沒交代就結束，工作樹留著半成品") }
  if (($w eq "STOPPED" || $w eq "ERROR") && $planempty) {
    park("PLAN 沒有可做的項目") if $open{waiting} + $open{halt} > 0;
    st("errStreak=");
    stop("PLAN 做完了（$round 輪）", "✓");
  }
  # an accept round that ended without its report would be started again and again
  if ($s{role} eq "accept") {
    if (!$err && $c{accept} ne "none" && $c{accept} eq ($s{item} // "")) { park("驗收輪沒寫出 $c{accept} 的報告") }
  }
  if ($err) {
    my $n = ($m->{errStreak} // 0) + 1;
    st("errStreak=$n");
    stop("連續 $n 次錯誤") if $n >= 2;
  } elsif ($m->{errStreak}) { st("errStreak=") }
}

# --- the periodic full check: remind once when it becomes due, start it only when asked ----------------
# periodicSince = the round it was first seen due (the summary counts rounds since). The one push is
# when it turns due (and at the start); afterwards the summary line and every stop's push carry it.
if ($pdue) {
  if (($m->{periodicSince} // "") eq "") { st("periodicSince=$round"); push @notify, "periodic-due $ptier $pwhy" }
} elsif (($m->{periodicSince} // "") ne "") { st("periodicSince=") }
my $periodic = "";
if ($m->{periodicNext}) {
  if (!$pdue) { st("periodicNext="); push @notify, "periodic-none" }
  elsif ($open{new} == 0 && !$stallcase) { $periodic = $ptier }
}

# --- before a round: what to start ------------------------------------------------------
# The user said 停 (run.md 使用者指令): kept in main.json, so a compaction during the round cannot lose it.
# stopAfterRound=compact: the user wants to /compact between rounds. Only the user can run /compact, and
# a compaction starts no turn, so nothing wakes this session afterwards (web-games round 572 sat an hour
# under a ▶ title after its main session decided on its own to wait for /compact).
if (($m->{stopAfterRound} // "") eq "compact") {
  title("⏸ loop $REPO · 等你 /compact（停在第${round}輪後），壓完說「繼續」");
  then("使用者要在兩輪之間壓縮：不開輪、不放停靠標記；〔設未讀〕、〔推播〕一則，在對話裡說已停在第 $round 輪，最後一句固定是：「現在可以打 /compact；壓完請說『繼續』，我不會自己醒。」結束 turn。使用者說「繼續」時先 bash \$RR state stopAfterRound= 再跑 next。");
  emit("stop", "使用者要壓縮");
}
if ($m->{stopAfterRound}) {
  title("■ loop $REPO · 已停（使用者說停，$round 輪）");
  then("使用者說過「停」：不開輪、不放停靠標記；〔設未讀〕、〔推播〕一則、在對話裡說已停在第 $round 輪，結束 turn。使用者說「繼續」時先 bash \$RR state stopAfterRound= 再跑 next。");
  emit("stop", "使用者說停");
}
if ($ctxover && !$m->{ctxNotified}) {
  st("ctxNotified=true");
  stop(ctxnote() . "，建議開新 session 跑 /autoloop run");
}
if ($c{hold} ne "none") {
  title("⏳ loop $REPO · 等 resolve 寫入決定");
  then("背景執行 bash \$RR wait-hold，結束 turn。結束碼 0 → 再跑 next；結束碼 1 → 跑 next --hold-timeout。");
  emit("wait-hold", "resolve 在等空檔寫入");
}
if (-e "$STATE/parked") {
  then("停靠標記還在，使用者還沒決定：若是 wait-parked 到期（結束碼 1）叫醒你，再背景執行一次 bash \$RR wait-parked；否則什麼都不做，結束 turn。");
  emit("parked", "等使用者");
}
if ($open{new} == 0 && $open{halt} > 0) { park("有全停的項目") }
# a milestone item is DONE and nobody has used the product as a whole yet: an accept round first (accept.md),
# before more slices build on it and before "PLAN done"; untriaged OPEN items still go to a decision round first
my $accept = ($c{accept} // "none") ne "none" && $c{accept} ne "" && $open{new} == 0 && !$stallcase ? $c{accept} : "";
# nothing for an implement round to do: no TODO and no RESOLVED item to apply (applying one may add work)
if ($accept eq "" && $periodic eq "" && $open{new} == 0 && $c{next} eq "none" && !$stallcase && !(($c{resolved} // 0) =~ /^\d+$/ && $c{resolved} > 0)) {
  park("PLAN 沒有可做的項目") if $open{waiting} > 0;
  stop("PLAN 做完了（$round 輪）", "✓");
}

# Not enough free disk (LOOP_DISK_MIN; run-round refuses with exit 78 too): a worker would write nothing
# and end as a clueless ERROR (web-games 2026-11-25: 166MB left, 312 s for `no JSON`). Freeing space is the user's call.
if (($c{disk} // "") =~ /^low:(\S+)<(\S+)$/) {
  my ($free, $min) = ($1, $2);
  title("⚠ loop $REPO · 磁碟只剩 $free");
  then("通知並停：〔設未讀〕、〔推播〕一則、在對話裡說明 repo 所在磁碟只剩 $free（低於 LOOP_DISK_MIN $min），不開輪；不要自己刪檔騰空間，請使用者決定清什麼（.autoloop/scratch/ 裡是沒正常結束的輪次留下的暫存，可以先看它；repo 的證據目錄要不要清由使用者決定），結束 turn；不放停靠標記。使用者說「繼續」時再跑 next。");
  emit("stop", "磁碟只剩 $free");
}
if (($c{disk} // "") =~ /^invalid/) { stop("LOOP_DISK_MIN 的值不對（$c{disk}），要像 5G、500M 或 0：請改 .autoloop.json") }
# LOOP_WORKER_AUTH other than inherit: start nothing that would be billed the other way (run-round refuses
# with exit 79 too). missing-key = api-key mode and no key in the environment the main session hands down.
if ($c{periodic} =~ /^invalid\((.*)\)$/) { stop("LOOP_GATE_PERIODIC 的值不對（$1），要像 full:24h（<級別>[:<小時>h][:<commit 數>]）：請改 .autoloop.json") }
if ($c{"worker-auth"} =~ /^invalid\((.*)\)$/) { stop("LOOP_WORKER_AUTH 的值不對（$1），要是 inherit、api-key 或 subscription：請改 .autoloop/local.json") }
if ($wamode =~ /^(api-key|subscription)$/ && $waact ne $wamode) {
  stop($waact eq "missing-key" ? "LOOP_WORKER_AUTH=api-key，但環境裡沒有 API 金鑰：把金鑰放進環境後重開 run session，或改回 inherit／subscription"
    : "LOOP_WORKER_AUTH=$wamode，但工作者會用" . ($billname{$waact} // $waact) . "登入，不開輪");
}

my $n = $round + 1;
st("sessionId=$sid") if $sid ne "" && !$opt{start};
st("round=$n");
if ($stallcase) {
  my $item = $s{item} // "?";
  my $more = $open{new} > 0 ? "，並分流 " . join("、", @newids[0 .. ($#newids < 2 ? $#newids : 2)]) : "";
  my $preview = "停滯案 $item$more";
  title("▶ loop $REPO · 第${n}輪 決策 停滯案 $item 進行中$person");
  then("背景執行 bash \$RR decide --stalled $stallcase，結束 turn，說一句「第 $n 輪（決策）進行中：$preview」。");
  emit("start", "$item 停滯被殺、工作樹有半成品：交決策輪判斷能否續做", role => "decide", round => $n, preview => $preview);
}
if ($open{new} > 0) {
  my @ids = @newids[0 .. ($#newids < 2 ? $#newids : 2)];
  my $more = @newids > 3 ? "等 " . scalar(@newids) . " 項" : "";
  my $preview = "分流 " . join("、", @ids) . ($more ? " $more" : "");
  my $tid = @newids > 1 ? "$newids[0] 等 " . scalar(@newids) . " 項" : ($newids[0] // "");
  title("▶ loop $REPO · 第${n}輪 決策" . ($tid ne "" ? " $tid" : "") . " 進行中$person");
  then("背景執行 bash \$RR decide，結束 turn，說一句「第 $n 輪（決策）進行中：$preview」。");
  emit("start", "還沒分流的 OPEN 有 $open{new} 項", role => "decide", round => $n, preview => $preview);
}
if ($periodic ne "") {
  my $lab = slotlabel($pmode, ""); my $ptag = $lab ne "" ? " $lab" : "";
  my $preview = "定期完整檢查 $periodic（" . pwhytext() . "）";
  st("periodicNext=");
  title("▶ loop $REPO · 第${n}輪 完整檢查 $periodic$ptag 進行中$person");
  if ($ptag ne "") {
    then("背景執行 bash \$RR implement --periodic，再背景執行 bash \$RR wait-long（這一輪的長時間提醒），接著前景跑 bash \$RR wait-queue --max 20，等它結束才改標題：結束碼 0 → 照 title: 改標題，結束 turn，說一句「第 $n 輪（完整檢查$ptag）進行中：$preview」；結束碼 1（還在排隊）→ 跑 next，照它的 queued 做（標題換成排隊中）；結束碼 3 → 結束 turn（輪次已結束或沒開成，會叫醒你）。");
  } else {
    then("背景執行 bash \$RR implement --periodic，再背景執行 bash \$RR wait-long（這一輪的長時間提醒），結束 turn，說一句「第 $n 輪（完整檢查）進行中：$preview」。");
  }
  emit("start", "使用者要跑定期完整檢查 $periodic", role => "implement", round => $n, preview => $preview);
}
if ($accept ne "") {
  my $preview = "里程碑 $accept 驗收";
  title("▶ loop $REPO · 第${n}輪 驗收 $accept 進行中$person");
  then("背景執行 bash \$RR accept --milestone $accept，再背景執行 bash \$RR wait-long（這一輪的長時間提醒），結束 turn，說一句「第 $n 輪（驗收）進行中：$preview」。");
  emit("start", "里程碑 $accept 做完了，先整體驗收", role => "accept", round => $n, preview => $preview);
}
my $preview = $c{next} eq "none" ? "PLAN 沒有可做的 TODO" : $c{next};
$preview = "先套用 $c{resolved} 項 RESOLVED，$preview" if ($c{resolved} // 0) =~ /^\d+$/ && $c{resolved} > 0;
my $tid = $c{next} eq "none" ? "" : " $c{next}";
my $tag = $nextlabel ne "" ? " $nextlabel" : "";
title("▶ loop $REPO · 第${n}輪 實作$tid$tag 進行中$person");
# A round that takes the machine slot may queue: the title waits until it is known whether it does.
if ($tag ne "") {
  then("背景執行 bash \$RR implement，再背景執行 bash \$RR wait-long（這一輪的長時間提醒），接著前景跑 bash \$RR wait-queue --max 20，等它結束才改標題：結束碼 0 → 照 title: 改標題，結束 turn，說一句「第 $n 輪（實作$tag）進行中：$preview」；結束碼 1（還在排隊）→ 跑 next，照它的 queued 做（標題換成排隊中）；結束碼 3 → 結束 turn（輪次已結束或沒開成，會叫醒你）。");
} else {
  then("背景執行 bash \$RR implement，再背景執行 bash \$RR wait-long（這一輪的長時間提醒），結束 turn，說一句「第 $n 輪（實作）進行中：$preview」。");
}
emit("start", $open{waiting} > 0 ? "有 $open{waiting} 項等使用者但不擋" : "照 PLAN", role => "implement", round => $n, preview => $preview);
