#!/usr/bin/env python3
"""analyze.py behav_all.tsv classes20k.tsv e30_out27.tsv -> classes_residual.tsv, summary to stdout.
Behaviour classes of the sample20k residual (not TC/CYC/HALT in M1 measure). Heuristic, see README.txt."""
import sys, math
from collections import Counter, defaultdict

N_LIST = 12662080
N_SAMPLE = 20000


def wilson(k, n, z=1.96):
    p = k / n; den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    w = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return p, max(0, c - w), min(1, c + w)


def side_growth(cnts, kind):
    n6, n7, n8 = cnts
    if n8 == n7:
        return 'frozen'
    if n6 == 0 or n7 == 0:
        return 'log' if n8 < 64 else 'other'
    a = (math.log10(n7 / n6) + math.log10(n8 / n7)) / 2
    if a < 0.15: return 'log'
    if a < 0.4: return 'subsqrt'
    if a < 0.6: return 'sqrt'
    if a < 0.85: return 'mid'
    return 'linear'


gcls = {l.split('\t')[0]: l.split('\t')[1] for l in open(sys.argv[2])}
out27 = set()
for l in open(sys.argv[3]):
    r = l.split('\t')
    if r[1] == 'UNKNOWN': out27.add(r[0])

rows = []
for l in open(sys.argv[1]):
    r = l.rstrip('\n').split('\t')
    tm = r[0]
    span = int(r[2])
    sides = {}
    for key, (ki, Pi, Ci, coli, fi, ci) in {'R': (4, 5, 6, 13, 16, 18), 'L': (9, 10, 11, 14, 17, 19)}.items():
        cn = [int(x) for x in r[ci].split(',')]
        fa, fb = [int(x) for x in r[fi].split('/')]
        sides[key] = dict(kind=r[ki], P=int(r[Pi]), C=int(r[Ci]), col=r[coli], full=fa, nb=fb,
                          g=side_growth(cn, r[ki]))
    g = gcls[tm]
    lit, reps, sk = int(r[20]), int(r[21]), r[22]
    rho = lit / span
    act = [s for s in sides.values() if s['g'] != 'frozen']
    kinds = {s['kind'] for s in act}
    sw = [s for s in act if s['nb'] >= 8 and s['full'] >= 0.9 * s['nb']]
    sg = sorted(s['g'] for s in sides.values())
    if r[15] == '1':
        c = 'HALT'
    elif 'LIN' in kinds:
        c = 'A_TC-like(LIN records)'
    elif any(s['kind'] == 'QUAD' and s['col'] == '1' for s in act):
        c = 'B1_bouncer_exact(QUAD+shape)'
    elif 'QUAD' in kinds:
        c = 'B2_bouncer_QUAD_noshape'
    elif g == 'bounded':
        c = 'Z_bounded'
    elif g == 'sqrt':
        hyb = any(s['g'] == 'log' for s in sides.values())
        if rho < 0.05:
            c = 'C1_sqrt_regular+logside' if hyb else ('C2a_sqrt_regular_fewseg' if reps <= 10 else 'C2b_sqrt_regular_manyseg')
        else:
            c = 'D1_sqrt_semiregular' if rho < 0.2 else 'D2_sqrt_chaotic'
    elif g == 'subsqrt':
        c = 'E1_subsqrt_regular' if rho < 0.05 else 'E2_subsqrt_nonregular'
    elif g == 'log':
        c = 'F1_log_GEO_exact' if 'GEO' in kinds else 'F2_log_other'
    else:  # mid, linear, irregular
        c = 'G1_wide_regular' if rho < 0.05 else 'G2_wide_nonregular'
    rows.append((tm, c, g, span, sides, tm in out27, lit, reps, sk))

n = len(rows)
nres = N_LIST * n / N_SAMPLE
cc = Counter(x[1] for x in rows)
ex = defaultdict(list)
with open('classes_residual.tsv', 'w') as f:
    f.write('#tm\tclass\tgrowth\tspan@1e8\tR(kind,P,C,growth,full/bursts,shape)\tL(...)\tout27\tlit\treps\tskeleton\n')
    for tm, c, g, span, s, o, lit, reps, sk in rows:
        d = lambda x: f"{x['kind']},{x['P']},{x['C']},{x['g']},{x['full']}/{x['nb']},{x['col']}"
        f.write(f'{tm}\t{c}\t{g}\t{span}\t{d(s["R"])}\t{d(s["L"])}\t{int(o)}\t{lit}\t{reps}\t{sk}\n')
        if len(ex[c]) < 5: ex[c].append(tm)
print(f'residual n={n}  -> full residual ~{nres:,.0f} (= {N_LIST:,} * {n}/{N_SAMPLE})')
print('| class | n | % of residual | 95% CI | est. full residual |')
print('|---|---:|---:|---:|---:|')
for c in sorted(cc):
    p, lo, hi = wilson(cc[c], n)
    print(f'| {c} | {cc[c]} | {100*p:.2f}% | [{100*lo:.2f}, {100*hi:.2f}]% | {p*nres:,.0f} [{lo*nres:,.0f}-{hi*nres:,.0f}] |')
print('\ncross-tab class x growth:')
ct = Counter((x[1], x[2]) for x in rows)
for (c, g), v in sorted(ct.items()): print(f'  {c:34s} {g:10s} {v}')
print('\nside-growth pairs (sorted):')
sp = Counter(tuple(sorted((x[4]['R']['g'], x[4]['L']['g']))) for x in rows)
for k, v in sp.most_common(): print(f'  {k} {v}')
print('\nQUAD periods P (B1+B2):', Counter(s['P'] for x in rows if x[1].startswith('B') for s in x[4].values() if s['kind'] == 'QUAD').most_common(12))
print('GEO a (F1):', Counter(s['C'] for x in rows if x[1].startswith('F1') for s in x[4].values() if s['kind'] == 'GEO').most_common())
print('out27 (span>2^27 at 2^30 in gpulin) by class:', Counter(x[1] for x in rows if x[5]))
print('\nmedian lit/span per class:')
for c in sorted(cc):
    v = sorted(x[6] / x[3] for x in rows if x[1] == c); print(f'  {c:34s} {v[len(v)//2]:.4f}  median span {sorted(x[3] for x in rows if x[1]==c)[len(v)//2]}')
print('\nexamples:')
for c in sorted(ex):
    print(c); [print('  ' + t) for t in ex[c]]
