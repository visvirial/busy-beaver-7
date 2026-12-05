#!/bin/bash
# make_residual.sh (runs on host_a): the M2 residual = every machine of the holdout list that M2 did not decide.
#   main pass rows with status UNKNOWN (chunk c == batch b<c>, batch order kept)
#   + rerun rows (the main pass OUT rows rerun at SPANMAX 2^20) whose status is not TC / CYCLER / HALT
# Output: $B/residual_m2.txt.gz (one TM per line), $B/residual_m2.info (counts, md5).
# Check: the count must equal UNKNOWN + OUT + BADTM of ALL_DONE (the merged final_summary).
# usage: make_residual.sh [--test N]   (--test: first N main chunks only, no rerun, no check; output *_test.*)
set -euo pipefail; export LC_ALL=C
B=$SCRATCH/bb7m2; O=$B/out; NB=127; SUF=; TEST=0
[ "${1:-}" = --test ] && { NB=$2; SUF=_test; TEST=1; }
[ $TEST = 1 ] || [ -e $B/ALL_DONE ] || { echo "no ALL_DONE"; exit 1; }
tmp=$B/residual_m2$SUF.txt.tmp
{ for ((c = 0; c < NB; c++)); do f=$(printf '%s/main/chunks/chunk_%06d.tsv' $O $c); [ -s "$f" ] || { echo "missing $f" >&2; exit 1; }
    awk -F'\t' '$2=="UNKNOWN"{print $1}' "$f"; done
  if [ $TEST = 0 ] && [ -d $O/rerun/w/chunks ]; then
    cat $O/rerun/w/chunks/chunk_*.tsv | awk -F'\t' '$2!="TC" && $2!="CYCLER" && $2!="HALT"{print $1}'; fi; } > "$tmp"
n=$(wc -l < "$tmp")
nu=$(sort -u "$tmp" | wc -l)
[ "$n" = "$nu" ] || { echo "duplicate TMs in the residual ($n rows, $nu distinct)"; exit 1; }
if [ $TEST = 0 ]; then
  exp=$(awk '/^total/{for(i=3;i<NF;i+=2) if($i=="UNKNOWN"||$i=="OUT"||$i=="BADTM") s+=$(i+1)} END{print s+0}' $B/ALL_DONE)
  [ "$n" = "$exp" ] || { echo "count mismatch: residual $n, ALL_DONE UNKNOWN+OUT+BADTM $exp"; exit 1; }
fi
md5=$(md5sum < "$tmp" | cut -c1-32)
gzip -c "$tmp" > $B/residual_m2$SUF.txt.gz.tmp && mv $B/residual_m2$SUF.txt.gz.tmp $B/residual_m2$SUF.txt.gz && rm -f "$tmp"
printf 'made %s\nmachines %s\nmd5(uncompressed) %s\nsource main chunks 0..%d UNKNOWN + rerun non-TC/CYCLER/HALT\n' "$(date '+%F %T')" "$n" "$md5" $((NB - 1)) > $B/residual_m2$SUF.info
cat $B/residual_m2$SUF.info
