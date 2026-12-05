#!/usr/bin/env python3
"""How early are decided bouncers decided vs how long undecided run; concrete prefilter checks on S1/S2 features."""
import csv, math, collections
M = '$WORK/tools_bb7/m3/bouncer/measure/results/'
L = lambda S: {r['tm']: r for r in csv.DictReader(open(M + S + '_all.tsv'), delimiter='\t')}
S1, S2, S3 = L('S1'), L('S2'), L('S3')
def q(xs, p):
    xs = sorted(xs); return xs[min(len(xs) - 1, math.ceil(p * len(xs)) - 1)]
dec = [r for r in S3.values() if r['result'] == 'DECIDED']
und = [r for r in S3.values() if r['result'] != 'DECIDED']
print('## decided (S3, n=%d): steps actually needed vs simulated' % len(dec))
print('| quantity | p10 | p50 | p90 | p99 | max |\n|---|---:|---:|---:|---:|---:|')
need3 = [int(r['n0']) + int(r['cycle_base_steps']) for r in dec]          # 3rd record of triple ~ n0 + one cycle
need4 = [int(r['n0']) + 2 * int(r['cycle_base_steps']) for r in dec]      # >= 4th record (confirmation) ~ n0 + 2 cycles
for name, xs in [('n0', [int(r['n0']) for r in dec]), ('cycle base steps', [int(r['cycle_base_steps']) for r in dec]),
                 ('n0+cycle (3rd record)', need3), ('n0+2*cycle (~4th record, min. to find)', need4),
                 ('sim steps run', [int(r['sim_steps']) for r in dec]), ('records stored', [int(r['records']) for r in dec])]:
    print(f'| {name} | ' + ' | '.join(f'{q(xs,p):.3g}' for p in (.1, .5, .9, .99, 1)) + ' |')
print('\nwasted sim on decided machines: mean fraction of 1e8 steps after n0+2*cycle = %.1f%%' % (100 * sum(1 - min(1, x / 1e8) for x in need4) / len(dec)))
print('\n## cumulative: decided machines whose certificate needs <= N steps (n0+2*cycle)')
print('| N | decided by N | % of S3 decided |\n|---|---:|---:|')
for N in (2.5e5, 1e6, 3e6, 1e7, 3e7, 5e7, 1e8):
    k = sum(1 for x in need4 if x <= N); print(f'| {N:.1e} | {k} | {100*k/len(dec):.1f} |')
print('\n## undecided (S3, n=%d): all run to the limit' % len(und))
print('sim_steps: ' + ', '.join(f'p{int(p*100)}={q([int(r["sim_steps"]) for r in und],p):.3g}' for p in (.01, .1, .5)))
print('records: ' + ', '.join(f'p{int(p*100)}={q([int(r["records"]) for r in und],p):.3g}' for p in (.1, .5, .9, .99)))
print('records (decided): ' + ', '.join(f'p{int(p*100)}={q([int(r["records"]) for r in dec],p):.3g}' for p in (.1, .5, .9, .99)))

# --- concrete prefilters with features available at N=1e7 (S2 run) -----------------------------
print('\n## concrete prefilters using S2 (1e7-step) features; loss = S3-decided machines dropped')
tot3 = sum(float(r['time_s']) for r in S3.values())
def growth(tm):
    a, b = S1[tm], S2[tm]
    r1, t1 = int(a['records']), int(a['sim_steps']); r2 = int(b['records'])
    if t1 >= 1e7 or r1 < 2: return None
    return math.log(max(r2, 1) / r1) / math.log(1e7 / t1)
G = {tm: growth(tm) for tm in S3}
def evalf(name, drop):
    d = [tm for tm in S3 if S2[tm]['result'] != 'DECIDED' and drop(tm)]
    lost = sum(1 for tm in d if S3[tm]['result'] == 'DECIDED')
    saved = sum(float(S3[tm]['time_s']) - float(S2[tm]['time_s']) for tm in d)
    nondec = sum(1 for r in S3.values() if r['result'] != 'DECIDED')
    cls = collections.Counter(S3[tm]['class'][0] for tm in d)
    print(f'| {name} | {len(d)} | {100*len(d)/nondec:.1f} | {lost} | {saved:.0f} | {100*saved/tot3:.1f} | {dict(cls.most_common(6))} |')
print('| prefilter (drop if ...) | dropped | x = % of S3-undecided | S3-decided lost | CPU saved core-s (S3 - S2 time) | % of S3 total | dropped by class |')
print('|---|---:|---:|---:|---:|---:|---|')
evalf('S2 candidates == 0 (no quad. progression at 1e7)', lambda tm: S2[tm]['candidates'] == '0')
for th in (0.15, 0.25, 0.3, 0.35):
    evalf(f'span growth exponent (S1->S2) < {th}', lambda tm, th=th: G[tm] is not None and G[tm] < th)
evalf('growth < 0.3 OR S2 noprog', lambda tm: S2[tm]['candidates'] == '0' or (G[tm] is not None and G[tm] < 0.3))
evalf('S2 records < 2000', lambda tm: int(S2[tm]['records']) < 2000)
evalf('S2 records > 30000', lambda tm: int(S2[tm]['records']) > 30000)
dg = sorted(G[r['tm']] for r in dec if G[r['tm']] is not None)
print('\ngrowth exponent of S3-decided: min %.3f p1 %.3f p50 %.3f; S3-decided with S2 candidates==0: %d' % (dg[0], q(dg, .01), q(dg, .5), sum(1 for r in dec if S2[r['tm']]['candidates'] == '0')))
print('growth exponent by class (p10/p50/p90):')
bycls = collections.defaultdict(list)
for tm, g in G.items():
    if g is not None: bycls[S3[tm]['class']].append(g)
for c in sorted(bycls): print(f'  {c}: n={len(bycls[c])} {q(bycls[c],.1):.2f}/{q(bycls[c],.5):.2f}/{q(bycls[c],.9):.2f}')
