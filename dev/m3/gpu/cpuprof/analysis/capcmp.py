#!/usr/bin/env python3
"""Weighted population CPU time of the 200-sample run with --max-candidates caps, plus decided loss on S3 full sample."""
import csv, collections
B = '$WORK/tools_bb7/m3/gpu/cpuprof/prof/'
st = {r['tm']: r for r in csv.DictReader(open(B + 'sample200_strata.tsv'), delimiter='\t')}
S3 = list(csv.DictReader(open('$WORK/tools_bb7/m3/bouncer/measure/results/S3_all.tsv'), delimiter='\t'))
def load(f): return {r['tm']: r for r in csv.DictReader((l for l in open(B + f) if not l.startswith('# ')), delimiter='\t')}
runs = {'none': load('prof_S3.tsv'), '10000': load('prof_S3_cap10000.tsv'), '1000': load('prof_S3_cap1000.tsv')}
cnt = collections.Counter(v['stratum'] for v in st.values())
w = {tm: int(v['N_stratum']) / cnt[v['stratum']] for tm, v in st.items()}
dec = [r for r in S3 if r['result'] == 'DECIDED']
base = None
print('| cap (max candidates) | weighted CPU s per machine | vs uncapped | full list core-h (x 3,902 scaling) | sim share | S3-decided lost (of 563) | lost by class |')
print('|---|---:|---:|---:|---:|---:|---|')
for cap, R in runs.items():
    T = sum(w[tm] * float(r['time_s']) for tm, r in R.items()) / 19570
    sim = sum(w[tm] * (float(r['t_sim']) + float(r['t_rec'])) for tm, r in R.items()) / 19570
    if base is None: base = T
    lost = [r for r in dec if cap != 'none' and int(r['candidates']) > int(cap)]
    print(f'| {cap} | {T:.3f} | {T/base:.3f} | {3902*T/base:.0f} | {100*sim/T:.0f}% | {len(lost)} | {dict(collections.Counter(r["class"] for r in lost))} |')
