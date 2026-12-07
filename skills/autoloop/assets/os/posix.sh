# os/posix.sh — OS adapter for macOS and Linux, sourced by run-round.sh. Every process, file-time,
# disk and lock call the runner makes goes through these functions; the contract is in RUNNER.md
# 「OS 轉接」. Another OS gets its own os/<name>.sh with the same functions and the same output.

# os_group_exec <cmd…>: replace this (background) shell with <cmd…> as the leader of a new process
# group, so the whole worker tree can be signalled at once. Called as `os_group_exec … &`: $! is the leader.
os_group_exec() { exec perl -e 'setpgrp(0,0); exec @ARGV or die "exec: $!"' -- "$@"; }
os_alive() { kill -0 "$1" 2>/dev/null; }                    # os_alive <pid>: the process exists
os_signal() { kill "-$1" "$2" 2>/dev/null; }                # os_signal TERM|KILL <pid>
os_signal_group() { kill "-$1" -- "-$2" 2>/dev/null; }      # os_signal_group TERM|KILL <group leader pid>
os_cmdline() { ps -o command= -p "$1" 2>/dev/null; }        # os_cmdline <pid>: its command line ("" when gone)
os_ppid() { ps -o ppid= -p "$1" 2>/dev/null | tr -d ' '; }  # os_ppid <pid>
os_pgid() { ps -o pgid= -p "$1" 2>/dev/null | tr -d ' '; }  # os_pgid <pid>

# os_cwds: "<pid> <cwd>" for every process of this user (/proc on Linux and WSL, lsof on macOS).
os_cwds() {
  if [ -e /proc/self/cwd ]; then
    local d c
    for d in /proc/[0-9]*; do
      [ -O "$d" ] || continue
      c=$(readlink "$d/cwd" 2>/dev/null) || continue
      echo "${d#/proc/} $c"
    done
  else
    lsof -a -d cwd -u "$(id -un)" -Fpn 2>/dev/null | awk '/^p/ {pid=substr($0,2)} /^n/ {print pid, substr($0,2)}'
  fi
}
# os_proc_cpu: "<pid> <ppid> <CPU seconds>" for every process (the stall check's CPU ledger).
os_proc_cpu() {
  ps -axo pid=,ppid=,time= 2>/dev/null | awk '{
    t = $3; d = 0; if (t ~ /-/) { split(t, a, "-"); d = a[1]; t = a[2] }
    n = split(t, f, ":"); s = 0; for (i = 1; i <= n; i++) s = s * 60 + f[i]
    printf "%s %s %.2f\n", $1, $2, d * 86400 + s }'
}
# os_proc_list: "<pid> <ppid> <elapsed> <cpu> <command…>" for every process (the tail file's process tree;
# elapsed and cpu are shown as they come).
os_proc_list() { ps -axo pid=,ppid=,etime=,time=,command= 2>/dev/null; }
os_loadavg() { { cut -d' ' -f1-3 /proc/loadavg 2>/dev/null || sysctl -n vm.loadavg 2>/dev/null; } | tr -d '{}' | awk '{print $1, $2, $3}'; }
os_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }   # epoch seconds, 0 when missing
os_iso_utc() { date -u -r "$1" +%FT%TZ 2>/dev/null || date -u -d "@$1" +%FT%TZ 2>/dev/null; }   # epoch → ISO UTC
os_disk_free_mb() { df -Pk "$1" 2>/dev/null | awk 'NR == 2 && $4 ~ /^[0-9]+$/ { print int($4 / 1024) }'; }
os_uuid() { { uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid 2>/dev/null; } | tr A-Z a-z; }
# os_try_lock <fd> shared|exclusive: non-blocking lock on the open fd; the lock stays with this process
# (it belongs to the open file, which the fd keeps) after the helper exits. Exit 1 when it is taken.
os_try_lock() {
  perl -MFcntl=:flock -e 'open(my $s, ">&=", $ARGV[0]) or die; flock($s, ($ARGV[1] eq "shared" ? LOCK_SH : LOCK_EX) | LOCK_NB) or exit 1' "$1" "$2"
}
# os_shell_probe: a command the worker can run to see which shell its tool uses.
os_shell_probe() { echo 'ps -p $$ -o comm='; }
