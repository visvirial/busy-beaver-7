import sys,re
from collections import Counter,defaultdict
E='$WORK/tools_bb7/m3/empirical/classes_residual.tsv'
S='$WORK/tools_bb7/m3/bouncer/measure/results/S3_all.tsv'
emp={}
for l in open(E):
    if l[0]=='#': continue
    r=l.rstrip('\n').split('\t')
    R=r[4].split(','); L=r[5].split(',')
    emp[r[0]]=dict(cls=r[1].split('_')[0],R=R,L=L,lit=int(r[7]),reps=int(r[8]),span=int(r[3]))
s3={}
hdr=None
for l in open(S):
    r=l.rstrip('\n').split('\t')
    if hdr is None: hdr=r; continue
    s3[r[0]]=dict(zip(hdr,r))
def mode(d):
    if d['result']=='DECIDED': return 'DECIDED'
    c=int(d['candidates']); s=int(d['split_ok'])
    tag='RM' if d['reason']=='RecordMemory' else 'OT' if d['reason']=='OutOfTime' else d['reason']
    if c==0: return tag+':noprog'
    if s==0: return tag+':splitfail'
    return tag+':cyclefail'
tab=defaultdict(Counter)
for tm,d in s3.items():
    tab[d['class']][mode(d)]+=1
modes=sorted({m for c in tab.values() for m in c})
print('class\tn\t'+'\t'.join(modes))
for c in ['B1','B2','C2a','C2b','C1','D1','D2','E1','E2','F1','F2','G1','G2','A','Z']:
    n=sum(tab[c].values()); print(c,n,*[tab[c][m] for m in modes],sep='\t')
# B1/B2 by side config
print()
t2=defaultdict(Counter)
for tm,e in emp.items():
    if e['cls'] not in ('B1','B2'): continue
    R,L=e['R'],e['L']
    # which side QUAD
    def sd(X): return X[0]+'/'+X[3]+('/s' if X[5]=='1' else '')
    q=[X for X in (R,L) if X[0]=='QUAD']
    o=[X for X in (R,L) if X[0]!='QUAD']
    key=('QUADx2' if len(q)==2 else 'QUAD+'+o[0][0]+'/'+o[0][3])
    t2[e['cls']+' '+key][mode(s3[tm])]+=1
for k in sorted(t2,key=lambda k:-sum(t2[k].values())):
    n=sum(t2[k].values()); print(k,n,dict(t2[k]))
