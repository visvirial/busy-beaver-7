#!/bin/bash
# sync_results.sh: copy the results and sources of $WORK/tools_bb7/{m2,m3} into the synced working directory ($SYNC).
# Copies READMEs, reports, small tables, certificates and sources. Skips logs, state, raw GPU chunks, build trees,
# generated proof files and third-party clones.
# Runs by the systemd user timer bb7-sync-results (every 6 h) and by hand at milestones. Files are never deleted from $SYNC.
set -euo pipefail
SRC=$WORK/tools_bb7; DST=$SYNC/tools_bb7
for d in m2 m3; do
  mkdir -p "$DST/$d"
  rsync -rt --prune-empty-dirs --max-size=5M --itemize-changes \
    --exclude='logs/' --exclude='state/' --exclude='out/' --exclude='xfer/' --exclude='chunks/' --exclude='target/' \
    --exclude='proofs/' --exclude='runs/' --exclude='vast_hosts/' --exclude='pubcache/' --exclude='done/' --exclude='dl/' \
    --exclude='/run/shards/' --exclude='/run/results/**.tsv.gz' --exclude='*.certs' --exclude='__pycache__/' --exclude='tests/' --exclude='val/' --exclude='/ext/' --exclude='rerun/' --exclude='.git/' \
    --exclude='*.bak*' --exclude='*.out' --exclude='*.log' --exclude='*.pid' --exclude='*.lock' --exclude='state.json' \
    --include='*/' \
    --include='*.md' --include='*.txt' --include='*.tsv' --include='*.tsv.gz' --include='*.sh' --include='*.py' \
    --include='*.c' --include='*.cu' --include='*.rs' --include='*.v' --include='*.toml' --include='*.certs' --include='*.js' \
    --exclude='*' "$SRC/$d/" "$DST/$d/" | grep -v '^\.d' | sed "s|^|$d: |" || true
done
echo "$(date '+%F %T') sync done" >> $WORK/sync_results.log
