#!/bin/bash
set -e
cd ~/m3cb
C=$HOME/.opam/default/bin/coqc
for spec in "t72 30 all"; do
  set -- $spec; ck=$1; n=$2; pa=$3
  d=exp/${ck}_n${n}_$pa
  rm -rf $d; mkdir -p $d
  python3 gen/bbatch.py gen S3_decided.certs $d/v --n $n --checker $ck --pa $pa
  /usr/bin/time -f "%e" -o $d/total_wall.txt python3 gen/bbatch.py run $d/v $d/r --jobs 6 --mem 3G --timeout 3600 --coqc $C --lib $HOME/m3cb/lib
  python3 gen/bbatch.py check $d/v $d/r S3_decided.certs > $d/check.txt 2>&1 || true
  echo "$spec done $(date)" >> exp/progress.txt
done
echo EXTRADONE >> exp/progress.txt
