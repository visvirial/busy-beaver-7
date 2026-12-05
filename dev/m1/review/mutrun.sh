#!/bin/bash
# mutrun.sh: build deliberately broken gpulin variants, run them, certcheck their TC/CYCLER claims
cd ~/bb7m1/review; mkdir -p mutout; gcc -O2 -o certcheck certcheck.c
for m in mA mB mC mD mE mF; do
  /usr/local/cuda/bin/nvcc -O3 -arch=sm_86 -o mut/$m mut/$m.cu || continue
  for cs in "C1 tcmut 33554432 16777216 65536 1024 4096" "C4 syn20k 1048576 1048576 192 64 128" "C4 tcmut 1048576 1048576 192 64 128" "C6 syn20k 262144 262144 64 64 128"; do
    set -- $cs
    ./mut/$m $2.txt $3 $4 $5 $6 $7 20480 > mutout/${m}_$1_$2 2>/dev/null
    awk -F'\t' '$2=="TC"||$2=="CYCLER"{print $1, $4, $5, $6}' mutout/${m}_$1_$2 > mutout/${m}_$1_$2.cert
    ./certcheck < mutout/${m}_$1_$2.cert | tail -1 > mutout/${m}_$1_$2.chk
    echo "$m $1 $2 $(cat mutout/${m}_$1_$2.chk)"
  done
done
echo ALLDONE
