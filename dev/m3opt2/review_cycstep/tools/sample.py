#!/usr/bin/env python3
"""Sample fresh production machines (not in any m3opt2/base corpus) for the cycstep review.
Writes sets/<name>.in, sets/<name>.prod (production rows) and sets/<name>.certs (production cert lines)."""
import gzip, glob, os, random, sys
R = os.path.expanduser('$WORK/tools_bb7/m3/run/results')
B = os.path.expanduser('$TMPWORK/m3opt2/base')
OUT = os.path.expanduser('$TMPWORK/m3opt2/review_cycstep/sets')
rng = random.Random(20261205)
seen = set()
for f in glob.glob(B + '/**/*.in', recursive=True):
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
            if c[0] in seen:
                continue
            rows.append(c)
        cf = f.replace('dec.tsv.gz', 'dec.certs')
        for l in open(cf):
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
s3, c3 = load('s3', 150)
print('s3 rows', len(s3), file=sys.stderr)
emit('r3_uni', rng.sample(s3, 400), c3)
dh = [r for r in s3 if r[1] == 'DECIDED' and 3 < f(r[19]) <= 40]
emit('r3_dheavy', rng.sample(dh, min(300, len(dh))), c3)
uh = [r for r in s3 if r[1] == 'UNDECIDED' and r[18] != '-' and int(r[18]) >= 300 and f(r[19]) <= 40]
emit('r3_uheavy', rng.sample(uh, min(150, len(uh))), c3)
dec = [r for r in s3 if r[1] == 'DECIDED' and f(r[19]) <= 60]
emit('r3_nsplit', sorted(dec, key=lambda r: -int(r[12]))[:40] + sorted(dec, key=lambda r: -int(r[13]))[:40], c3)
rm = [r for r in s3 if r[7] == 'RecordMemory' and f(r[19]) <= 40]
emit('r3_recmem', rng.sample(rm, min(40, len(rm))), c3)
s4, c4 = load('s4', 400)
print('s4 rows', len(s4), file=sys.stderr)
d4 = [r for r in s4 if r[1] == 'DECIDED' and f(r[19]) <= 120]
u4 = [r for r in s4 if r[1] == 'UNDECIDED' and f(r[19]) <= 60 and r[18] != '-' and int(r[18]) >= 5]
emit('r4_mix', rng.sample(d4, min(60, len(d4))) + rng.sample(u4, min(40, len(u4))), c4)
print('max nsplit s3', max(int(r[12]) for r in s3 if r[1] == 'DECIDED'), 'max nsplit s4',
      max((int(r[12]) for r in s4 if r[1] == 'DECIDED'), default=0), file=sys.stderr)
