#!/usr/bin/env python3
# make_corpus2.py: cycle-heavy equivalence corpus (seed fixed) from production rows prod/s{3,4}_all.tsv.gz.
#   c3_cyc (S3 settings): machines whose production run did >= 30 successful splits (= symbolic cycle checks), cheap
#     (production time_s <= 3 s), stratified by result x split_ok decade x nshift; c4_cyc (S4 settings): split_ok >= 5.
#   Writes corpus2/c3_cyc.in, c4_cyc.in, *.prod (production rows, shard-prefixed) and quick subsets q3_cyc/q4_cyc.
import gzip, random, math, os, collections
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rng = random.Random(51205)
os.makedirs(f'{D}/corpus2', exist_ok=True)
def rows(f):
    for l in gzip.open(f, 'rt'):
        yield l.rstrip('\n').split('\t')
def dec(n): return 0 if n == 0 else int(math.log10(n)) + 1
def pick(f, minsplit, maxt, quota):
    by = collections.defaultdict(list); seen = set()
    for x in rows(f):
        so = int(x[19]); t = float(x[20])
        if so < minsplit or t > maxt or x[1] in seen: continue
        seen.add(x[1])
        nsh = 0 if x[14] == '-' else int(x[14])
        key = (x[2][0] + ('' if x[2] == 'DECIDED' else x[8][:3]), dec(so), 'sh' if nsh > 0 else 'nosh')
        by[key].append(x)
    out = []
    for k, n in quota(by):
        c = by[k]; out += rng.sample(c, min(n, len(c)))
    return out, by
def q3(by):
    ks = sorted(by); res = []
    # equal share per stratum, then fill with the largest strata
    for k in ks: res.append((k, 62))
    return res
def q4(by):
    return [(k, 16) for k in sorted(by)]
for name, f, ms, mt, q, cap in (('c3_cyc', 's3_all.tsv.gz', 30, 3.0, q3, 400), ('c4_cyc', 's4_all.tsv.gz', 5, 10.0, q4, 100)):
    out, by = pick(f'{D}/prod/{f}', ms, mt, q)
    for k in sorted(by): print(name, k, len(by[k]))
    rng.shuffle(out); out = out[:cap]
    out.sort(key=lambda x: x[1])
    with open(f'{D}/corpus2/{name}.in', 'w') as o, open(f'{D}/corpus2/{name}.prod', 'w') as p:
        for x in out: o.write(x[1] + '\n'); p.write('\t'.join(x) + '\n')
    print(name, len(out), 'production core-s %.0f' % sum(float(x[20]) for x in out))
    # quick subset: the cheapest 15% per (result, nshift>0)
    g = collections.defaultdict(list)
    for x in out: g[(x[2], x[14] != '-' and x[14] != '0')].append(x)
    qs = []
    for k in g: qs += sorted(g[k], key=lambda x: float(x[20]))[:max(3, len(g[k]) * 15 // 100)]
    qs.sort(key=lambda x: x[1]); qn = name.replace('c', 'q', 1)
    with open(f'{D}/corpus2/{qn}.in', 'w') as o:
        for x in qs: o.write(x[1] + '\n')
    print(qn, len(qs), 'production core-s %.0f' % sum(float(x[20]) for x in qs))
