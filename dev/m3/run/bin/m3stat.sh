#!/bin/bash
# m3stat.sh BASE -- machine-readable host status for the host_c feeder (read-only).
#   HOST <hostname> <hostd_alive_age_s|-1> <loadavg1> <memavail_GB> <STOP 0/1> <free_disk_GB>
#   Q <job>  queued (not running)      R <job> <stage>  running      D <job>  done      F <job> <reason>  failed
BASE=$1
a=-1; [ -e "$BASE/hostd.alive" ] && a=$(( $(date +%s) - $(cat "$BASE/hostd.alive") ))
# hostd lock held? (dead hostd leaves a stale alive file)
if [ -e "$BASE/hostd.lock" ] && flock -n "$BASE/hostd.lock" true 2>/dev/null; then a=-1; fi
echo "HOST $(hostname) $a $(cut -d' ' -f1 /proc/loadavg) $(awk '/MemAvailable/{printf "%.1f", $2/1048576}' /proc/meminfo) $([ -e "$BASE/STOP" ] && echo 1 || echo 0) $(df -BG --output=avail "$BASE" | tail -1 | tr -dc 0-9)"
for f in "$BASE"/done/*.DONE; do [ -e "$f" ] && echo "D $(basename "$f" .DONE)"; done
for f in "$BASE"/done/*.FAILED; do [ -e "$f" ] && echo "F $(basename "$f" .FAILED) $(head -c 200 "$f" | tr '\t\n' '  ')"; done
for f in "$BASE"/run/*.pid; do
  [ -e "$f" ] || continue; j=$(basename "$f" .pid); p=$(cat "$f")
  if kill -0 "$p" 2>/dev/null; then
    sh=${j%.*}; m=${j##*.}; st=$(ls -t "$BASE/work/$sh/$m/" 2>/dev/null | grep '\.done$' | head -1)
    echo "R $j ${st:-start}"
  fi
done
for f in "$BASE"/queue/*; do
  [ -e "$f" ] || continue; j=$(basename "$f")
  [ -e "$BASE/run/$j.pid" ] && kill -0 "$(cat "$BASE/run/$j.pid")" 2>/dev/null && continue
  [ -e "$BASE/done/$j.DONE" ] || [ -e "$BASE/done/$j.FAILED" ] || echo "Q $j"
done
