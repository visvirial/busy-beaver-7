#!/usr/bin/env python3
"""post2.py MODE: post-processing of M2-ext2.
  newhalt  -> post/in_new.tsv: HALT rows (tm, claimed steps, source) of U2 / N not yet in the previous checked table
  final    -> post/rows_U2.tsv, post/summary.txt (estimate), post/halters_ext2.tsv (table for the repo)
Parts: U = ext out VAST_ID+VAST_ID (uniform on A = main-pass UNKNOWN), N = ext out host_a+host_c (not uniform),
U2 = sample_U2.txt (uniform on P - U, P = M2 UNKNOWN = A + B, B = 20,715 rerun-UNKNOWN machines).
U2 results: simulated (out/<worker>/chunk_*.tsv) / reused from N (reuse_N.tsv) / non-halting by M3 S3 (skip_S3.txt).
"""
import sys, os, glob, math, collections
HERE = os.path.dirname(os.path.abspath(__file__)); os.chdir(HERE)
EXT = '$TMPWORK/tools_bb7/m2/ext'; PREV = '$TMPWORK/tools_bb7/m2/ext/post_20261204_0858/check/halters.tsv'
NP, NB = 12367591, 20715; NA = NP - NB
os.makedirs('post', exist_ok=True)

def rows(dirs):
    R = {}
    for d in dirs:
        for f in sorted(glob.glob(os.path.join(d, 'chunk_*.tsv'))):
            for l in open(f):
                x = l.rstrip('\n').split('\t'); R[x[0]] = (x[1], int(x[2]))
    return R
U = rows([f'{EXT}/out/VAST_ID', f'{EXT}/out/VAST_ID'])
N = rows([f'{EXT}/out/host_a', f'{EXT}/out/host_c'])
SIM = rows([d for d in glob.glob('out/*') if os.path.isdir(d)])
U2 = [l.strip() for l in open('sample_U2.txt')]
reuse = {l.split('\t')[0]: (l.split('\t')[1], int(l.split('\t')[2])) for l in open('reuse_N.tsv')}
s3 = set(l.strip() for l in open('skip_S3.txt'))
B = set(l.strip() for l in open('rerun_unknown.txt'))
prev = {l.split('\t')[0] for l in list(open(PREV))[1:]}

R2 = {}; how = collections.Counter(); missing = 0
for t in U2:
    if t in SIM: R2[t] = SIM[t] + ('sim',); how['sim'] += 1
    elif t in reuse: R2[t] = reuse[t] + ('reuseN',); how['reuseN'] += 1
    elif t in s3: R2[t] = ('NONHALT_S3', 0, 'S3'); how['S3'] += 1
    else: missing += 1
mode = sys.argv[1]

if mode == 'newhalt':
    out = set()
    for t, (st, n, *_) in list(R2.items()) + list(N.items()):
        if st == 'HALT' and t not in prev: out.add((t, n))
    with open('post/in_new.tsv', 'w') as f:
        for t, n in sorted(out): f.write(f'{t}\t{n}\t{"ext:U2" if t in R2 else "ext:N"}\n')
    print('U2 results', len(R2), dict(how), 'missing', missing, '| new halters to check', len(out))
    sys.exit(0)

assert mode == 'final'
L = []
def P(*a): s = ' '.join(map(str, a)); print(s); L.append(s)
with open('post/rows_U2.tsv', 'w') as f:
    for t in U2:
        if t in R2: f.write(f'{t}\t{R2[t][0]}\t{R2[t][1]}\t{R2[t][2]}\n')
chk = {}
for fn in [PREV, 'post/check/halters.tsv']:
    if os.path.exists(fn):
        for l in list(open(fn))[1:]:
            x = l.rstrip('\n').split('\t'); chk[x[0]] = x
def ishalt(t, r): return r[0] == 'HALT'
bad = [t for t, r in list(R2.items()) + list(U.items()) if ishalt(t, r) and (t not in chk or chk[t][10] != 'ok')]
P(f'M2-ext2 summary ({len(R2)}/{len(U2)} U2 machines with a result, missing {missing})')
P('U2 result origin:', dict(how))
P('halters without a step_check ok row (must be 0):', len(bad), bad[:5])
st = collections.Counter(r[0] for r in R2.values()); P('U2 status counts:', dict(st))
stU = collections.Counter(r[0] for r in U.values()); P('U status counts:', dict(stU))

def wilson(k, n, z=1.96):
    p = k / n; d = 1 + z*z/n; c = p + z*z/(2*n); h = z*math.sqrt(p*(1-p)/n + z*z/(4*n*n)); return (c-h)/d, (c+h)/d
kU = sum(ishalt(t, r) for t, r in U.items()); nU = len(U)
A2 = [t for t in R2 if t not in B]; B2 = [t for t in R2 if t in B]
kA2 = sum(ishalt(t, R2[t]) for t in A2); kB2 = sum(ishalt(t, R2[t]) for t in B2)
P(f'U : n={nU} halters={kU} rate={kU/nU*100:.4f}%  (all in stratum A)')
P(f'U2: n={len(R2)} halters={kA2+kB2} rate={(kA2+kB2)/len(R2)*100:.4f}%  (A: {kA2}/{len(A2)}, B: {kB2}/{len(B2)})')
lo, hi = wilson(kA2 + kB2, len(R2)); P(f'U2 Wilson 95% [{lo*100:.4f}, {hi*100:.4f}]%')

def strat(parts):
    """parts: list of (Nh, nh, kh) SRSWOR per stratum -> total, se"""
    T = 0.0; V = 0.0
    for Nh, nh, kh in parts:
        p = kh / nh; T += Nh * p; V += Nh * Nh * (1 - nh / Nh) * p * (1 - p) / (nh - 1)
    return T, math.sqrt(V)
# (1) pooled, stratified: A: U + U2∩A is SRSWOR of A (sequential SRSWOR); B: U2∩B SRSWOR of B
T1, s1 = strat([(NA, nU + len(A2), kU + kA2), (NB, len(B2), kB2)])
P(f'[pooled U+U2, stratified A/B] halters in M2 UNKNOWN: {T1:,.0f}  95% [{T1-1.96*s1:,.0f}, {T1+1.96*s1:,.0f}]  '
  f'rate {T1/NP*100:.4f}% [{(T1-1.96*s1)/NP*100:.4f}, {(T1+1.96*s1)/NP*100:.4f}]%')
# (2) U2 only, conditional on U: known U halters + estimate on P - U
T2, s2 = strat([(NA - nU, len(A2), kA2), (NB, len(B2), kB2)]); T2 += kU
P(f'[U2 only, conditional on U] {T2:,.0f}  95% [{T2-1.96*s2:,.0f}, {T2+1.96*s2:,.0f}]')
# (3) naive pooled Wilson for comparison
n3 = nU + len(R2); k3 = kU + kA2 + kB2; lo, hi = wilson(k3, n3)
P(f'[naive pooled Wilson, no fpc] rate {k3/n3*100:.4f}% [{lo*100:.4f}, {hi*100:.4f}]% -> {k3/n3*NP:,.0f} [{lo*NP:,.0f}, {hi*NP:,.0f}]')
steps = [R2[t][1] for t in R2 if ishalt(t, R2[t])] + [r[1] for t, r in U.items() if ishalt(t, r)]
for a, b in [(2**30, 2e9), (2e9, 4e9), (4e9, 8e9), (8e9, 2**34)]:
    P(f'  U+U2 halters with steps in ({a:.2e}, {b:.2e}]: {sum(1 for s in steps if a < s <= b)}')
open('post/summary.txt', 'w').write('\n'.join(L) + '\n')

# table: every distinct halter of U, U2, N with its check row; source labels ext:U / ext:U2 / ext:N
src = collections.defaultdict(set)
for t, r in U.items():
    if ishalt(t, r): src[t].add('ext:U')
for t, r in R2.items():
    if ishalt(t, r): src[t].add('ext:U2')
for t, r in N.items():
    if r[0] == 'HALT': src[t].add('ext:N')
hdr = open(PREV).readline()
order = {'ext:U': 0, 'ext:U2': 1, 'ext:N': 2}
miss = [t for t in src if t not in chk]
P('table halters', len(src), 'without check row', len(miss), '| known in public lists/wiki', sum(1 for t in src if t in chk and chk[t][14] == 'yes'),
  '| step_check not ok', sum(1 for t in src if t in chk and chk[t][10] != 'ok'))
with open('post/halters_ext2.tsv', 'w') as f:
    f.write(hdr)
    rowsT = []
    for t in src:
        if t not in chk: continue
        x = list(chk[t]); x[6] = ','.join(sorted(src[t], key=order.get)); rowsT.append(x)
    rowsT.sort(key=lambda x: (int(x[1]), x[0]))
    for x in rowsT: f.write('\t'.join(x) + '\n')
open('post/summary.txt', 'w').write('\n'.join(L) + '\n')
