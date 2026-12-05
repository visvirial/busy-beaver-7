# S3 result × full-sweep rate of the QUAD side / kind of the other side
import sys
from collections import Counter,defaultdict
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
    k,P,C,g,fb,sh=x.split(','); f,b=map(int,fb.split('/')); return k,int(P),g,f,b,sh
def fullcat(f,b):
    if b<8: return 'nb<8'
    r=f/b
    return 'full>=90%' if r>=.9 else 'full0' if f==0 else 'mixed'
tab=defaultdict(Counter)
for tm,e in emp.items():
    c=e[1].split('_')[0]
    R=side(e[4]); L=side(e[5])
    sides=[R,L]
    q=[s for s in sides if s[0]=='QUAD']
    if c in('B1','B2'):
        # the most full QUAD side
        best=max(q,key=lambda s:(s[3]/max(s[4],1)))
        o=[s for s in sides if s is not best][0]
        oth='QUAD' if o[0]=='QUAD' else ('frozen' if o[2]=='frozen' else o[2])
        key=(c,fullcat(best[3],best[4]),oth)
    else:
        best=max(sides,key=lambda s:(s[3]/max(s[4],1)))
        key=(c,fullcat(best[3],best[4]),'-')
    tab[key][s3[tm][3]]+=1
print('class\tfullcat(QUAD side)\tother side\tn\tdecided\trate')
for k in sorted(tab):
    if k[0] not in ('B1','B2','C2a','C2b','C1','D1','D2'): continue
    n=sum(tab[k].values()); d=tab[k]['DECIDED']
    print(*k,n,d,f'{100*d/n:.1f}%',sep='\t')
