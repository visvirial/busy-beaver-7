#!/bin/bash
# setup2.sh: build gpulin (sm_89) under /root/m2 on a Vast 4090 (source uploaded to /root/m2/src/gpulin.cu)
set -eu
mkdir -p /root/m2/bin /root/ext/chunks; cd /root/m2/src
echo "755907c0a54e288c06a8b714b1214f3d  gpulin.cu" | md5sum -c
nvcc -O3 -arch=sm_89 -o /root/m2/bin/gpulin gpulin.cu
nvidia-smi --query-gpu=name,memory.total,pcie.link.gen.current,pcie.link.width.current --format=csv,noheader
echo BUILD_OK
