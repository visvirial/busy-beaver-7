#!/usr/bin/env python3
"""Summarize bb7sim results: halting fractions, Lin recurrence fractions, tape growth classes, timing.
usage: analyze_sim.py sim20k.tsv [N_population]"""
import math
import sys
from collections import Counter

N_POP = int(sys.argv[2]) if len(sys.argv) > 2 else 12662080


def wilson(k, n, z=1.96):
    if n == 0:
        return (0, 0, 0)
    p = k / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    w = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return p, max(0, c - w), min(1, c + w)


rows = [ln.rstrip('\n').split('\t') for ln in open(sys.argv[1])]
n = len(rows)
res = Counter(r[1] for r in rows)
hs = [int(r[2]) for r in rows if r[1] == 'H']
times = [float(r[-1]) for r in rows]
steps = [int(r[-2]) for r in rows]


def cls(r):
    if r[1] != 'RUN':
        return r[1]
    sp = [int(x) for x in r[7:12]]  # spans at 1e4..1e8
    s4, s5, s6, s7, s8 = sp
    if s8 == s7 == s6:
        return 'bounded'
    a67 = math.log10(s7 / s6)
    a78 = math.log10(s8 / s7)
    a68 = (a67 + a78) / 2
    if abs(a67 - a78) > 0.25:
        return 'irregular'
    if a68 < 0.15:
        return 'log-like(<0.15)'
    if a68 < 0.4:
        return 'sub-sqrt(0.15-0.4)'
    if a68 < 0.6:
        return 'sqrt(0.4-0.6)'
    if a68 < 0.85:
        return 'mid(0.6-0.85)'
    return 'linear(>=0.85)'


cc = Counter(cls(r) for r in rows)
print(f'n={n}  population={N_POP}')
for k in ['H', 'LIN', 'RUN']:
    p, lo, hi = wilson(res[k], n)
    print(f'{k:4s} {res[k]:6d}  {100*p:.3f}%  95%CI [{100*lo:.3f}, {100*hi:.3f}]%  -> ~{p*N_POP:,.0f} machines')
for lim in (10**6, 10**7, 10**8):
    k = sum(1 for h in hs if h <= lim)
    p, lo, hi = wilson(k, n)
    print(f'halt <= {lim:.0e}: {k}  {100*p:.3f}% CI [{100*lo:.3f},{100*hi:.3f}]%')
lk = Counter((r[3]) for r in rows if r[1] == 'LIN')
print('LIN kinds', dict(lk))
print('growth classes (RUN machines, span exponent from 1e6..1e8):')
for k, v in cc.most_common():
    p, lo, hi = wilson(v, n)
    print(f'  {k:22s} {v:6d} {100*p:6.2f}%  CI [{100*lo:.2f},{100*hi:.2f}]%')
tt = sum(times)
run_t = [float(r[-1]) for r in rows if r[1] == 'RUN']
print(f'time total {tt:.1f} s, mean {tt/n*1000:.1f} ms/machine, mean over RUN {sum(run_t)/max(1,len(run_t))*1000:.1f} ms')
print(f'steps total {sum(steps):.3e}, throughput {sum(steps)/tt/1e6:.0f} Msteps/s/thread')
print(f'extrapolated 1e8-step sim of {N_POP:,} machines: {tt/n*N_POP/3600:.0f} core-hours')
# span percentiles at 1e8
sp8 = sorted(int(r[11]) for r in rows if r[1] == 'RUN')
q = lambda f: sp8[int(f * (len(sp8) - 1))]
print('span@1e8 percentiles 10/50/90/99/max:', q(.1), q(.5), q(.9), q(.99), sp8[-1])
