#!/usr/bin/env python3
"""prep.py: build the uniform sample U2 for the M2-ext2 long-halter search.
P  = M2 UNKNOWN = residual_m2 (UNKNOWN+OUT of M2) minus the rerun rows still OUT  (must be 12,367,591)
U  = Part U (ext:VAST_ID, ext:VAST_ID), checked to be a subset of P
U2 = random.Random(SEED).sample(sorted(P - U), 655360)   (Python Mersenne Twister, without replacement)
Writes: sample_U2.txt (sample order), reuse_N.tsv (U2 rows with a Part N result), skip_S3.txt (U2 decided by M3 S3),
        tosim.txt (rest, sample order), prep.log (counts, md5, chi-square prefix tests).
"""
import gzip, random, hashlib, glob, os, math, collections, sys
HERE = os.path.dirname(os.path.abspath(__file__)); os.chdir(HERE)
EXT = '$TMPWORK/tools_bb7/m2/ext'
SEED = 'bb7-m2ext2-20261204'; K = 655360
log = open('prep.log', 'w')
def P_(*a):
    s = ' '.join(map(str, a)); print(s); log.write(s + '\n'); log.flush()

res = [l.strip() for l in gzip.open(os.path.expanduser('$TMPWORK/tools_bb7/m2/data/residual_m2.txt.gz'), 'rt')]
out = set(l.strip() for l in open('rerun_out.txt'))
P = [t for t in res if t not in out]
P_('residual', len(res), 'rerun OUT', len(out), 'P (M2 UNKNOWN)', len(P))
assert len(P) == 12367591 and len(set(P)) == len(P)
Pset = set(P)

def rows(srcs):
    R = {}
    for s in srcs:
        for f in sorted(glob.glob(os.path.join(EXT, 'out', s, 'chunk_*.tsv'))):
            for l in open(f):
                x = l.rstrip('\n').split('\t'); R[x[0]] = (x[1], x[2], s)
    return R
U = rows(['VAST_ID', 'VAST_ID']); N = rows(['host_a', 'host_c'])
P_('U', len(U), 'in P', sum(t in Pset for t in U), '| N', len(N), 'in P', sum(t in Pset for t in N), 'U&N', len(set(U) & set(N)))
assert all(t in Pset for t in U)

pool = sorted(Pset - set(U))
P_('pool P-U', len(pool), 'seed', repr(SEED), 'method random.Random(seed).sample(sorted(P-U), %d)' % K)
U2 = random.Random(SEED).sample(pool, K)
open('sample_U2.txt', 'w').write('\n'.join(U2) + '\n')
P_('sample_U2.txt md5', hashlib.md5(('\n'.join(U2) + '\n').encode()).hexdigest(),
   'sorted md5', hashlib.md5(('\n'.join(sorted(U2)) + '\n').encode()).hexdigest())

s3 = set(l.strip() for l in open(os.path.expanduser('$WORK/tools_bb7/m3/run/results/decided_s3.txt')))
nr = ns = 0
with open('reuse_N.tsv', 'w') as fr, open('skip_S3.txt', 'w') as fs, open('tosim.txt', 'w') as ft:
    for t in U2:
        if t in N: fr.write('%s\t%s\t%s\text:%s\n' % (t, N[t][0], N[t][1], N[t][2])); nr += 1
        elif t in s3: fs.write(t + '\n'); ns += 1
        else: ft.write(t + '\n')
P_('U2 reused from N', nr, '| decided by M3 S3 (non-halting)', ns, '| to simulate', K - nr - ns)
P_('S3 overlap with N-result rows that HALT:', sum(1 for t, v in N.items() if v[0] == 'HALT' and t in s3), '(must be 0)')

# chi-square: 10-char prefix distribution of the sample vs the population it was drawn from
def chi(sample, popcnt, popn, name):
    c = collections.Counter(t[:10] for t in sample); n = len(sample)
    cats = sorted(popcnt, key=lambda k: -popcnt[k]); x2 = 0.0; df = -1; oe = [0, 0.0]
    for k in cats:
        e = popcnt[k] * n / popn; o = c.get(k, 0)
        if e >= 5: x2 += (o - e) ** 2 / e; df += 1
        else: oe[0] += o; oe[1] += e
    if oe[1] > 0: x2 += (oe[0] - oe[1]) ** 2 / oe[1]; df += 1
    z = (x2 - df) / math.sqrt(2 * df)
    try:
        from scipy.stats import chi2; p = chi2.sf(x2, df)
    except Exception:
        # Wilson-Hilferty
        w = ((x2 / df) ** (1 / 3) - (1 - 2 / (9 * df))) / math.sqrt(2 / (9 * df)); p = 0.5 * math.erfc(w / math.sqrt(2))
    P_('chi2 %-28s n=%7d  X2=%.1f df=%d  z=%.2f  p=%.3g' % (name, n, x2, df, z, p))
popc = collections.Counter(t[:10] for t in P)
poolc = popc.copy(); poolc.subtract(collections.Counter(t[:10] for t in U))
chi(list(U), popc, len(P), 'U vs P')
chi(list(N), popc, len(P), 'N vs P')
chi(U2, poolc, len(pool), 'U2 vs P-U')
chi(U2 + list(U), popc, len(P), 'U+U2 vs P')
