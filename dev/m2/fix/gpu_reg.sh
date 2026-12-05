#!/bin/bash
# gpu_reg.sh: for every config: new gpulin A (defaults, stdout), new gpulin B (997 slots, 100003 steps/launch, block 32,
# chunk mode -c 1000 -n 3 -o, then concatenated), M1 binary (gpulin_m1, 12288 slots as in M1 default... capped by memory)
G=~/bb7m1/gpulin; W=$SCRATCH/bb7m2/fix; cd $W; mkdir -p gpu
while read t f ms lb sp k kc; do
  $G/gpulin $G/$f $ms $lb $sp $k $kc > gpu/$t.A 2> gpu/$t.A.log
  rm -rf gpu/$t.Bdir; mkdir -p gpu/$t.Bdir
  $G/gpulin -o gpu/$t.Bdir -c 1000 -n 3 $G/$f $ms $lb $sp $k $kc 997 100003 32 2> gpu/$t.B.log
  cat gpu/$t.Bdir/chunk_*.tsv > gpu/$t.B
  m1slots=20480; [ $sp -ge 1048576 ] && m1slots=16384
  $G/gpulin_m1 $G/$f $ms $lb $sp $k $kc $m1slots > gpu/$t.M1 2> gpu/$t.M1.log
  echo "$t $(tail -1 gpu/$t.A.log | cut -c1-200)"
done < $G/configs.txt
echo GPU_ALLDONE
