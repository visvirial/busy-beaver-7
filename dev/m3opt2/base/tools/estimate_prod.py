#!/usr/bin/env python3
# estimate_prod.py STAGE: production time of the round-1 version, estimated as sum over strata (result x split_ok decade)
# of production(old) core-s x (new/old ratio measured on runs/idN.prof); strata without measurement use the nearest decade.
import gzip, math, collections, os, sys
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
st = sys.argv[1]
def key(res, so): return (res[0], 0 if so == 0 else int(math.log10(so)) + 1)
old = collections.Counter(); cnt = collections.Counter()
for l in gzip.open(f'{D}/prod/s{st}_all.tsv.gz', 'rt'):
    x = l.split('\t'); k = key(x[2], int(x[19])); old[k] += float(x[20]); cnt[k] += 1
meta = [l.rstrip('\n').split('\t') for l in open(f'{D}/sets/id{st}.meta')]
prof = [l.rstrip('\n').split('\t') for l in open(f'{D}/runs/id{st}.prof') if l.startswith('PROF\t')]
mo = collections.Counter(); mn = collections.Counter(); mc = collections.Counter()
for m, p in zip(meta, prof):
    k = key(m[3], int(m[20])); mo[k] += float(m[21]); mn[k] += float(p[15]); mc[k] += float(p[5])
tot_old = sum(old.values()); tot_new = 0; cyc_new = 0
print(f'stage {st}: stratum  n  old_core_h  ratio  new_core_h  cycle_share')
rows = []
for k in sorted(old):
    kk = k
    while mo[kk] == 0 and kk[1] > 0: kk = (kk[0], kk[1] - 1)
    if mo[kk] == 0: kk = max((x for x in mo if x[0] == k[0]), key=lambda x: x[1])
    r = mn[kk] / mo[kk]; cs = mc[kk] / mn[kk] if mn[kk] else 0
    new = old[k] * r; tot_new += new; cyc_new += new * cs
    rows.append((k, cnt[k], old[k] / 3600, r, new / 3600, cs, kk))
for k, n, o, r, nw, cs, kk in rows:
    print(f'  {k} {n:8d} {o:9.1f} {r:6.3f}{"*" if kk != k else " "} {nw:8.1f}  {cs*100:5.1f}%  ({100*nw*3600/tot_new:.1f}% of new)')
print(f'  total old {tot_old/3600:.1f} core-h -> new {tot_new/3600:.1f} core-h (ratio {tot_new/tot_old:.3f}); time in cycle check {cyc_new/tot_new*100:.1f}% of new')
