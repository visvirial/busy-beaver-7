#!/bin/bash
# run_one.sh COQLIB file.v -> prints "file eval_s refl_s qed_s total_s maxrss_kb exit"
export PATH=${COQBIN:-$HOME/.opam/bb/bin}:$PATH; lib=$1; f=$2; b=${f%.v}
/usr/bin/time -f "%e %M %x" -o $b.time timeout ${COQTIMEOUT:-3600} coqc -Q $lib BusyCoq $f > $b.log 2>&1
read tot rss ex < <(tail -1 $b.time)
ts=($(grep -o "Finished transaction in [0-9.]* secs" $b.log | awk '{print $4}'))
echo -e "$(basename $b)\t${ts[0]:--}\t${ts[1]:--}\t${ts[2]:--}\t${ts[3]:--}\t${ts[4]:--}\t$tot\t$rss\t$ex"
