#!/bin/bash
# renice_jobs.sh: keep every BB(7) compute job on host_c at nice 19 + idle I/O, so desktop apps are not affected (CLAUDE.md).
# Targets (every 30 s): processes in systemd-run scopes (run-*.scope), in bb7-* services, and all descendants of the
# Claude Code CLI processes (comm "claude"), except the claude processes themselves. Desktop apps (app-*.scope) untouched.
# Runs as the systemd user service bb7-renice.
CG=/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service
while :; do
  pids=$(cat $CG/app.slice/run-*.scope/cgroup.procs $CG/app.slice/bb7-*.service/cgroup.procs 2>/dev/null)
  for c in $(pgrep -x claude); do grep -q "app-com.anthropic" /proc/$c/cgroup 2>/dev/null && continue; pids="$pids $(pgrep -P $c)"; done
  # expand to all descendants
  todo="$pids"; all=""
  while [ -n "$todo" ]; do next=""; for p in $todo; do all="$all $p"; next="$next $(pgrep -P $p)"; done; todo=$(echo $next); done
  for p in $all; do
    [ "$(cat /proc/$p/comm 2>/dev/null)" = claude ] && continue
    n=$(awk '{print $19}' /proc/$p/stat 2>/dev/null) || continue
    [ "${n:-19}" -lt 19 ] && { renice -n 19 -p $p >/dev/null 2>&1; ionice -c3 -p $p >/dev/null 2>&1; }
  done
  sleep 30
done
