#!/bin/bash
# stop_all.sh: stop the Vast part of M2. Asks driver.py to copy logs and destroy the 4 instances (STOP file); if the
# driver does not finish that within 4 minutes, destroys the instances of hosts.tsv directly. Never touches host_a's run.
H=$(cd "$(dirname "$0")" && pwd); touch "$H/STOP"; echo "STOP file written"
for t in $(seq 1 24); do
  left=0; for i in $(cut -f1 "$H/hosts.tsv"); do vastai show instances --raw 2>/dev/null | grep -q "\"id\": $i," && left=$((left + 1)); done
  [ $left -eq 0 ] && { echo "all instances destroyed"; exit 0; }
  sleep 10
done
for i in $(cut -f1 "$H/hosts.tsv"); do vastai destroy instance "$i" -y; done
