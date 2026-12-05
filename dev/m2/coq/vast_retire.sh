#!/bin/bash
# vast_retire.sh [vast1|vast2|all] [--force]: stop the rented Coq host(s) now: STOP + kill workers, requeue every
# unfinished file to host_a/host_b, copy + verify results (host_c vast_hosts/<label>/, host_a vast_copy/<label>/), freeze the
# progress, mark the host off in hosts.tsv and destroy the instance (retire_host in feedlib.sh). Without --force a host
# whose verification fails is NOT destroyed (fix and run again); --force destroys after a best-effort copy.
# Safe while coqfeed.sh runs (per-host lock state/host_<label>.lock). Log: feed.log.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ST=$HERE/state; TMP=$(mktemp -d "$ST/rtmp.XXXX"); trap 'rm -rf "$TMP"' EXIT
log() { echo "$(date '+%F %T') retire: $*" | tee -a "$HERE/feed.log"; }
. "$HERE/feedlib.sh"; load_hosts
force=; t=${1:-all}; [ "${2:-}" = --force ] && force=force
for h in "${HL[@]}"; do
  [ "${TYPE[$h]}" = vast ] || continue; [ "$t" = all ] || [ "$t" = "$h" ] || continue
  exec 8> "$ST/host_$h.lock"; flock -w 900 8 || { log "lock for $h busy"; continue; }
  retire_host "$h" $force; exec 8>&-
done
"$HERE/vast_hosts/vstat.sh"
