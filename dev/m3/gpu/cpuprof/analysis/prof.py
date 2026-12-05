#!/usr/bin/env python3
"""Aggregate the instrumented run (prof/prof_S3.tsv) with stratum weights -> population time breakdown."""
import csv, collections
B = '$WORK/tools_bb7/m3/gpu/cpuprof/prof/'
M = '$WORK/tools_bb7/m3/bouncer/measure/results/S3_all.tsv'
ref = {r['tm']: r for r in csv.DictReader(open(M), delimiter='\t')}
st = {r['tm']: r for r in csv.DictReader(open(B + 'sample200_strata.tsv'), delimiter='\t')}
rows = [r for r in csv.DictReader((l for l in open(B + 'prof_S3.tsv') if not l.startswith('# ')), delimiter='\t')]
cnt = collections.Counter(st[r['tm']]['stratum'] for r in rows)
w = {r['tm']: int(st[r['tm']]['N_stratum']) / cnt[st[r['tm']]['stratum']] for r in rows}
comp = ['t_sim', 't_rec', 't_prog', 't_split', 't_cycle']
def other(r): return float(r['time_s']) - sum(float(r[c]) for c in comp)
def stage(r):
    if r['result'] == 'DECIDED': return 'DECIDED'
    if r['candidates'] == '0': return 'noprog'
    if r['split_ok'] == '0': return 'splitfail'
    return 'cyclefail'
agree = sum(1 for r in rows if r['result'] == ref[r['tm']]['result'])
print(f'# n={len(rows)} sample machines, result agreement with S3 run: {agree}/{len(rows)}')
tt = sum(float(r['time_s']) for r in rows); to = sum(float(ref[r['tm']]['time_s']) for r in rows)
print(f'# sample raw time: instrumented {tt:.0f} s vs original S3 {to:.0f} s (ratio {tt/to:.2f}; different load/host)')
def table(key, title):
    g = collections.defaultdict(lambda: collections.Counter())
    for r in rows:
        k = key(r); g[k]['n'] += 1; g[k]['N'] += w[r['tm']]
        for c in comp: g[k][c] += w[r['tm']] * float(r[c])
        g[k]['other'] += w[r['tm']] * other(r); g[k]['tot'] += w[r['tm']] * float(r['time_s'])
    T = sum(v['tot'] for v in g.values())
    print(f'\n## {title} (weighted to the 19,570 residual)\n| group | sample n | pop. N | time % of all | sim % | record copy % | progression search % | split % | symbolic cycle % | other (alloc/free) % |')
    print('|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|')
    for k in sorted(g, key=lambda k: -g[k]['tot']):
        v = g[k]; t = v['tot']
        print(f'| {k} | {v["n"]} | {v["N"]:.0f} | {100*t/T:.1f} | ' + ' | '.join(f'{100*v[c]/t:.1f}' for c in comp + ['other']) + ' |')
table(lambda r: 'ALL', 'overall')
table(stage, 'by stage')
table(lambda r: ref[r['tm']]['class'][0], 'by class letter')
table(lambda r: st[r['tm']]['stratum'], 'by S3 time stratum (s)')
# memory: record bytes
print('\n## record memory (bytes of stored record tapes) by stratum: p50 / max')
by = collections.defaultdict(list)
for r in rows: by[st[r['tm']]['stratum']].append(int(r['rec_bytes']))
for k, v in by.items(): v.sort(); print(f'  {k}: p50 {v[len(v)//2]/1e6:.1f} MB, max {v[-1]/1e6:.1f} MB')
print('\n## search detail: candidates / split calls / cycle calls (p50, max) by stage')
by = collections.defaultdict(list)
for r in rows: by[stage(r)].append((int(r['candidates']), int(r['n_split']), int(r['n_cycle'])))
for k, v in by.items():
    for i, nm in enumerate(('candidates', 'split calls', 'cycle calls')):
        xs = sorted(x[i] for x in v); print(f'  {k} {nm}: p50 {xs[len(xs)//2]}, max {xs[-1]}')
