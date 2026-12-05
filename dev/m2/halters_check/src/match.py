# independent matcher: query TMs expanded to all 720 state permutations (A fixed) x mirror; list entries normalised
# (any transition whose next state is not A..G -> '---'). usage: match.py queries.txt listdir... ; prints hits
import sys, itertools, os, random
def parse(s):
    s=s.split()[0]; rows=s.split('_'); out=[]
    for r in rows:
        t=[]
        for b in (0,1):
            x=r[3*b:3*b+3]
            if len(x)<3 or x[2] not in 'ABCDEFG' or x[0] not in '01' or x[1] not in 'LR': t.append(None)
            else: t.append((x[0],x[1],'ABCDEFG'.index(x[2])))
        out.append(t)
    return out
def fmt(m): return '_'.join(''.join('---' if x is None else x[0]+x[1]+'ABCDEFG'[x[2]] for x in r) for r in m)
def norm(s):
    m=parse(s); return fmt(m) if len(m)==7 else None
def variants(s):
    m=parse(s); n=len(m); vs=set()
    for perm in itertools.permutations(range(1,n)):
        p=[0]+list(perm)  # old state i -> new name p[i]
        for mir in (0,1):
            new=[None]*n
            for i in range(n):
                new[p[i]]=[None if x is None else (x[0], ('R' if x[1]=='L' else 'L') if mir else x[1], p[x[2]]) for x in m[i]]
            vs.add(fmt(new))
    return vs
if __name__=='__main__':
    qs=[l.split()[0] for l in open(sys.argv[1]) if l.strip()]
    V={}
    for q in qs:
        for v in variants(q): V.setdefault(v,set()).add(q)
    print('#queries',len(qs),'variants',len(V),file=sys.stderr)
    for path in sys.argv[2:]:
        n=0; hits=set()
        with open(path,errors='replace') as f:
            for l in f:
                if not l.strip(): continue
                n+=1; k=norm(l)
                if k in V:
                    for q in V[k]: hits.add(q); print(os.path.basename(path), q, l.split()[0], sep='\t')
        print('#LIST',os.path.basename(path),n,'queries_hit',len(hits),file=sys.stderr)
