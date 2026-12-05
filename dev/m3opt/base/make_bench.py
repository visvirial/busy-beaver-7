#!/usr/bin/env python3
"""Fixed A/B bench subsets, representative of production time (read-only on production results).

Production time per S3 shard: bpf ~600 core-s, bouncer7 ~10,500 core-s (OutOfTime 74%, DECIDED 20%, RecordMemory 6%);
per S4 pilot shard: bpf ~1,250 core-s, bouncer7 ~12,800 core-s.  A uniform random sample of the machines each tool actually
sees in production reproduces that mix; the sample is drawn until its production-time mean is within 10% of the pool mean.
Shards used here (s0014..s0033 for S3, s0051..s0065 S4) are disjoint from the check corpus (s0004..s0013 / s0000..s0003).
"""
import gzip, os, random, glob

RUN = os.path.expanduser('$WORK/tools_bb7/m3/run')
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'bench')
os.makedirs(OUT, exist_ok=True)
rng = random.Random(4242)

def rows(path):
    with gzip.open(path, 'rt') as f:
        for l in f:
            if l.startswith('#') or l.startswith('tm\t') or not l.strip():
                continue
            yield l.rstrip('\n').split('\t')

def pick(pool, n, tfun, tol=0.10):
    pool = sorted(pool)
    mean = sum(tfun(t) for t in pool) / len(pool)
    for _ in range(10000):
        s = rng.sample(pool, n)
        m = sum(tfun(t) for t in s) / n
        if abs(m / mean - 1) < tol:
            return sorted(s), mean, m
    raise SystemExit('no sample')

def load(shards, mode):
    bpf, dec = {}, {}
    for s in shards:
        for r in rows(f'{RUN}/results/{s}/{mode}/bpf.tsv.gz'):
            bpf[r[0]] = r
        for r in rows(f'{RUN}/results/{s}/{mode}/dec.tsv.gz'):
            dec[r[0]] = r
    return bpf, dec

info = []
b3, d3 = load([f's{i:04d}' for i in range(14, 34)], 's3')
s4sh = [os.path.basename(os.path.dirname(p)) for p in sorted(glob.glob(f'{RUN}/results/s*/s4')) if os.path.basename(os.path.dirname(p)) >= 's0051']
b4, d4 = load(s4sh, 's4')

def cat(d, t): return d[t][1] + ':' + d[t][7]
for name, pool, n, tf in [
    ('b7s3', list(d3), 30, lambda t: float(d3[t][19])),
    ('b7s4', list(d4), 8, lambda t: float(d4[t][19])),
    ('bpfs3', list(b3), 300, lambda t: float(b3[t][5]) + float(b3[t][6])),
    ('bpfs4', list(b4), 40, lambda t: float(b4[t][5]) + float(b4[t][6])),
]:
    s, mean, m = pick(pool, n, tf)
    open(f'{OUT}/{name}.in', 'w').write(''.join(t + '\n' for t in s))
    mix = {}
    src = d3 if name == 'b7s3' else d4 if name == 'b7s4' else None
    if src:
        for t in s: mix[cat(src, t)] = mix.get(cat(src, t), 0) + 1
    info.append(f'{name}\tn={n}\tpool={len(pool)}\tpool_mean_s={mean:.3f}\tsample_mean_s={m:.3f}\tsum_s={m*n:.1f}\tmix={mix}')
# instruction-count subsets (callgrind is ~50x slower): a few short machines of each kind
def short(pool, tf, n, lo, hi, key=None):
    c = sorted(t for t in pool if lo <= tf(t) <= hi and (key is None or key(t)))
    return sorted(rng.sample(c, min(n, len(c))))
ic = {
    'ic_b7s3': short(d3, lambda t: float(d3[t][19]), 2, 0.5, 1.0, lambda t: d3[t][7] == 'OutOfTime')
               + short(d3, lambda t: float(d3[t][19]), 1, 0.5, 1.5, lambda t: d3[t][1] == 'DECIDED'),
    'ic_b7s4': short(d4, lambda t: float(d4[t][19]), 1, 2.0, 4.0, lambda t: d4[t][7] == 'OutOfTime'),
    'ic_bpfs3': short(b3, lambda t: float(b3[t][5]) + float(b3[t][6]), 30, 0, 1e9),
    'ic_bpfs4': short(b4, lambda t: float(b4[t][5]) + float(b4[t][6]), 3, 0.2, 0.6),
}
for k, v in ic.items():
    open(f'{OUT}/{k}.in', 'w').write(''.join(t + '\n' for t in v))
    info.append(f'{k}\tn={len(v)}')
open(f'{OUT}/bench_info.txt', 'w').write('\n'.join(info) + '\n')
print('\n'.join(info))
