#!/usr/bin/env python3
"""pilot_summary.py WORK [FULL]  -- summarize one pilot shard (S3/S4 decider, Coq t72, certsim).
FULL = size of the full residual list (default 12,389,845) for the extrapolation."""
import sys, os, math, glob

W = sys.argv[1]
FULL = int(sys.argv[2]) if len(sys.argv) > 2 else 12_389_845


def wilson(k, n, z=1.96):
    if n == 0:
        return 0, 0, 0
    p = k / n; d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return p, max(0, c - h), min(1, c + h)


def pct(xs, ps=(50, 90, 99, 100)):
    xs = sorted(xs)
    return [xs[min(len(xs) - 1, max(0, math.ceil(p / 100 * len(xs)) - 1))] for p in ps] if xs else ['-'] * len(ps)


def tsv(paths):
    rows = []
    for f in paths:
        if not os.path.exists(f):
            continue
        for line in open(f):
            if line.startswith('#') or line.startswith('tm\t'):
                continue
            rows.append(line.rstrip('\n').split('\t'))
    return rows


def decider(name, paths, base_n):
    rows = tsv(paths)
    if not rows:
        print(f'{name}: no output'); return
    n = len(rows)
    dec = [r for r in rows if r[1] == 'DECIDED']
    res = {}
    for r in rows:
        key = r[1] if r[1] != 'UNDECIDED' else 'UNDECIDED:' + r[7]
        res[key] = res.get(key, 0) + 1
    t = [float(r[-1]) for r in rows]
    p, lo, hi = wilson(len(dec), base_n)
    print(f'{name}: machines {n}, DECIDED {len(dec)}  ({", ".join(f"{k} {v}" for k, v in sorted(res.items()))})')
    print(f'  rate vs shard {base_n}: {100*p:.3f}% [{100*lo:.3f}, {100*hi:.3f}]  -> full {FULL}: '
          f'{p*FULL:,.0f} [{lo*FULL:,.0f} - {hi*FULL:,.0f}]')
    print(f'  time/machine mean {sum(t)/n:.3f} s, p50/p90/p99/max {pct(t)}  -> CPU {sum(t)/3600:.1f} core-h '
          f'(x {FULL/base_n:.1f} = {sum(t)/3600*FULL/base_n:,.0f} core-h on the full list)')
    if dec:
        n0 = [int(r[3]) for r in dec]
        print(f'  DECIDED n0 p50/p90/p99/max {pct(n0)}')


def coq(name, d):
    f = os.path.join(W, d, 'r', 'files.tsv'); l = os.path.join(W, d, 'r', 'lemmas.tsv')
    if not os.path.exists(f):
        print(f'{name}: no Coq results'); return
    fr = [x.split('\t') for x in open(f).read().split('\n') if x]
    if not fr:
        print(f'{name}: 0 files'); return
    lr = [x.split('\t') for x in open(l).read().split('\n') if x] if os.path.exists(l) else []
    ok = sum(1 for x in lr if x[1] == 'OK'); bad = sum(1 for x in lr if x[1] != 'OK')
    wall = sum(float(x[4]) for x in fr); rss = max(int(x[5]) for x in fr) / 1024
    q = [float(x[3]) for x in lr if x[1] == 'OK' and len(x) > 3]
    print(f'{name}: lemmas OK {ok}, FAILED {bad}; files {len(fr)}; sum wall {wall/3600:.2f} core-h = '
          f'{wall/max(ok,1):.2f} core-s/machine; peak RSS {rss:.0f} MB; Qed p50/p90/p99/max {pct(q)}')
    c = os.path.join(W, d, 'check.txt')
    if os.path.exists(c):
        print('  check: ' + open(c).read().strip().split('\n')[-1])


shard = sum(1 for _ in open(os.path.join(W, 'S3.tsv'))) if os.path.exists(os.path.join(W, 'S3.tsv')) else 0
n3 = len(tsv([os.path.join(W, 'S3.tsv')]))
print(f'# pilot {W}  (shard machines {n3})')
decider('S3', [os.path.join(W, 'S3.tsv')], n3)
coq('Coq S3', 'c3')
decider('S4', sorted(glob.glob(os.path.join(W, 'S4.[0-9].tsv'))), n3)
coq('Coq S4', 'c4')
xs = tsv([os.path.join(W, 'xcheck.tsv')])
if xs:
    good = sum(1 for r in xs if r[3] == 'NOHALT' and r[4] == '1' and r[7] == '1' and int(r[6]) >= 2)
    print(f'certsim: {good}/{len(xs)} pass (NOHALT, edge_ok, >=2 matches, growing)')
