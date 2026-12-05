import sys, bisect
X='dl/x/'
H={}
for l in open(X+'gpu_simmed_halters_873703/all_halts_final.txt'):
    a=l.split(); H[a[0]]=int(a[1])
st=sorted(H.values()); print('gpu halters',len(H),'min',st[0],'max',st[-1],'n<2^24',sum(1 for s in st if s<2**24))
for lo,hi in [(0,1e8),(1e8,3e8),(3e8,6e8),(6e8,2**30),(2**30,2e9),(2e9,4e9),(4e9,1e10),(1e10,1e11),(1e11,1e13)]:
    print('gpu halters in [%g,%g): %d'%(lo,hi,bisect.bisect_left(st,hi)-bisect.bisect_left(st,lo)))
h0606={l.split()[0] for l in open(X+'halters_0606.txt')}; print('0606==873703', h0606==set(H))
ours=[l.split()[0] for l in open('ours107.txt')]
pos={}; idx=[]; i=0
gh_big=[]  # indices of GPU halters with steps>3e8
gh_all=[]
inp=set()
with open(X+'h17823260/7x2_holdouts_17823260.txt') as f:
    for i,l in enumerate(f):
        t=l.split()[0]; inp.add(t)
        if t in H:
            gh_all.append(i)
            if H[t]>3e8: gh_big.append(i)
N=i+1
print('input',N,'halters subset of input', all(t in inp for t in H))
oset=set(ours)
with open(X+'h17823260/7x2_holdouts_17823260.txt') as f:
    for i,l in enumerate(f):
        t=l.split()[0]
        if t in oset: pos[t]=i
print('ours in input',len(pos))
U=set(l.split()[0] for l in open(X+'u16949557.txt'))
print('U size',len(U),'U == input - halters', U==(inp-set(H)), 'ours in U', sum(1 for t in ours if t in U))
del inp, U
for W in (512,4096,32768):
    exp=len(gh_big)/N*(2*W+1); c=[bisect.bisect_right(gh_big,p+W)-bisect.bisect_left(gh_big,p-W) for p in pos.values()]
    z=sum(1 for x in c if x==0)
    print('W=%d big(>3e8) GPU halters near ours: mean %.2f expected %.2f; windows with 0: %d/%d'%(W,sum(c)/len(c),exp,z,len(c)))
# ours sorted positions: are they spread?
ps=sorted(pos.values()); print('ours positions deciles',[ps[int(k*len(ps)/10)] for k in range(10)], 'N',N)
