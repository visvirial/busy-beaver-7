import re,sys,glob,random
R='$WORK/tools_bb7/m3/run/results/'
rows=[]
for s in ['s%04d'%i for i in range(0,1000,20)]:
    q={}
    for l in open(R+s+'/s3/lemmas.tsv'):
        x=l.rstrip('\n').split('\t')
        if x[1]=='OK': q[x[0]]=float(x[3])
    for l in open(R+s+'/s3/dec.certs'):
        m=re.match(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$",l.strip())
        tm=m.group(1); n0=int(m.group(3)); n1=int(m.group(4))
        sp=m.group(5).count('('); sh=m.group(6).count('(')
        shsum=sum(int(b) for a,b in re.findall(r"\((\d+), (\d+)\)",m.group(6)))
        rows.append((q[tm],n0,n1,sp,sh,shsum,len(l)))
import numpy as np
A=np.array(rows,dtype=float)
y=A[:,0]
for name,X in [('n0+n1',np.c_[np.ones(len(A)),A[:,1],A[:,2]]),('full',np.c_[np.ones(len(A)),A[:,1],A[:,2],A[:,4],A[:,5],A[:,6]])]:
    c,*_=np.linalg.lstsq(X,y,rcond=None)
    p=X@c
    print(name,c,'tot',y.sum(),p.sum(),'rel err median',np.median(np.abs(p-y)/y))
print('n',len(A),'mean qed',y.mean(),'max',y.max(),'maxlen',A[:,6].max())
print(np.percentile(y,[50,90,99,99.9]))
