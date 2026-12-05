#!/bin/bash
# start.sh [feed options]   -- start (or resume) the M3 feeder on host_c, detached. Same command to resume.
#   RUNDIR: $M3RUN (default: this directory). Examples:
#     ./start.sh --mode s3                       # stage 1 on all shards, all hosts in hosts.conf
#     ./start.sh --mode s4 --limit 20            # S4 pilot on the first 20 shards with S3 done
#     M3RUN=$PWD/dry ./start.sh --mode s3        # dry run (dry/hosts.conf = host_c only)
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); RD=${M3RUN:-$H}
mkdir -p "$RD/state"
if [ -e "$RD/state/feed.lock" ] && ! flock -n "$RD/state/feed.lock" true; then echo "feeder already running"; exit 1; fi
setsid nohup systemd-run --user --scope -q --unit="m3feed-$(basename "$RD")-$(date +%s)" -p MemoryMax=1G -p MemorySwapMax=0 \
  nice -n 19 python3 "$H/m3.py" --rundir "$RD" feed "$@" >> "$RD/state/feed.out" 2>&1 < /dev/null &
sleep 3; tail -3 "$RD/state/feed.out"
