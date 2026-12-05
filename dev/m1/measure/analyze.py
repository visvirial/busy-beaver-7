#!/usr/bin/env python3
"""analyze.py classes20k.tsv run.tsv [run2.tsv ...]: status counts per growth class, Wilson 95% CI, extrapolation."""
import sys, math
from collections import Counter, defaultdict
N=12662080; NS=20000
def wilson(k,n,z=1.96):
    if n==0: return 0,0,0
    p=k/n; den=1+z*z/n; c=(p+z*z/(2*n))/den; w=z*math.sqrt(p*(1-p)/n+z*z/(4*n*n))/den
    return p,max(0,c-w),min(1,c+w)
cl={}; 
for l in open(sys.argv[1]):
    tm,c,e=l.split(); cl[tm]=c
for f in sys.argv[2:]:
    rows=[l.rstrip('\n').split('\t') for l in open(f)]
    tot=Counter(r[1] for r in rows); byc=defaultdict(Counter)
    for r in rows: byc[cl[r[0]]][r[1]]+=1
    print(f'## {f}  n={len(rows)}  {dict(tot)}')
    for c in sorted(byc):
        n=sum(byc[c].values()); k=byc[c]['TC']+byc[c]['CYCLER']; p,lo,hi=wilson(k,n)
        print(f'  {c:8s} n={n:6d} TC+CYC={k:5d} {100*p:.3f}% [{100*lo:.3f},{100*hi:.3f}]  {dict(byc[c])}')
    k=tot['TC']+tot['CYCLER']; p,lo,hi=wilson(k,NS)
    print(f'  ALL (per 20k sample): {k} = {100*p:.3f}% [{100*lo:.3f},{100*hi:.3f}] -> ~{p*N:,.0f} [{lo*N:,.0f},{hi*N:,.0f}] of {N:,}')
    p,lo,hi=wilson(k,len(rows)); print(f'  within this subset: {100*p:.3f}% [{100*lo:.3f},{100*hi:.3f}]')
