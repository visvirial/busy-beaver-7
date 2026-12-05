# analyze.py FEAT.tsv OURS.tsv IN_M2.tsv  -- compare qfeat features of our missed halters vs GPU-found controls, per step stratum
import sys, math, bisect
feat, ours_f = sys.argv[1], sys.argv[2]
ours = {l.split('\t')[0] for l in open(ours_f)}
rows = []
for l in open(feat):
    a = l.rstrip('\n').split('\t')
    tm, st, steps, it, edge, full, single, minb, maxb, minc, maxc, sigma = a[0], int(a[1]), *map(int, a[2:])
    span = maxc - minc + 1
    rows.append(dict(tm=tm, g='ours' if tm in ours else 'ctrl', status=st, steps=steps, iters=it,
                     spi=steps / it, edgefrac=edge / it, full32=full, span=span, exc=max(-minc, maxc),
                     blocks=maxb - minb + 1, sigma=sigma, left=-minc, right=maxc))
bad = [r for r in rows if r['status'] != 1]
print('rows', len(rows), 'not halted (should be 0):', len(bad))
KEYS = ['steps', 'iters', 'spi', 'edgefrac', 'span', 'exc', 'blocks', 'sigma']
def q(v, p): v = sorted(v); return v[min(len(v) - 1, int(p * len(v)))]
def mwu(a, b):  # Mann-Whitney U, normal approx z, and P(a>b)
    allv = sorted([(x, 0) for x in a] + [(x, 1) for x in b]); ranks = {}
    i = 0; R = [0.0, 0.0]
    while i < len(allv):
        j = i
        while j < len(allv) and allv[j][0] == allv[i][0]: j += 1
        r = (i + j + 1) / 2
        for k in range(i, j): R[allv[k][1]] += r
        i = j
    n1, n2 = len(a), len(b); U = R[0] - n1 * (n1 + 1) / 2
    z = (U - n1 * n2 / 2) / math.sqrt(n1 * n2 * (n1 + n2 + 1) / 12)
    return z, U / (n1 * n2)
for lo, hi, name in [(2.6e8, 2 ** 30, 'lo [2.6e8,2^30)'), (2 ** 30, 3.92e9, 'hi [2^30,3.92e9)'), (2.6e8, 3.92e9, 'all')]:
    S = [r for r in rows if lo <= r['steps'] < hi]
    O = [r for r in S if r['g'] == 'ours']; C = [r for r in S if r['g'] == 'ctrl']
    print('\n== stratum %s: ours %d, ctrl %d' % (name, len(O), len(C)))
    print('%-9s %s' % ('feature', '  group  q10        q25        med        q75        q90        max     | MWU z, P(ours>ctrl)'))
    for k in KEYS:
        for g, G in (('ours', O), ('ctrl', C)):
            v = [r[k] for r in G]
            line = '%-9s %5s ' % (k, g) + ' '.join('%10.4g' % q(v, p) for p in (.1, .25, .5, .75, .9, 1.0))
            if g == 'ctrl':
                z, p = mwu([r[k] for r in O], [r[k] for r in C]); line += '  | z=%+.2f P=%.2f' % (z, p)
            print(line)
# miss fraction by iteration bin (lo stratum; ours = M2 sample of 1/63 of the list, ctrl = sample of GPU halters)
print('\n== iteration-bin miss estimate, lo stratum (ours scaled x63.3 = 12.66M/200k; ctrl scaled to 192,967 GPU halters)')
S = [r for r in rows if 2.6e8 <= r['steps'] < 2 ** 30]
m2 = {l.split('\t')[0] for l in open(sys.argv[3])}
O = [r for r in S if r['tm'] in m2]; C = [r for r in S if r['g'] == 'ctrl']
print('M2 ours in lo stratum', len(O))
for key, edges in (('iters', [0, 3e7, 1e8, 2e8, 3e8, 5e8, 2e9]), ('spi', [0, 1.5, 2, 3, 5, 10, 40]), ('span', [0, 1e3, 5e3, 1e4, 2e4, 4e4, 2e5])):
    print(key)
    for a, b in zip(edges, edges[1:]):
        no = sum(1 for r in O if a <= r[key] < b); nc = sum(1 for r in C if a <= r[key] < b)
        mo = no * 12662080 / 200000; mc = nc * 192967 / len(C)
        print('  [%8.3g,%8.3g): ours %3d ctrl %4d  -> est missed %7.0f found %7.0f  miss rate %.1f%%' % (a, b, no, nc, mo, mc, 100 * mo / (mo + mc) if mo + mc else float('nan')))
