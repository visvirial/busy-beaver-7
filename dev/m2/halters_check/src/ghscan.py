import sys, os, re, gzip
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import match
T=r'(?:[01][LR][A-Z]|-{3})'
R=re.compile((T+T+'_')*6+T+T)
qs=[l.split()[0] for l in open(sys.argv[1])]
V={}
for q in qs:
    for v in match.variants(q): V.setdefault(v,set()).add(q)
seen=set(); hits=[]
for root in sys.argv[2:]:
  for dp,dn,fn in os.walk(root):
    if '.git' in dp.split(os.sep): continue
    for f in fn:
        p=os.path.join(dp,f)
        try:
            if os.path.getsize(p)>500e6: continue
            data=(gzip.open(p).read() if f.endswith('.gz') else open(p,'rb').read()).decode('latin1')
        except Exception as e: continue
        for m in R.findall(data):
            k=match.norm(m)
            if k is None: continue
            seen.add(k)
            if k in V: hits.append((p,m,sorted(V[k])))
print('distinct 7-state strings',len(seen),file=sys.stderr)
for h in hits: print(*h,sep='\t')
print('hits',len(hits),file=sys.stderr)
