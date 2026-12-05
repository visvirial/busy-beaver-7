import gzip, random, sys
random.seed(20261204)
rows=[]
for i in range(500,1000):
    f=f'$WORK/tools_bb7/m3/run/results/s{i:04d}/s3/dec.tsv.gz'
    for l in gzip.open(f,'rt'):
        if l.startswith('#') or l.startswith('tm\t'): continue
        c=l.rstrip('\n').split('\t')
        rows.append((c, f))
print('total', len(rows), file=sys.stderr)
T=lambda c: float(c[19])
dec=[r for r in rows if r[0][1]=='DECIDED' and T(r[0])<20]
cyc=[r for r in rows if r[0][18] not in ('-','0','1') and int(r[0][18])>1 and T(r[0])<30]
hic=sorted([r for r in rows if T(r[0])<20], key=lambda r:-int(r[0][17]))[:200]
rm=[r for r in rows if r[0][7]=='RecordMemory' and T(r[0])<10]
uni=[r for r in rows if T(r[0])<15]
print('dec',len(dec),'cyc',len(cyc),'rm',len(rm), file=sys.stderr)
sel={}
for pool,n in ((dec,900),(cyc,400),(hic,200),(rm,100),(uni,1400)):
    for r in random.sample(pool,min(n,len(pool))): sel.setdefault(r[0][0], r[0])
with open('in/s3x.in','w') as f:
    for tm in sel: f.write(tm+'\n')
with open('in/s3x.prod.tsv','w') as f:
    for tm,c in sel.items(): f.write('\t'.join(c)+'\n')
print('selected',len(sel),'est base s',sum(T(c) for c in sel.values()), file=sys.stderr)
