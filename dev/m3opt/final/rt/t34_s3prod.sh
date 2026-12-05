#!/bin/bash
# final bouncer7 on 2 x 3000 production S3 inputs (review_b7sim tA, review_b7enum s3x) at S3 settings, 2 threads;
# compare every non-timing column (in input order) and every certificate with the production rows/certs.
cd $WORK/m3opt/final/rt; mkdir -p o
C=$WORK/m3opt/final/bin/bouncer7
R1=$WORK/m3opt/review_b7sim/tA; R2=$WORK/m3opt/review_b7enum/in
for x in tA s3x; do
  if [ $x = tA ]; then IN=$R1/in.txt; PT=$R1/prod.tsv; PC=$R1/prod.certs; else IN=$R2/s3x.in; PT=$R2/s3x.prod.tsv; PC=o/s3x.prod.certs
    python3 -I - $IN > $PC <<'PY'
import sys
S=set(l.split()[0] for l in open(sys.argv[1]))
for i in range(500,1000):
    for l in open(f'$WORK/tools_bb7/m3/run/results/s{i:04d}/s3/dec.certs'):
        if l.split(' ',1)[0] in S: sys.stdout.write(l)
PY
  fi
  /usr/bin/time -f '%e %U %S %M' -o o/$x.time $C --threads 2 --time-limit 100000000 --space-limit 262144 --max-record-mb 512 --certs o/$x.c.certs $IN o/$x.c.tsv 2> o/$x.c.err
  python3 -I - $IN $PT $PC o/$x.c.tsv o/$x.c.certs $x <<'PY'
import sys
inp,pt,pc,ct,cc,name=sys.argv[1:]
sel=[l.split()[0] for l in open(inp)]
prod={}
for l in open(pt):
    f=l.rstrip('\n').split('\t'); prod[f[0]]=f
cand=[l.rstrip('\n').split('\t') for l in open(ct) if not l.startswith('#') and not l.startswith('tm\t')]
assert [r[0] for r in cand]==sel, 'order differs'
bad=sum(1 for c in cand if prod[c[0]][:19]!=c[:19])
P={l.split(' ',1)[0]:l for l in open(pc)}; C=open(cc).readlines()
cbad=sum(1 for l in C if P.get(l.split(' ',1)[0])!=l)+abs(len(C)-len(P))
dec=sum(1 for c in cand if c[1]=='DECIDED')
tp=sum(float(prod[c[0]][19]) for c in cand); tc=sum(float(c[19]) for c in cand)
print(f"{name}: rows {len(cand)} tsv_mismatch {bad} certs {len(C)}/{len(P)} cert_mismatch {cbad} DECIDED {dec} sum_time cand {tc:.0f}s prod {tp:.0f}s ratio {tc/tp:.3f} -> {'PASS' if bad==0 and cbad==0 else 'FAIL'}")
PY
done
echo T34_DONE
