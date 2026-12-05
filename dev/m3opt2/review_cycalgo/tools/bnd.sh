#!/bin/bash
# bnd.sh BIN_A BIN_B [PART K]: cycle-limit boundary test. For every machine/limit of sets/bnd.tsv (lines i with
# i % K == PART), run both binaries with the S3 settings plus --cycle-limit L and compare all non-time columns and
# certificate lines. Output runs/bnd-PART/.
set -uo pipefail
R=$TMPWORK/m3opt2/review_cycalgo
A=$(readlink -f "$1"); B=$(readlink -f "$2"); P=${3:-0}; K=${4:-1}
O=$R/runs/${LIST:-bnd}-$P; mkdir -p "$O"; : > "$O/result.tsv"
S3="--time-limit 100000000 --space-limit 262144 --max-record-mb 512"
norm() { grep -v '^#' "$1" | grep -v $'^tm\t' | awk -F'\t' -v OFS='\t' '{$NF="T"; print}'; }
i=0
while IFS=$'\t' read -r tm lims; do
  i=$((i+1)); [ $((i % K)) = "$P" ] || continue
  echo "$tm" > "$O/m.in"
  for L in ${lims//,/ }; do
    for x in a b; do
      bin=$A; [ $x = b ] && bin=$B
      nice -n 19 "$bin" --threads 1 $S3 --cycle-limit "$L" --certs "$O/$x.certs" "$O/m.in" "$O/$x.tsv" 2>/dev/null || echo "rc $x $tm $L"
    done
    r=$(norm "$O/a.tsv" | cut -f2,8,15); st=SAME
    if ! cmp -s <(norm "$O/a.tsv") <(norm "$O/b.tsv") || ! cmp -s "$O/a.certs" "$O/b.certs"; then st=DIFF; cp "$O/a.tsv" "$O/diff-$i-$L.a"; cp "$O/b.tsv" "$O/diff-$i-$L.b"; fi
    printf '%s\t%s\t%s\t%s\n' "$tm" "$L" "$st" "$r" >> "$O/result.tsv"
  done
done < "$R/sets/${LIST:-bnd}.tsv"
echo "done $(grep -c SAME "$O/result.tsv") same $(grep -c DIFF "$O/result.tsv") diff"
