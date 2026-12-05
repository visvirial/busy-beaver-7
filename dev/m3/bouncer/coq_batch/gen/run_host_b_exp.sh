#!/bin/bash
# Measurement experiment on host_b (2026-12-01). Run in ~/m3cb. 6 in parallel, each job in a MemoryMax=3G scope.
# spec = "<checker> <N> <pa>"   (pa: each = Print Assumptions per lemma, all = once at the end of the file)
set -e
cd ~/m3cb
C=$HOME/.opam/default/bin/coqc
for spec in "t72 30 each" "vm 30 each" "t72 10 each" "t72 100 each" "t72 100 all" "t72 1 each"; do
  set -- $spec; ck=$1; n=$2; pa=$3
  d=exp/${ck}_n${n}_$pa
  rm -rf $d; mkdir -p $d
  python3 gen/bbatch.py gen S3_decided.certs $d/v --n $n --checker $ck --pa $pa
  /usr/bin/time -f "%e" -o $d/total_wall.txt python3 gen/bbatch.py run $d/v $d/r --jobs 6 --mem 3G --timeout 3600 --coqc $C --lib $HOME/m3cb/lib
  python3 gen/bbatch.py check $d/v $d/r S3_decided.certs > $d/check.txt 2>&1 || true
  echo "$spec done $(date)" >> exp/progress.txt
done
echo ALLDONE >> exp/progress.txt
