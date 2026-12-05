import csv, random, statistics as st
FULL=12_389_845
M='$WORK/tools_bb7/m3/bouncer/measure/results/'
G='$WORK/tools_bb7/m3/gpu/'
def rd(f):
    L=[l for l in open(f) if not l.startswith('#')]
    return list(csv.DictReader(L,delimiter='\t'))
S3=rd(M+'S3_all.tsv'); S3d={r['tm']:r for r in S3}
tot=sum(float(r['time_s']) for r in S3)
print('S3 total core-s',round(tot),'-> full core-h',round(tot/len(S3)*FULL/3600))
for h in ('host_c','host_b'):
    x=[float(r['time_s']) for r in S3 if r['host']==h]
    print(' host',h,len(x),'mean',round(st.mean(x),4),'-> full',round(st.mean(x)*FULL/3600))
dec=sum(r['result']=='DECIDED' for r in S3); print('S3 decided',dec,dec/len(S3),'-> full',round(dec/len(S3)*FULL))
# bpf
for f in (G+'proto/val/S3_check.tsv',G+'proto/val/S3_first.tsv'):
    B=rd(f); t=sum(float(r['t_sim'])+float(r['t_enum']) for r in B)
    print(f.split('/')[-1],'mean ms',round(t/len(B)*1e3,2),'full core-h',round(t/len(B)*FULL/3600,1),'rej frac',sum(int(r['candidates'])==0 for r in B)/len(B))
# mapping
P=rd(G+'mapping/prof_S3.tsv'); C=rd(G+'mapping/clean_S3.tsv'); Bi=rd(G+'mapping/bits_S3.tsv')
pt={r['tm']:float(r['time_s']) for r in P}; ct={r['tm']:float(r['time_s']) for r in C}; bt={r['tm']:float(r['time_s']) for r in Bi}
tms=list(pt); assert set(tms)==set(ct)
s3t={t:float(S3d[t]['time_s']) for t in tms}
print('400 sample: mean S3 recorded',round(st.mean(s3t.values()),3),'prof(orig,host_c2)',round(st.mean(pt.values()),3),'clean',round(st.mean(ct.values()),3),'bits',round(st.mean(bt.values()),3))
BF={r['tm']:int(r['candidates']) for r in rd(G+'proto/val/S3_check.tsv')}
def est(sample):
    o=sum(pt[t] for t in sample); c=sum(ct[t] for t in sample); k=sum(ct[t] for t in sample if BF[t]>0)
    s=sum(s3t[t] for t in sample)
    return c/o, k/c, c/s
r,kf,cs=est(tms); print('ratio clean/orig',round(r,4),'-> B',round(3902*r),' keepshare',round(kf,3),'B+ surv',round(3902*r*kf),' alt calib clean/S3rec',round(cs,4),'->',round(3902*cs))
random.seed(1); R=[];K=[];BP=[];CS=[]
for _ in range(4000):
    s=[random.choice(tms) for _ in tms]; a,b,c=est(s); R.append(3902*a); BP.append(3902*a*b); CS.append(3902*c)
for nm,v in (('B',R),('B+surv',BP),('B alt',CS)):
    v.sort(); print(nm,'boot 95%',round(v[100]),round(v[3900]))
# direct estimate of B with the 400 sample mean (no ratio)
print('B direct from clean mean (host_c2):',round(st.mean(ct.values())*FULL/3600))
# survivors fraction
print('S3 survivor frac (bpf cand>0)',sum(v>0 for v in BF.values())/len(BF))
