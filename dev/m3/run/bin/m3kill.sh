#!/bin/bash
# m3kill.sh BASE [JOB ...]  -- kill running M3 jobs of this BASE (all, or the given sNNNN.MODE), without systemd and
#   without pkill -f. Each job was started by m3hostd.sh with setsid, so run/<job>.pid is a session leader: every process
#   of that session (m3job.sh, bpf/bouncer7, bbatch.py, timeout, coqc, ...) is found by the session id in /proc/*/stat.
#   The pid is only trusted if its cmdline is "m3job.sh BASE SHARD MODE" (pid reuse). TERM, 10 s grace, then KILL.
#   Afterwards the job has no DONE/FAILED marker; hostd (if not STOPped) restarts it from its .done stages.
BASE=$1; shift
sids=()
if [ $# -gt 0 ]; then jobs=("$@"); else jobs=(); for f in "$BASE"/run/*.pid; do [ -e "$f" ] && jobs+=("$(basename "$f" .pid)"); done; fi
for j in "${jobs[@]}"; do
  p=$(cat "$BASE/run/$j.pid" 2>/dev/null) || continue
  [ -n "$p" ] && kill -0 "$p" 2>/dev/null || continue
  tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q "m3job.sh $BASE ${j%.*} ${j##*.}" || continue
  sids+=("$p"); echo "kill $j (session $p)"
done
[ ${#sids[@]} -eq 0 ] && { echo "no running job"; exit 0; }
members() {  # pids whose session id is one of sids
  for d in /proc/[0-9]*; do
    s=$(sed 's/.*) //' "$d/stat" 2>/dev/null | cut -d' ' -f4) || continue
    for x in "${sids[@]}"; do [ "$s" = "$x" ] && echo "${d#/proc/}"; done
  done
}
for sig in TERM KILL; do
  pl=$(members); [ -z "$pl" ] && break
  kill -$sig $pl 2>/dev/null
  for i in $(seq 10); do sleep 1; [ -z "$(members)" ] && break; done
done
left=$(members); [ -n "$left" ] && { echo "still alive: $left"; exit 1; }
echo "killed ${#sids[@]} job(s)"
