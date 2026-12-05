import sys, numpy as np
L=[l.rstrip('\n').split('\t') for l in open(sys.argv[1]) if not l.startswith('#')]; h=L[0]; L=L[1:]; ix={k:i for i,k in enumerate(h)}
g=lambda k: np.array([float(r[ix[k]]) for r in L])
t,ts,te,tp,tc,R,C,st=[g(k) for k in ('time_s','t_sim','t_enum','t_split','t_cycle','records','candidates','sim_steps')]
print('n',len(t),'mean total %.3f'%t.mean())
for nm,x in (('sim',ts),('enum',te),('split',tp),('cycle',tc)): print('%-6s mean %.3f share %.3f p50 %.3f p99 %.3f'%(nm,x.mean(),x.sum()/t.sum(),np.median(x),np.percentile(x,99)))
print('sim steps/s (aggregate) %.3g'%(st.sum()/ts.sum()))
for lo,hi in [(0,1e3),(1e3,1e4),(1e4,4e4)]:
  m=(R>=lo)&(R<hi); print('R[%g,%g) n %d sim rate %.3g  sim mean %.3f total mean %.3f'%(lo,hi,m.sum(),st[m].sum()/ts[m].sum(),ts[m].mean(),t[m].mean()))
dec=np.array([r[ix['result']]=='DECIDED' for r in L]); print('decided',dec.sum(),'time share %.3f'%(t[dec].sum()/t.sum()))
m=C==0; print('cand0 n',m.sum(),'time share %.3f'%(t[m].sum()/t.sum()))
m=C>=1e5; print('cand>=1e5 n',m.sum(),'time share %.3f'%(t[m].sum()/t.sum()), 'enum share in them %.3f split %.3f'%(te[m].sum()/t[m].sum(), tp[m].sum()/t[m].sum()))
