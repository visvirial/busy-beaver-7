#!/usr/bin/env python3
"""Savings curve: prefilter drops x% of S3-undecided machines after N steps, never drops a decided one.
CPU-prefilter: a dropped machine still costs c(N) on CPU.  GPU-prefilter: dropped machines cost 0 CPU
(the GPU pays N steps for every machine).  Three orderings of WHICH non-bouncers get dropped:
  cheap-first (dropped = the cheapest undecided; realistic: easy-to-reject F/E machines are the cheap ones),
  random (expected value), dear-first (upper bound: dropped = the most expensive)."""
import csv
M = '$WORK/tools_bb7/m3/bouncer/measure/results/'
rows = list(csv.DictReader(open(M + 'S3_all.tsv'), delimiter='\t'))
S2 = {r['tm']: r for r in csv.DictReader(open(M + 'S2_all.tsv'), delimiter='\t')}
FULL, N_S = 12_389_845, len(rows)
tot = sum(float(r['time_s']) for r in rows)
und = sorted(float(r['time_s']) for r in rows if r['result'] != 'DECIDED')
STEP = 3.4e-9   # s per concrete step incl. record copy (candidate-free machines, host_c/host_b mix)
def cN(N, tm=None):
    if N == 1e7 and tm: return float(S2[tm]['time_s'])
    return N * STEP
print(f'total S3 CPU {tot:.0f} core-s on {N_S} machines -> full list {tot/N_S*FULL/3600:.0f} core-h; undecided {len(und)}')
print('\nsaved share of total CPU time (%), rows = x (% of undecided dropped), cols = ordering / where the prefilter runs')
for N in (1e6, 1e7, 3e7):
    c = N * STEP
    print(f'\n### N = {N:.0e} steps (CPU prefix cost c(N) = {c:.3f} s/machine; GPU 4090 prefilter on full list = {FULL*N/4.5e10/3600:.2f} GPU-h)')
    print('| x % | cheap-first CPU | cheap-first GPU | random CPU | random GPU | dear-first CPU | dear-first GPU |')
    print('|---:|---:|---:|---:|---:|---:|---:|')
    for x in (10, 25, 34, 50, 57, 75, 90, 100):
        k = int(round(x / 100 * len(und)))
        cheap, dear = und[:k], und[len(und) - k:]
        rnd = sum(und) * x / 100
        f = lambda s, k, cpu: 100 * (s - (k * c if cpu else 0)) / tot
        print(f'| {x} | {f(sum(cheap),k,1):.1f} | {f(sum(cheap),k,0):.1f} | {f(rnd,k,1):.1f} | {f(rnd,k,0):.1f} | {f(sum(dear),k,1):.1f} | {f(sum(dear),k,0):.1f} |')
