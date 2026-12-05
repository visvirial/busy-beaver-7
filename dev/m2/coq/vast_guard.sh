#!/bin/bash
# vast_guard.sh: independent hard-stop guard for the rented Coq hosts (2026-12-01, see VAST.md).
# Every 60 s, for each vast host of hosts.tsv that has an instance id:
#   now >= HARD_AT - 1200 s and state != off : retire_host LABEL force (requeue to host_a/host_b, copy, destroy)
#   now >= HARD_AT, or the spend estimate >= SPEND_CAP : vastai destroy instance (no matter what)
# Exits when every such instance is gone. Start: see VAST.md. Stop: touch vast_hosts/guard.STOP
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ST=$HERE/state; mkdir -p "$ST"; TMP=$(mktemp -d "$ST/gtmp.XXXX"); trap 'rm -rf "$TMP"' EXIT
SPEND_CAP=${SPEND_CAP:-68}
exec 7> "$HERE/vast_hosts/.guard.lock"; flock -n 7 || { echo "guard already running"; exit 1; }
echo $$ > "$HERE/vast_hosts/guard.pid"
log() { echo "$(date '+%F %T') guard: $*" >> "$HERE/feed.log"; echo "$(date '+%F %T') $*" >> "$HERE/vast_hosts/guard.log"; }
. "$HERE/feedlib.sh"
log "start pid $$ cap \$$SPEND_CAP"
while [ ! -e "$HERE/vast_hosts/guard.STOP" ]; do
  load_hosts
  vastai show instances --raw > "$TMP/inst.json" 2>/dev/null || { sleep 60; continue; }
  python3 -c '
import json,sys,time
L=json.load(open(sys.argv[1])); now=time.time(); tot=0
for i in L:
  if i.get("label")=="m2coq":
    c=i.get("dph_total",0)*(now-i.get("start_date",now))/3600; tot+=c
    print(i["id"], "%.2f" % c)
print("TOTAL %.2f" % tot)' "$TMP/inst.json" > "$TMP/cost" 2>/dev/null || { sleep 60; continue; }
  live=0; now=$(date +%s); tot=$(awk '/^TOTAL/{print $2}' "$TMP/cost")
  for h in "${HL[@]}"; do
    [ "${TYPE[$h]}" = vast ] && [ -n "${VID[$h]}" ] || continue
    grep -q "^${VID[$h]} " "$TMP/cost" || continue
    [ "${HARD_AT[$h]:-0}" -gt 1700000000 ] || { log "no HARD_AT for $h in hosts.tsv, skipped"; continue; }
    live=$((live + 1))
    over=$(awk -v t="${tot:-0}" -v c=$SPEND_CAP 'BEGIN{print (t>=c)?1:0}')
    if [ "$now" -ge "${HARD_AT[$h]}" ] || [ "$over" = 1 ]; then
      log "HARD STOP $h (instance ${VID[$h]}, spend estimate \$$tot): destroy now"
      [ "${STATE[$h]}" != off ] && set_state "$h" off
      vastai destroy instance "${VID[$h]}" -y 2>&1 | grep -v -i key | head -2 >> "$HERE/vast_hosts/guard.log"
    elif [ "$now" -ge $(( ${HARD_AT[$h]} - 1200 )) ] && [ "${STATE[$h]}" != off ]; then
      exec 8> "$ST/host_$h.lock"
      if flock -w 600 8; then log "forced retire of $h before the hard stop"; retire_host "$h" force; fi
      exec 8>&-
    fi
  done
  [ $live -eq 0 ] && { log "no m2coq instance left, exit"; exit 0; }
  sleep 60
done
log "guard.STOP seen, exit"
