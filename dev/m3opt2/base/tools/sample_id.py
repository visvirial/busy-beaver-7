#!/usr/bin/env python3
# sample_id.py: identification sample (seed fixed) from production rows prod/s{3,4}_all.tsv.gz
# writes sets/id3.in, sets/id4.in (+ .meta with shard and production row)
import gzip, random, math, os, collections
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def load(f):
    for l in gzip.open(f, 'rt'):
        x = l.rstrip('\n').split('\t'); yield x
def stratum(x):
    so = int(x[19]); return x[2][0] + str(0 if so == 0 else int(math.log10(so)) + 1)
rng = random.Random(20261205)
for stage, f in (('3', 's3_all.tsv.gz'), ('4', 's4_all.tsv.gz')):
    rows = list(load(f'{D}/prod/{f}'))
    pick = {}
    uni = rng.sample(range(len(rows)), 400 if stage == '3' else 100)
    for i in uni: pick[i] = 'uniform'
    by = collections.defaultdict(list)
    for i, x in enumerate(rows): by[stratum(x)].append(i)
    if stage == '3':
        for st, cap, n in (('D2', 60, 40), ('D3', 60, 40), ('D4', 60, 40), ('U2', 60, 30), ('U3', 60, 40), ('U4', 60, 40),
                           ('D5', 300, 10), ('U5', 300, 10), ('D6', 1e9, 0)):
            c = [i for i in by[st] if float(rows[i][20]) <= cap]
            for i in rng.sample(c, min(n, len(c))): pick.setdefault(i, 'heavy:' + st)
    else:
        top = sorted(range(len(rows)), key=lambda i: -float(rows[i][20]))[:2000]
        top = [i for i in top if float(rows[i][20]) <= 60]
        for i in rng.sample(top, 20): pick.setdefault(i, 'tail')
        for st in ('D2', 'U2', 'U3'):
            for i in rng.sample(by[st], min(10, len(by[st]))): pick.setdefault(i, 'heavy:' + st)
    with open(f'{D}/sets/id{stage}.in', 'w') as o, open(f'{D}/sets/id{stage}.meta', 'w') as m:
        for i in sorted(pick):
            o.write(rows[i][1] + '\n'); m.write(pick[i] + '\t' + '\t'.join(rows[i]) + '\n')
    print(stage, len(pick), 'old core-s %.0f' % sum(float(rows[i][20]) for i in pick))
