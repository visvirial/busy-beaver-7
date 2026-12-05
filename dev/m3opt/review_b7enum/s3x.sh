#!/bin/bash
# candidate on 3000 production S3 survivors from shards s0500-s0999 (production settings); compare with production rows/certs
cd $WORK/m3opt/review_b7enum
C=./b7cand; N=$WORK/m3opt/base/norm.sh
/usr/bin/time -f %e,%U,%S -o in/s3x.c.time $C --threads 2 --time-limit 100000000 --space-limit 262144 --max-record-mb 512 --certs in/s3x.c.certs in/s3x.in in/s3x.c.tsv 2> in/s3x.c.err
echo "rc=$?"
python3 - <<'PY'
import gzip
sel=[l.split()[0] for l in open('in/s3x.in')]
S=set(sel)
pc={}
for i in range(500,1000):
    for l in open(f'$WORK/tools_bb7/m3/run/results/s{i:04d}/s3/dec.certs'):
        t=l.split(' ',1)[0]
        if t in S: pc[t]=l
prod=[l.rstrip('\n').split('\t') for l in open('in/s3x.prod.tsv')]
cand=[l.rstrip('\n').split('\t') for l in open('in/s3x.c.tsv') if not l.startswith('#') and not l.startswith('tm\t')]
assert [r[0] for r in cand]==sel, 'order/rows differ'
bad=[(p,c) for p,c in zip(prod,cand) if p[:19]!=c[:19]]
print('rows',len(cand),'tsv mismatches',len(bad))
for p,c in bad[:5]: print('P',p[:19]); print('C',c[:19])
cc=open('in/s3x.c.certs').readlines()
print('cert lines cand',len(cc),'prod',len(pc),'mismatch',sum(1 for l in cc if pc.get(l.split(' ',1)[0])!=l), 'decided rows', sum(1 for r in cand if r[1]=='DECIDED'))
ts=sum(float(p[19]) for p in prod); tc=sum(float(c[19]) for c in cand)
print('sum time_s prod %.1f cand %.1f ratio %.3f (not same load)'%(ts,tc,tc/ts))
PY
echo S3X_DONE
