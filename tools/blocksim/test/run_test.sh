#!/usr/bin/env bash
# run_test.sh BLOCKSIM: decide the machines of cases.tsv (tm, verdict, steps or -), verify them on other grids, and
# reject malformed input.
set -euo pipefail
B=$(realpath "${1:?usage: run_test.sh BLOCKSIM}"); H=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
grep -v '^#' "$H/cases.tsv" > "$W/cases"
cut -f1 "$W/cases" | "$B" 1e6 > "$W/out"
awk -F'\t' -v OFS='\t' 'NR==FNR{s[$1]=$3; next} {print $1, $2, s[$1]=="-" ? "-" : $3}' "$W/cases" "$W/out" | diff "$W/cases" - \
  || { echo "decide: MISMATCH"; exit 1; }
echo "decide: OK ($(wc -l < "$W/cases") machines)"
n=$(awk -F'\t' '$2!="RUN"' "$W/cases" | wc -l)
"$B" --verify < "$W/out" > "$W/ver"
[ "$(grep -c 'agree=2.differ=0$' "$W/ver")" = "$n" ] || { echo "verify: MISMATCH"; cat "$W/ver"; exit 1; }
echo "verify: OK ($n machines)"
[ "$(echo '1RB1LX_junk' | "$B" 1e3 | cut -f2)" = BADTM ] || { echo "malformed input: MISMATCH"; exit 1; }
echo "malformed input: OK"
