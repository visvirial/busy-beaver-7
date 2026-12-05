#!/bin/bash
# run_host.sh LIST J : full build.sh run (source check + library + LIST) in the current repo copy
set -u
cd "$(dirname "$0")/repo"
git config --global --add safe.directory '*' 2>/dev/null || true
mapfile -t L < "../$1"
export RSSLOG=$PWD/../rss.log COQC=$PWD/../coqc-rss
[ -n "${REAL_COQC:-}" ] || export REAL_COQC=$(command -v coqc)
export COQDEP=${COQDEP:-$(dirname "$REAL_COQC")/coqdep}
echo "start $(date -u +%FT%TZ) host $(hostname) files ${#L[@]} J $2 coqc $REAL_COQC $($REAL_COQC --print-version)"
t0=$(date +%s)
scripts/build.sh -j "$2" "${L[@]}"
rc=$?
echo "end $(date -u +%FT%TZ) rc $rc wall $(( $(date +%s) - t0 ))"
cp _build/summary.tsv "../summary_$(basename "$1" .txt).tsv"
echo $rc > ../DONE
