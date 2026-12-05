#!/usr/bin/env python3
"""Join lazy results (results_*.tsv) with cert params from s3_sorted.certs; least-squares fits."""
import re, sys, glob
import numpy as np
L = open('s3_sorted.certs').read().splitlines()
P = {}
for i, l in enumerate(L, 1):
    m = re.match(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$", l)
    sp = re.findall(r"\((\d+), (\d+)\)", m.group(5)); sh = re.findall(r"\((\d+), (\d+)\)", m.group(6))
    P[f"r{i:03d}"] = dict(n0=int(m.group(3)), n1=int(m.group(4)), nsplit=len(sp), nshift=len(sh),
                          shn=sum(int(b) for a, b in sh), kmax=max([int(a) for a, b in sh] + [0]),
                          wall=sum(int(a) for a, b in sp), tm=m.group(1))
rows = []
for f in sorted(glob.glob('results_*.tsv')):
    host = f[8:-4]
    for l in open(f):
        c = l.rstrip('\n').split('\t')
        if c[0] not in P: continue
        p = P[c[0]]
        ok = c[1] not in ('-', '') and len(c) > 8 and c[8] == '0'
        rows.append((c[0], host, p, ok, c))
print("id\thost\tn0\tn1\tnsplit\tnshift\tshift_n_sum\tkmax\teval_s\tqed_s\ttotal_s\tpeakRSS_MB\tstatus")
X, Y1, Y2, R = [], [], [], []
for k, h, p, ok, c in sorted(rows, key=lambda r: r[2]['n0']):
    st = 'OK' if ok else f"FAIL({c[-1] if len(c) > 1 else '?'})"
    ev = c[1] if ok else '-'; qd = c[3] if ok else '-'
    rss = f"{int(c[7])/1024:.0f}" if len(c) > 7 and c[7].isdigit() else '-'
    print(f"{k}\t{h}\t{p['n0']}\t{p['n1']}\t{p['nsplit']}\t{p['nshift']}\t{p['shn']}\t{p['kmax']}\t{ev}\t{qd}\t{c[6] if len(c)>6 else '-'}\t{rss}\t{st}")
    if ok:
        X.append([1, p['n0'], p['n1']]); Y1.append(float(c[1])); Y2.append(float(c[3])); R.append(int(c[7]) / 1024)
if X:
    X = np.array(X, float)
    for name, Y in (('eval_s', Y1), ('qed_s', Y2), ('rss_MB', R)):
        Y = np.array(Y)
        b, *_ = np.linalg.lstsq(X, Y, rcond=None)
        b1, *_ = np.linalg.lstsq(X[:, :2], Y, rcond=None)
        print(f"# fit {name} = {b[0]:.3g} + {b[1]*1e5:.3g}/1e5*n0 + {b[2]*1e5:.3g}/1e5*n1   |  n0-only: {b1[0]:.3g} + {b1[1]*1e5:.3g}/1e5*n0")
        lx, ly = np.log(X[:, 1]), np.log(Y)
        s, c0 = np.polyfit(lx, ly, 1)
        print(f"#   log-log slope vs n0 = {s:.2f}")
