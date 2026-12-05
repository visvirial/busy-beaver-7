#!/bin/bash
# watchdog.sh: keeps driver.py alive (restart if its pid is gone, unless STOP / DRIVER_EXITED), and independently enforces
# the hard stop (rent time + 30 h + 15 min grace): destroys the instances of hosts.tsv. Logs to logs/watchdog.log.
H=$(cd "$(dirname "$0")" && pwd); cd "$H"
exec 9> "$H/.watchdog.lock"; flock -n 9 || exit 0
echo $$ > watchdog.pid
HS=$(( $(date -d "$(cat rent_time.txt)" +%s) + 30 * 3600 + 900 ))
log() { echo "$(date '+%F %T') $*" >> logs/watchdog.log; }
log "watchdog start pid $$, hard stop $(date -d @$HS '+%F %T')"
while :; do
  if [ "$(date +%s)" -gt $HS ]; then
    log "hard stop reached: destroying"; for i in $(cut -f1 hosts.tsv); do vastai destroy instance "$i" -y >> logs/watchdog.log 2>&1; done; exit 0
  fi
  p=$(cat driver.pid 2>/dev/null)
  if [ -z "$p" ] || ! tr "\0" " " < /proc/$p/cmdline 2>/dev/null | grep -q "driver.py"; then
    if grep -q 'no live instances, exit' logs/driver.log 2>/dev/null; then log "driver finished, watchdog exit"; exit 0; fi
    log "driver not running, restarting"; setsid nohup ./driver.py >> logs/driver.out 2>&1 < /dev/null &
    sleep 5
  fi
  sleep 120
done
