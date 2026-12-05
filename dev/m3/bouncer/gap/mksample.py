# Stratified sample: split the bouncer-candidate classes among S3 UNDECIDED into 5 strata (fixed seed)
import random
from collections import defaultdict
E='$WORK/tools_bb7/m3/empirical/classes_residual.tsv'
S='$WORK/tools_bb7/m3/bouncer/measure/results/S3_all.tsv'
emp={}
for l in open(E):
    if l[0]=='#': continue
    r=l.rstrip('\n').split('\t'); emp[r[0]]=r
s3={}
for l in open(S):
    r=l.rstrip('\n').split('\t'); s3[r[0]]=r
def side(x):
    k,P,C,g,fb,sh=x.split(','); f,b=map(int,fb.split('/')); return k,int(P),g,f,b
def stratum(e):
    c=e[1].split('_')[0]
    if c in('C2a','C2b'): return c
    if c not in('B1','B2'): return None
    R=side(e[4]); L=side(e[5]); q=[s for s in (R,L) if s[0]=='QUAD']
    best=max(q,key=lambda s:s[3]/max(s[4],1)); o=L if best is R else R
    if o[0]=='QUAD' or o[2] in('sqrt','mid','linear'): return 'Bboth'
    if o[2]=='frozen': return 'Bfroz'
    return 'Bhyb'   # other side log / subsqrt
pop=defaultdict(list); tot=defaultdict(int); dec=defaultdict(int)
for tm,e in emp.items():
    s=stratum(e)
    if s is None: continue
    tot[s]+=1
    if s3[tm][3]=='DECIDED': dec[s]+=1
    else: pop[s].append(tm)
want={'Bboth':60,'Bfroz':60,'Bhyb':60,'C2a':50,'C2b':50}
rng=random.Random(20261201)
with open('strata.tsv','w') as f:
    f.write('#stratum\tn_class\tS3_decided\tundecided\tsampled\n')
    for s in want: f.write(f'{s}\t{tot[s]}\t{dec[s]}\t{len(pop[s])}\t{want[s]}\n')
with open('sample.tsv','w') as f, open('sample_tm.txt','w') as g:
    for s in want:
        for tm in rng.sample(sorted(pop[s]),want[s]):
            f.write(f'{tm}\t{s}\t{emp[tm][1].split("_")[0]}\n'); g.write(tm+'\n')
