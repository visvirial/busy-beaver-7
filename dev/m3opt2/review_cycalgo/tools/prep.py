#!/usr/bin/env python3
"""Build review input sets from production results (read-only) for the cycalgo review.

Outputs in sets/: NAME.in (machines), NAME.exp.tsv (production rows, all columns), NAME.exp.certs (production cert
lines), and bnd.tsv (machine, cycle-limit values) for the cycle-limit boundary test.
Seed fixed. Excludes machines already in the corpora used by cycalgo (base/corpus2, base/bench2, r1harness corpus).
"""
import gzip, os, random, glob, sys

RES = os.path.expanduser('$WORK/tools_bb7/m3/run/results')
SH = os.path.expanduser('$WORK/tools_bb7/m3/run/shards')
BASE = os.path.expanduser('$TMPWORK/m3opt2/base')
OUT = os.path.expanduser('$TMPWORK/m3opt2/review_cycalgo/sets')
rng = random.Random(20261205)

excl = set()
for f in glob.glob(BASE + '/corpus2/*.in') + glob.glob(BASE + '/bench2/*.in') + glob.glob(BASE + '/r1harness/corpus/**/*', recursive=True):
    if os.path.isfile(f):
        try:
            for line in open(f, errors='ignore'):
                t = line.split('\t')[0].split()[0] if line.strip() else ''
                if len(t) == 48:
                    excl.add(t)
        except Exception:
            pass
print('excluded', len(excl), file=sys.stderr)


def load(shard, stage):
    rows = []
    p = f'{RES}/{shard}/{stage}/dec.tsv.gz'
    if not os.path.exists(p):
        return [], {}
    with gzip.open(p, 'rt') as f:
        for line in f:
            if line.startswith('#') or line.startswith('tm\t'):
                continue
            c = line.rstrip('\n').split('\t')
            if c[0] in excl:
                continue
            rows.append(c)
    certs = {}
    cp = f'{RES}/{shard}/{stage}/dec.certs'
    if os.path.exists(cp):
        for line in open(cp):
            certs[line.split(' ', 1)[0]] = line
    return rows, certs


shards = sorted(os.path.basename(d) for d in glob.glob(RES + '/s[0-9]*'))
sel3 = rng.sample(shards, 50)
s4sh = [s for s in shards if os.path.exists(f'{RES}/{s}/s4/dec.tsv.gz')]
sel4 = rng.sample(s4sh, 120)

sets = {k: [] for k in ['uni3', 'cyc3', 'dec3', 'uni4', 'cyc4']}
certs_all = {}
for sh in sel3:
    rows, certs = load(sh, 's3')
    certs_all.update(certs)
    t = lambda c: float(c[19])
    sets['uni3'] += rng.sample(rows, min(120, len(rows)))
    sets['cyc3'] += [c for c in rows if 4 <= t(c) <= 40 and c[18] != '-' and int(c[18]) >= 30]
    sets['dec3'] += [c for c in rows if c[1] == 'DECIDED' and t(c) <= 20 and int(c[18]) >= 10]
for sh in sel4:
    rows, certs = load(sh, 's4')
    for k, v in certs.items():
        certs_all['S4:' + k] = v
    t = lambda c: float(c[19])
    sets['uni4'] += [c for c in rng.sample(rows, min(3, len(rows))) if t(c) <= 40]
    sets['cyc4'] += [c for c in rows if t(c) <= 40 and ((c[1] == 'DECIDED' and int(c[18]) >= 5) or int(c[18]) >= 60)]

caps = {'uni3': 6000, 'cyc3': 250, 'dec3': 250, 'uni4': 300, 'cyc4': 150}
for k, v in sets.items():
    seen = set(); vv = []
    for c in v:
        if c[0] not in seen:
            seen.add(c[0]); vv.append(c)
    rng.shuffle(vv)
    vv = vv[:caps[k]]
    s4 = k.endswith('4')
    with open(f'{OUT}/{k}.in', 'w') as fi, open(f'{OUT}/{k}.exp.tsv', 'w') as ft, open(f'{OUT}/{k}.exp.certs', 'w') as fc:
        for c in vv:
            fi.write(c[0] + '\n'); ft.write('\t'.join(c) + '\n')
            key = ('S4:' if s4 else '') + c[0]
            if c[1] == 'DECIDED':
                fc.write(certs_all[key])
    ndec = sum(c[1] == 'DECIDED' for c in vv)
    print(k, len(vv), 'decided', ndec, 'prod time', round(sum(float(c[19]) for c in vv), 1), file=sys.stderr)

# cycle-limit boundary: decided S3 machines (cheap), limits cbs-1, cbs, cbs+1 and two random lower values
pool = []
for sh in rng.sample([s for s in shards if s not in sel3], 40):
    rows, _ = load(sh, 's3')
    pool += [c for c in rows if c[1] == 'DECIDED' and float(c[19]) <= 3 and int(c[18]) >= 3]
rng.shuffle(pool)
with open(f'{OUT}/bnd.tsv', 'w') as f:
    for c in pool[:150]:
        cbs = int(c[14])
        lims = [cbs - 1, cbs, cbs + 1, int(cbs * rng.uniform(0.3, 0.99)), int(cbs * rng.uniform(0.9, 0.999))]
        f.write(c[0] + '\t' + ','.join(map(str, lims)) + '\n')
# raw shard lines (any machine, not only bpf survivors)
raw = []
for sh in rng.sample(shards, 20):
    lines = [l.strip() for l in open(f'{SH}/{sh}.txt') if l.strip()]
    raw += rng.sample(lines, 25)
with open(f'{OUT}/raw3.in', 'w') as f:
    f.write('\n'.join(raw) + '\n')
print('bnd', min(150, len(pool)), 'raw3', len(raw), file=sys.stderr)
