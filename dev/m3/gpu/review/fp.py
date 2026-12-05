import sys
def recs(tm,T):
    g=tm.split('_'); tr={}
    for i,s in enumerate(g):
        for r in (0,1):
            c=s[3*r:3*r+3]; tr[(i,r)]=None if c[2] in '-ZH' else (int(c[0]),1 if c[1]=='R' else -1,ord(c[2])-65)
    N=1<<14; tape=bytearray(N); pos=N//2; q=0; L=R=pos; out=[]
    for t in range(1,T+1):
        a=tr[(q,tape[pos])]
        if a is None: break
        tape[pos]=a[0]; pos+=a[1]; q=a[2]
        if pos>R: out.append((t,q,1)); R=pos
        elif pos<L: out.append((t,q,0)); L=pos
    return out
def fp(rec):
    n=len(rec); c=0
    for k in range(1,n//3+1):
        for i0 in range(k):
            i=i0
            while i+3*k<n:
                st=rec[i][1:]; seq=[]
                j=i
                while j<n and rec[j][1:]==st: seq.append(rec[j][0]); j+=k
                d1=[b-a for a,b in zip(seq,seq[1:])]; d2=[b-a for a,b in zip(d1,d1[1:])]
                if not d2: i+=k; continue
                L=0
                for x in d2[1:]:
                    if x==d2[0]: L+=1
                    else: break
                if L>0 and i+(L+3)*k>=n: c+=1; break
                i+=k*(L+1)
    return c
for line in open(sys.argv[1]):
    tm,nrec,steps=line.split()
    r=recs(tm,int(steps)); r=r[:int(nrec)]
    print(tm,len(r),fp(r))
