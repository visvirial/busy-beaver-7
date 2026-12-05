#!/bin/bash
# check_reg.sh: after gpu_reg.sh and cpu_reg.sh. Byte compare (A, B vs linref3), M1 -> M2 monotonicity,
# certcheck of every distinct TC/CYCLER certificate, independent halt check (hsim) of every HALT.
G=~/bb7m1/gpulin; W=$SCRATCH/bb7m2/fix; cd $W; mkdir -p chk
gcc -O2 -o chk/certcheck $G/certcheck.c; gcc -O2 -o chk/hsim $G/hsim.c
while read t f ms lb sp k kc; do
  ca=$(cmp -s cpu/$t.cpu gpu/$t.A && echo same || echo DIFF); cb=$(cmp -s cpu/$t.cpu gpu/$t.B && echo same || echo DIFF)
  echo "== $t A:$ca B:$cb rows $(wc -l < gpu/$t.A) | $(cut -f2 gpu/$t.A | sort | uniq -c | tr -s ' \n' ' ')| M1: $(cut -f2 gpu/$t.M1 | sort | uniq -c | tr -s ' \n' ' ')"
  python3 $G/cmp_m1.py gpu/$t.M1 gpu/$t.A
  awk -F'\t' '$2=="TC"||$2=="CYCLER"{print $1, $4, $5, $6}' gpu/$t.A > chk/$t.cert
  awk -F'\t' '$2=="HALT"{print $1, $3}' gpu/$t.A > chk/$t.halt
done < $G/configs.txt
cat chk/*.cert | sort -u > chk/all.cert; split -n l/24 -d chk/all.cert chk/cp_
for p in chk/cp_??; do (ulimit -v 6000000; chk/certcheck < $p > $p.out) & done; wait
cat chk/cp_??.out | grep -v summary > chk/all.certout; rm chk/cp_*
echo "certs $(wc -l < chk/all.cert): OK $(grep -c '^OK' chk/all.certout) BAD $(grep -c '^BAD' chk/all.certout)"
cat chk/*.halt | sort -u > chk/all.halt; split -n l/24 -d chk/all.halt chk/hp_
for p in chk/hp_??; do (ulimit -v 6000000; awk '{print $1}' $p | chk/hsim 300000000 > $p.out) & done; wait
cat chk/hp_??.out > chk/all.hsim; rm chk/hp_*
awk 'NR==FNR{h[$1]=$2" "$3; next} {if(h[$1]=="HALT "$2) ok++; else {bad++; print "HALTBAD", $0, h[$1]}} END{print "halts ok", ok+0, "bad", bad+0}' chk/all.hsim chk/all.halt
echo CHECK_ALLDONE
