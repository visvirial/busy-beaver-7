import gzip,glob,re,sys,os
sys.path.insert(0,'$SYNC/tools_bb7/m2/coq')
import gen_coq
inp=set(l.split()[0] for l in open('in01.txt') if l.strip())
m2={}
for l in open('m2tc.tsv'):
    x=l.rstrip('\n').split('\t'); m2[x[0]]=x
fmt=re.compile(r'^(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}$')
print('m2 rows',len(m2),'all in input',all(t in inp for t in m2),'fmt ok',all(fmt.match(t) for t in m2))
lem=re.compile(r'^Lemma nh_(\d+): ~halts \(TM_from_str "([^"]*)"\) c0\.$')
seen={}; nfile=0; bad=0
for vz in glob.glob('k/coq/done/*.v.gz')+glob.glob('c/done/*.v.gz'):
    nfile+=1
    src=gzip.open(vz,'rt').read()
    idx=[l.rstrip('\n').split('\t') for l in open(vz[:-5]+'.idx')]
    rows=[(r[2],r[1],int(r[3]),int(r[4]),int(r[5])) for r in idx]
    # regenerate exact expected file
    exp=gen_coq.HDR+''.join(gen_coq.lemma(i,*r) for i,r in enumerate(rows,1))+"Definition ALL := (%s).\nPrint Assumptions ALL.\n"%", ".join("nh_%d"%i for i in range(1,len(rows)+1))
    if src!=exp: print('MISMATCH regen',vz); bad+=1
    for L in src.split('\n'):
        m=lem.match(L)
        if m:
            tm=m.group(2)
            seen.setdefault(tm,[]).append(os.path.basename(vz))
            if tm not in m2: print('NOT IN M2',tm,vz); bad+=1
print('files',nfile,'distinct tms',len(seen),'dups',sum(len(v)>1 for v in seen.values()),'missing',len(set(m2)-set(seen)),'bad',bad)
# results
res={}
for f in glob.glob('k/coq/results/*.tsv')+glob.glob('c/results/*.tsv'):
    for l in open(f):
        x=l.rstrip('\n').split('\t'); res.setdefault(x[0],[]).append(x)
print('results tms',len(res),'proven',sum(any(r[5]=='PROVEN' for r in v) for v in res.values()),'non-proven rows',sum(r[5]!='PROVEN' for v in res.values() for r in v))
# kind consistency and T vs plan
k2={'TC':'TC','CYCLER':'CYC'}
print('kind mismatch',sum(1 for t,v in res.items() for r in v if k2[m2[t][1]]!=r[1]))
