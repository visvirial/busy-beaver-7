#!/bin/bash
# setup.sh: build gpulin (sm_89), certcheck, hsim on a Vast instance under /root/m2 (sources uploaded to /root/m2/src)
set -eu
M=/root/m2; mkdir -p $M/bin $M/in $M/sess $M/v $M/ready
cd $M/src
md5sum -c MD5SUMS
nvcc -O3 -arch=sm_89 -o $M/bin/gpulin gpulin.cu
# same flags as on host_a (m2run: gcc -O2)
gcc -O2 -o $M/bin/certcheck certcheck.c
gcc -O2 -o $M/bin/hsim hsim.c
cp verify_batch.sh sess.sh verifier.sh $M/bin/; chmod +x $M/bin/*.sh
echo BUILD_OK
