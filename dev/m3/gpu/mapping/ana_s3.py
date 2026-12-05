import sys, numpy as np, collections
rows=[l.rstrip('\n').split('\t') for l in open(sys.argv[1])]
h=rows[0]; rows=rows[1:]
ix={k:i for i,k in enumerate(h)}
def col(k,f=float): return np.array([f(r[ix[k]]) if r[ix[k]] not in ('-','') else np.nan for r in rows])
t=col('time_s'); R=col('records'); C=col('candidates'); S=col('split_ok'); st=col('sim_steps')
host=np.array([r[ix['host']] for r in rows]); res=np.array([r[ix['result']]+':'+r[ix['reason']] for r in rows])
print('n',len(t),'sum time core-h',t.sum()/3600)
for hs in ('host_c','host_b'):
  m=host==hs; print(hs, m.sum(), 'mean', t[m].mean())
print('records pct', np.percentile(R,[10,50,90,99,100]))
print('candidates pct', np.percentile(C,[10,50,90,99,100]))
print('sim_steps<1e8:', (st<1e8).sum())
for k,v in collections.Counter(res).items(): m=res==k; print(k,v,'time share %.3f'%(t[m].sum()/t.sum()), 'mean %.3f'%t[m].mean())
# time share by records bucket
for lo,hi in [(0,1e3),(1e3,1e4),(1e4,3e4),(3e4,1e5),(1e5,1e9)]:
  m=(R>=lo)&(R<hi); print('R in [%g,%g)'%(lo,hi), m.sum(), 'time share %.3f'%(t[m].sum()/t.sum()), 'mean %.3f'%(t[m].mean() if m.sum() else 0), 'decided', (res[m]=='DECIDED:-').sum())
for lo,hi in [(0,1),(1,100),(100,1e4),(1e4,1e5),(1e5,1e9)]:
  m=(C>=lo)&(C<hi); print('cand in [%g,%g)'%(lo,hi), m.sum(), 'time share %.3f'%(t[m].sum()/t.sum()), 'mean %.3f'%(t[m].mean() if m.sum() else 0), 'decided', (res[m]=='DECIDED:-').sum())
# least squares t = a + b*1e8steps(const) + c R^2 + d C
m=host=='host_c'
X=np.c_[np.ones(m.sum()), (R[m]/1e4)**2, C[m]/1e5, S[m]]
co,*_=np.linalg.lstsq(X,t[m],rcond=None); print('fit host_c t = %.3f + %.4f*(R/1e4)^2 + %.4f*(C/1e5) + %.4f*split_ok'%tuple(co))
pred=X@co; print('fit R2', 1-((t[m]-pred)**2).sum()/((t[m]-t[m].mean())**2).sum())
dm=res=='DECIDED:-'; print('decided records pct', np.percentile(R[dm],[50,90,99,100]), 'cand pct', np.percentile(C[dm],[50,90,99,100]))
