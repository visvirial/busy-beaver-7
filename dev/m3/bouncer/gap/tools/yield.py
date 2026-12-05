#!/usr/bin/env python3
# yield.py RUN.tsv [RUN2.tsv ...] : number of the (stratified, S3 UNDECIDED) sample that became DECIDED → extrapolation to the full 12.39M (Wilson 95%)
import sys, math
from collections import defaultdict
G = '$WORK/tools_bb7/m3/bouncer/gap/'
NRES, NSAMP = 12389845, 19570
und = {}; samp = {}
for l in open(G + 'strata.tsv'):
    if l[0] == '#': continue
    s, n, d, u, k = l.split(); und[s] = int(u)
for l in open(G + 'sample.tsv'):
    tm, s, c = l.split(); samp[tm] = s
def wilson(k, n, z=1.96):
    if n == 0: return (0, 0)
    p = k / n; d = 1 + z * z / n; c = (p + z * z / (2 * n)) / d; h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return max(0, c - h), min(1, c + h)
dec = set(); res = defaultdict(lambda: defaultdict(int)); times = []
for f in sys.argv[1:]:
    for l in open(f):
        r = l.rstrip('\n').split('\t')
        if r[0] not in samp: continue
        if r[1] == 'DECIDED': dec.add(r[0])
        res[r[0]][r[1] + ':' + r[7]] += 1
        try: times.append(float(r[-1]))
        except ValueError: pass
tot = defaultdict(int); got = defaultdict(int)
for tm, s in samp.items():
    tot[s] += 1; got[s] += tm in dec
print('| stratum | S3 undecided (n/19570) | sample | newly DECIDED | rate [95%CI] | extrapolated to all |')
print('|---|---:|---:|---:|---:|---:|')
allc = 0; lo2 = 0; hi2 = 0
for s in und:
    k, n = got[s], tot[s]; lo, hi = wilson(k, n); scale = und[s] / NSAMP * NRES
    allc += k / n * scale; lo2 += lo * scale; hi2 += hi * scale
    print(f'| {s} | {und[s]} | {n} | {k} | {100*k/n:.1f}% [{100*lo:.1f}, {100*hi:.1f}] | {k/n*scale:,.0f} [{lo*scale:,.0f}-{hi*scale:,.0f}] |')
print(f'Total (5 strata) ≈ {allc:,.0f}  (plain sum of per-stratum CI ends [{lo2:,.0f}-{hi2:,.0f}], conservative)')
if times:
    times.sort(); m = sum(times) / len(times)
    print(f'time/machine (sample): mean {m:.2f}s p50 {times[len(times)//2]:.2f} p90 {times[int(.9*len(times))]:.2f} max {times[-1]:.1f}')
