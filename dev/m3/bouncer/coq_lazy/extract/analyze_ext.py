#!/usr/bin/env python3
"""Summarize extraction run: results.tsv (id set tm dir n0 result secs rss_kb exit) vs alljobs.tsv
and the certsim negative-control table. usage: analyze_ext.py results.tsv"""
import sys, re, collections
import numpy as np
jobs = {}
for l in open('alljobs.tsv'):
    i, s, cert = l.rstrip('\n').split('\t', 2); jobs[i] = (s, cert)
res = {}
for l in open(sys.argv[1]):
    c = l.rstrip('\n').split('\t')
    if len(c) < 3: continue
    res[c[0]] = c
def params(cert):
    m = re.match(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$", cert)
    sh = re.findall(r"\((\d+), (\d+)\)", m.group(6))
    return int(m.group(3)), int(m.group(4)), len(re.findall(r"\(", m.group(5))), len(sh), sum(int(b) for a, b in sh)
# negctl expectation from certsim (line-aligned)
neg = open('../../measure/runs/negctl.certs').read().splitlines()
negtab = open('../../measure/results/negctl90.tsv').read().splitlines()[1:]
def simpass(row):
    c = row.split('\t'); return 'pass' if c[3] == 'NOHALT' and c[4] == '1' and int(c[6]) > 0 and c[7] == '1' else 'fail'
orig = {}
for f in ('S3', 'S2', 'S1'):
    for l in open(f'../../measure/results/{f}_decided.certs'):
        orig.setdefault(l.split()[0], l.strip())
def kind(cert):
    o = orig[cert.split()[0]].split(' ', 4); c = cert.split(' ', 4)
    if o[1] != c[1]: return 'dirflip'
    if o[2] != c[2]: return 'n0+1'
    return 'rep+1'
negsim = {neg[k].strip(): kind(neg[k].strip()) + ' certsim=' + simpass(negtab[k]) for k in range(len(neg))}
negkind = {}
for k, l in enumerate(neg):  # order in negctl.certs: per machine n0+1, dir flip, rep+1 ? derive from content
    pass
by = collections.defaultdict(collections.Counter)
times = collections.defaultdict(list)
fails = []
for i, (s, cert) in jobs.items():
    c = res.get(i)
    if c is None: by[s]['MISSING'] += 1; continue
    r = c[5] if len(c) > 5 else '?'
    if s == 'NEG':
        by[s][f"{negsim.get(cert.strip(),'?')} coq={r}"] += 1
    else:
        by[s][r] += 1
        if r != 'true': fails.append((i, s, cert[:120], c))
        else:
            n0, n1, nsp, nsh, shn = params(cert)
            rss = int(c[7].split()[0]) if len(c) > 7 else 0
            times[s].append((float(c[6]), n0, n1, nsh, shn, rss))
for s in ('S1', 'S2', 'S3', 'NEG'):
    print(s, dict(by[s]))
for i, s, cert, c in fails: print('FAIL', i, s, cert, c[3:])
for s in ('S1', 'S2', 'S3'):
    T = np.array(times[s])
    if len(T) == 0: continue
    t = T[:, 0]
    print(f"{s}: n={len(t)} total={t.sum():.0f}s mean={t.mean():.3f} p50={np.median(t):.3f} p90={np.percentile(t,90):.2f} p99={np.percentile(t,99):.2f} max={t.max():.1f}  maxRSS={T[:,5].max()/1024:.0f}MB")
T = np.array(times['S3'])
if len(T):
    for name, col in (('n0', 1), ('n1', 2), ('shift_n_sum', 4)):
        s, _ = np.polyfit(np.log(T[:, col] + 1), np.log(T[:, 0]), 1); print(f"S3 log-log slope time vs {name}: {s:.2f}")
    X = np.c_[np.ones(len(T)), T[:, 1], T[:, 2], T[:, 4]]
    b, *_ = np.linalg.lstsq(X, T[:, 0], rcond=None)
    print(f"S3 linear fit time = {b[0]:.3g} + {b[1]*1e6:.3g}/1e6*n0 + {b[2]*1e6:.3g}/1e6*n1 + {b[3]*1e6:.3g}/1e6*shift_n_sum")
    for lo, hi in ((0, 1e5), (1e5, 1e6), (1e6, 1e7), (1e7, 1e9)):
        m = (T[:, 1] > lo) & (T[:, 1] <= hi)
        if m.any(): print(f"  n0 in ({lo:.0e},{hi:.0e}]: n={m.sum()} mean={T[m,0].mean():.2f}s max={T[m,0].max():.1f}s maxRSS={T[m,5].max()/1024:.0f}MB")
