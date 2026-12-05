#!/bin/bash
# cmp.sh NAME "ARGS" INPUT : run base and cand (1 thread each, concurrently), compare with timing cols blanked
D=$WORK/m3opt/review_bpf; N=$1; A=$2; I=$3; T=${4:-1}
cd $D
./scope.sh bash -c "/usr/bin/time -f '%e %U' -o out/$N.base.time bin/base --threads 1 $A $I out/$N.base.tsv 2>/dev/null & /usr/bin/time -f '%e %U' -o out/$N.cand.time bin/cand --threads $T $A $I out/$N.cand.tsv 2>/dev/null & wait"
if cmp -s <(../base/norm.sh out/$N.base.tsv) <(../base/norm.sh out/$N.cand.tsv); then r=SAME; else r=DIFF; fi
n=$(grep -vc -e '^#' -e '^tm' out/$N.base.tsv)
echo -e "$N\t$r\trows=$n\tbase_user=$(cut -d' ' -f2 out/$N.base.time)\tcand_user=$(cut -d' ' -f2 out/$N.cand.time)\t$A" | tee -a results.tsv
