#!/bin/bash
# check.sh (host_a, after ref/ is copied from host_b): byte compare + certcheck + independent halt check
cd ~/bb7m1/review; gcc -O2 -o certcheck certcheck.c; gcc -O2 -o hsim hsim.c; mkdir -p chk
while read c s ms lb sp k kc; do
  t=${c}_${s}
  ca=$(cmp -s ref/$t.cpu gpu/$t.A && echo same || echo DIFF); cb=$(cmp -s ref/$t.cpu gpu/$t.B && echo same || echo DIFF)
  awk -F'\t' '$2=="TC"||$2=="CYCLER"{print $1, $4, $5, $6}' gpu/$t.A > chk/$t.cert
  awk -F'\t' '$2=="HALT"{print $1, $3}' gpu/$t.A > chk/$t.halt
  echo "$t A:$ca B:$cb $(cut -f2 gpu/$t.A | sort | uniq -c | tr -s ' \n' ' ')"
done < configs.txt
# certificates: 14 parallel jobs over all distinct certs
cat chk/*.cert | sort -u > chk/all.cert; split -n l/14 -d chk/all.cert chk/cp_
for p in chk/cp_??; do ./certcheck < $p > $p.out & done; wait
cat chk/cp_??.out | grep -v summary > chk/all.certout; rm chk/cp_*
echo "certs $(wc -l < chk/all.cert): OK $(grep -c '^OK' chk/all.certout) BAD $(grep -c '^BAD' chk/all.certout)"
# halts: independent simulation must halt at exactly the reported step
cat chk/*.halt | sort -u > chk/all.halt
awk '{print $1}' chk/all.halt | ./hsim 600000000 > chk/all.hsim
join <(sort chk/all.halt) <(awk '{print $1, $2, $3}' chk/all.hsim | sort) | awk '{if($3=="HALT"&&$2==$4)ok++; else {bad++; print "HALTBAD", $0}} END{print "halts ok", ok+0, "bad", bad+0}'
echo ALLDONE
