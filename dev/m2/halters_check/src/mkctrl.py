# pick N random entries from a list and emit a randomly permuted / mirrored copy with halts written as 1RZ
import sys, random
sys.path.insert(0, sys.argv[4]); import match
random.seed(int(sys.argv[3])); L=[l.split()[0] for l in open(sys.argv[1]) if l.strip()]
for s in random.sample(L,int(sys.argv[2])):
    m=match.parse(s); n=len(m); p=[0]+random.sample(range(1,n),n-1); mir=1
    new=[None]*n
    for i in range(n): new[p[i]]=[None if x is None else (x[0],'R' if x[1]=='L' else 'L',p[x[2]]) for x in m[i]]
    t=match.fmt(new).replace('---','1RZ')
    print(t, s, sep='\t')
