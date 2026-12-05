#!/usr/bin/env python3
"""Sample fresh production machines for the cycshift review (seed differs from review_cycstep; machines in the
m3opt2/base corpora and review_cycstep sets are excluded). Writes sets/<name>.in/.prod (production rows)/.certs."""
import gzip, glob, os, random, sys
R = os.path.expanduser('$WORK/tools_bb7/m3/run/results')
M = os.path.expanduser('$TMPWORK/m3opt2')
OUT = M + '/review_cycshift/sets'
rng = random.Random(4242)
seen = set()
for f in glob.glob(M + '/base/**/*.in', recursive=True) + glob.glob(M + '/review_cycstep/sets/*.in'):
    for l in open(f):
        seen.add(l.strip())
print('excluded', len(seen), file=sys.stderr)

def load(stage, nshards):
    shards = sorted(glob.glob(f'{R}/s*/{stage}/dec.tsv.gz'))
    shards = rng.sample(shards, min(nshards, len(shards)))
    rows, certs = [], {}
    for f in shards:
        for l in gzip.open(f, 'rt'):
            if l.startswith('#') or l.startswith('tm\t'):
                continue
            c = l.rstrip('\n').split('\t')
            if c[0] not in seen:
                rows.append(c)
        for l in open(f.replace('dec.tsv.gz', 'dec.certs')):
            certs[l.split(' ', 1)[0]] = l
    return rows, certs

def emit(name, rows, certs):
    rows = list({r[0]: r for r in rows}.values())
    with open(f'{OUT}/{name}.in', 'w') as fi, open(f'{OUT}/{name}.prod', 'w') as fp, open(f'{OUT}/{name}.certs', 'w') as fc:
        for r in rows:
            fi.write(r[0] + '\n'); fp.write('\t'.join(r) + '\n')
            if r[0] in certs:
                fc.write(certs[r[0]])
    print(name, len(rows), sum(r[1] == 'DECIDED' for r in rows), file=sys.stderr)

f = float
s3, c3 = load('s3', 120)
print('s3 rows', len(s3), file=sys.stderr)
emit('v3_uni', rng.sample(s3, 600), c3)
cu = [r for r in s3 if r[1] == 'UNDECIDED' and r[18] != '-' and int(r[18]) >= 30 and f(r[19]) <= 15]
emit('v3_cycu', rng.sample(cu, min(200, len(cu))), c3)
dec = [r for r in s3 if r[1] == 'DECIDED' and f(r[19]) <= 30]
top = sorted(dec, key=lambda r: -int(r[13]))[:60]   # most shift rules
big = sorted(dec, key=lambda r: -int(r[14]))[:40]   # largest cycle_base_steps
emit('v3_dshift', top + big + rng.sample(dec, min(150, len(dec))), c3)
s4, c4 = load('s4', 300)
print('s4 rows', len(s4), file=sys.stderr)
d4 = [r for r in s4 if r[1] == 'DECIDED' and f(r[19]) <= 60]
u4 = [r for r in s4 if r[1] == 'UNDECIDED' and f(r[19]) <= 40 and r[18] != '-' and int(r[18]) >= 5]
emit('v4_mix', rng.sample(d4, min(80, len(d4))) + rng.sample(u4, min(60, len(u4))), c4)
