import numpy as np
def load(f):
  L=[l.rstrip('\n').split('\t') for l in open(f) if not l.startswith('#')]; h=L[0]; L=L[1:]; ix={k:i for i,k in enumerate(h)}
  d={k:np.array([float(r[ix[k]]) for r in L]) for k in ('time_s','t_sim','t_enum','t_split','t_cycle','candidates','records')}
  d['tm']=[r[0] for r in L]; return d
o=load('prof_S3.tsv'); b=load('bits_S3.tsv')
assert o['tm']==b['tm']
base=3902.4; scale=base/o['time_s'].sum()   # core-h per sample-second (calibrated to full S3 run)
def ch(x): return x.sum()*scale
pos=b['candidates']>0
print('orig CPU-only           %6.0f core-h'%ch(o['time_s']))
print('bits CPU-only           %6.0f core-h  (x%.2f)'%(ch(b['time_s']), o['time_s'].sum()/b['time_s'].sum()))
print('  shares sim %.3f enum %.3f split %.3f cycle %.3f'%tuple(b[k].sum()/b['time_s'].sum() for k in ('t_sim','t_enum','t_split','t_cycle')))
print('D2: GPU sim+enum, CPU full rerun of cand>0: %6.0f core-h (machines %.3f)'%(ch(b['time_s'][pos]), pos.mean()))
print('D2 on orig CPU code:                         %6.0f'%ch(o['time_s'][pos]))
print('D2x: GPU sim+enum+cand list, CPU sim+split+cycle of cand>0: %6.0f'%ch((b['t_sim']+b['t_split']+b['t_cycle'])[pos]))
print('lower bound (CPU only split+cycle):     %6.0f'%ch(b['t_split']+b['t_cycle']))
print('sim-only CPU part (all machines)       %6.0f'%ch(b['t_sim']))
print('enum part                              %6.0f'%ch(b['t_enum']))
