import numpy as np
L=[l.rstrip('\n').split('\t') for l in open('prof_S3.tsv') if not l.startswith('#')]; h=L[0]; L=L[1:]; ix={k:i for i,k in enumerate(h)}
g=lambda k: np.array([float(r[ix[k]]) for r in L])
t,ts,te,tp,tc,C=[g(k) for k in ('time_s','t_sim','t_enum','t_split','t_cycle','candidates')]
base=3902.4  # core-h, measure S3 full-run extrapolation
c0=C==0
def tot(x): return x.sum()
for S in (1,10,30):
  topt=ts+te+tc+tp/S
  f_all=tot(topt)/tot(t); f_pos=tot(topt[~c0])/tot(t); f_pos_nosim=tot((topt-ts)[~c0])/tot(t)
  print('split speedup %2d: CPU-only %.0f core-h | D2 (CPU reruns cand>0) %.0f | D2+ (CPU skips sim? hypothetical) %.0f'%(S,base*f_all,base*f_pos,base*f_pos_nosim))
print('frac machines cand>0 %.3f'%(~c0).mean(), 'sim share of cand0 time', tot(ts[c0])/tot(t[c0]))
print('sim-only share overall %.3f, enum %.3f'%(tot(ts)/tot(t), tot(te)/tot(t)))
