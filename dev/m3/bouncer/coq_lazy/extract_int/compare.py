#!/usr/bin/env python3
"""Compare int-nat extraction (results_int.tsv, line-aligned with alljobs.tsv) against Peano-nat extraction
(../extract/results_all.tsv) and per-set timing.  usage: python3 compare.py"""
import collections, numpy as np
jobs = [l.rstrip('\n').split('\t', 2) for l in open('../extract/alljobs.tsv')]
peano = {c[0]: c for c in (l.rstrip('\n').split('\t') for l in open('../extract/results_all.tsv'))}
host_c = {}
for f in ('results_host_c_full.tsv', 'results_host_c_rest.tsv', 'results_host_c_rest2.tsv', 'results_host_c_merged.tsv'):
    try:
        for l in open('../extract/' + f):
            c = l.rstrip('\n').split('\t')
            if len(c) > 6 and c[5] in ('true', 'false'): host_c[c[0]] = c
    except FileNotFoundError: pass
ints = [l.rstrip('\n').split('\t') for l in open('results_int_seq.tsv')]  # first 902 jobs, one sequential process
rest = {}
for l in open('results_int_rest.tsv'):          # remaining jobs, parallel -P 3, one process per cert
    c = l.rstrip('\n').split('\t')
    if len(c) > 5: rest[int(c[0])] = c[1:]
ints += [rest.get(k, ['?', '?', '?', 'MISSING', 'nan']) for k in range(1, len(jobs) - len(ints) + 1)]
agree = collections.Counter(); T = collections.defaultdict(list); TP = collections.defaultdict(list)
for (i, s, cert), r in zip(jobs, ints):
    assert r[3] == 'MISSING' or (r[0] == cert.split()[0] and r[2] == cert.split()[2])
    agree[(s, r[3], peano[i][5])] += 1
    T[s].append(float(r[4])) if r[3] != 'MISSING' else None
    if i in host_c: TP[s].append(float(host_c[i][6]))
print("set int_result peano_result count"); [print(*k, v) for k, v in sorted(agree.items())]
print(f"host_c Peano timings available: {len(host_c)}/{len(jobs)}")
for s in ('NEG', 'S1', 'S2', 'S3'):
    for name, a in (('int', T[s]), ('peano(host_c)', TP[s])):
        a = np.array(a)
        if len(a): print(f"{s:4} {name:11} n={len(a):3} total={a.sum():8.1f}s mean={a.mean():.4f} p50={np.median(a):.4f} p90={np.percentile(a,90):.4f} p99={np.percentile(a,99):.4f} max={a.max():.4f}")
