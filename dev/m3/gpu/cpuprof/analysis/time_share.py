#!/usr/bin/env python3
"""Where does bouncer7 time go in the measure runs (S2/S3)? usage: time_share.py [S2|S3]"""
import csv, sys, collections, math
M = '$WORK/tools_bb7/m3/bouncer/measure/results/'
S = sys.argv[1] if len(sys.argv) > 1 else 'S3'
rows = list(csv.DictReader(open(M + S + '_all.tsv'), delimiter='\t'))
# per-host per-step cost from candidate-free machines (pure sim + record copying)
rate = {}
for h in ('host_c', 'host_b'):
    z = [r for r in rows if r['host'] == h and r['candidates'] == '0' and r['reason'] == 'OutOfTime']
    rate[h] = sum(float(r['time_s']) for r in z) / sum(int(r['sim_steps']) for r in z)
def stage(r):
    if r['result'] == 'DECIDED': return 'DECIDED'
    p = 'RM' if r['reason'] == 'RecordMemory' else 'OT'
    if r['candidates'] == '0': return p + ':noprog'
    if r['split_ok'] == '0': return p + ':splitfail'
    return p + ':cyclefail'
tot = sum(float(r['time_s']) for r in rows)
print(f'# {S}: n={len(rows)} total {tot:.0f} core-s; per-step cost (candidate-free OOT machines) ' + ', '.join(f'{h} {1e9*v:.2f} ns' for h, v in rate.items()))
def table(key, title):
    g = collections.defaultdict(lambda: [0, 0.0, 0.0, []])
    for r in rows:
        k = key(r); t = float(r['time_s']); b = min(t, int(r['sim_steps']) * rate[r['host']])
        g[k][0] += 1; g[k][1] += t; g[k][2] += b; g[k][3].append(t)
    print(f'\n## {title}\n| group | n | n% | core-s | time% | mean s | p50 | p99 | max | sim-base% of group | extra (search) core-s |')
    print('|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|')
    for k in sorted(g, key=lambda k: -g[k][1]):
        n, t, b, ts = g[k]; ts.sort()
        q = lambda p: ts[min(n - 1, math.ceil(p * n) - 1)]
        print(f'| {k} | {n} | {100*n/len(rows):.1f} | {t:.0f} | {100*t/tot:.1f} | {t/n:.3f} | {q(.5):.3f} | {q(.99):.2f} | {ts[-1]:.1f} | {100*b/t:.0f} | {t-b:.0f} |')
table(lambda r: r['result'] + ':' + r['reason'], 'by result:reason')
table(stage, 'by failure stage (noprog = no quadratic progression, splitfail, cyclefail)')
table(lambda r: r['class'], 'by empirical class')
table(lambda r: r['class'][0] + ('/' + stage(r).split(':')[-1]), 'by class letter x stage')
# concentration: share of time from top-k% slowest
ts = sorted((float(r['time_s']) for r in rows), reverse=True)
print('\n## time concentration (slowest machines)\n| slowest | share of total time |\n|---|---:|')
for f in (0.001, 0.01, 0.05, 0.1, 0.25, 0.5):
    k = int(f * len(ts)); print(f'| {100*f:g}% | {100*sum(ts[:k])/tot:.1f}% |')
