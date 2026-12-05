#!/bin/bash
# gpurun.sh: gpulin for every config, variant A (defaults, 20480 slots) and B (997 slots, 100003 steps/launch, block 32)
cd ~/bb7m1/review; mkdir -p gpu
/usr/local/cuda/bin/nvcc -O3 -arch=sm_86 -o gpulin gpulin.cu || exit 1
while read c s ms lb sp k kc; do
  ./gpulin $s.txt $ms $lb $sp $k $kc 20480 > gpu/${c}_${s}.A 2> gpu/${c}_${s}.A.log
  ./gpulin $s.txt $ms $lb $sp $k $kc 997 100003 32 > gpu/${c}_${s}.B 2> gpu/${c}_${s}.B.log
  echo "$c $s $(tail -1 gpu/${c}_${s}.A.log | cut -c1-80)"
done < configs.txt
echo ALLDONE
