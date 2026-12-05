#!/usr/bin/env python3
"""Select the stratified test corpus for bpf / bouncer7 equivalence checks (read-only on production results).

Writes corpus/<set>.in (one TM per line) and corpus/sets.tsv (set, tool, limits, quick flag).
Production rows of the selected machines are copied to corpus/prod/<set>.<tool>.tsv for a sanity
cross-check of the baseline (non-timing columns must agree with production).
"""
import gzip, os, random, sys

RUN = os.path.expanduser('$WORK/tools_bb7/m3/run')
TESTS = os.path.expanduser('$WORK/tools_bb7/m3/bouncer/port/tests')
REVIEW = os.path.expanduser('$WORK/tools_bb7/m3/gpu/review')
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'corpus')
os.makedirs(OUT + '/prod', exist_ok=True)
rng = random.Random(20261204)

def rows(path):
    op = gzip.open if path.endswith('.gz') else open
    with op(path, 'rt') as f:
        for l in f:
            if l.startswith('#') or l.startswith('tm\t') or not l.strip():
                continue
            yield l.rstrip('\n').split('\t')

def write(name, tms):
    with open(f'{OUT}/{name}.in', 'w') as f:
        for t in tms:
            f.write(t + '\n')
    return len(tms)

def samp(lst, n):
    lst = sorted(lst)
    return rng.sample(lst, min(n, len(lst)))

# ---------------- S3: shards s0004..s0013 ----------------
S3SH = [f's{i:04d}' for i in range(4, 14)]
bpf3, dec3 = {}, {}
for s in S3SH:
    for r in rows(f'{RUN}/results/{s}/s3/bpf.tsv.gz'):
        bpf3[r[0]] = r
    for r in rows(f'{RUN}/results/{s}/s3/dec.tsv.gz'):
        dec3[r[0]] = r
drop3 = [t for t, r in bpf3.items() if r[4] == '0']
cat = {}
for t, r in dec3.items():
    cat.setdefault(r[1] + ':' + r[7], []).append(t)
print('S3 pool:', {k: len(v) for k, v in cat.items()}, 'dropped', len(drop3), file=sys.stderr)
b7_3 = {}
b7_3['DECIDED'] = samp(cat['DECIDED:-'], 200)
b7_3['OOT'] = samp(cat['UNDECIDED:OutOfTime'], 800)
b7_3['RM'] = samp(cat['UNDECIDED:RecordMemory'], 100)
for k, v in cat.items():  # any rare category: take up to 30
    if k not in ('DECIDED:-', 'UNDECIDED:OutOfTime', 'UNDECIDED:RecordMemory'):
        b7_3['X_' + k] = samp(v, 30)
dropRM = [t for t in drop3 if bpf3[t][1] == 'RecordMemory']
b7_3['DROP'] = samp([t for t in drop3 if bpf3[t][1] != 'RecordMemory'], 80) + samp(dropRM, 20)
s3_b7 = sorted(set(sum(b7_3.values(), [])))
# bpf S3: all bouncer7-corpus survivors + 2000 total with dropped ones
rest = samp([t for t in drop3 if t not in set(s3_b7)], 2000 - len(s3_b7))
s3_bpf = sorted(set(s3_b7) | set(rest))
# quick subsets: smallest production times per stratum (cheap) plus a few random
def quick(lst, n, key):
    return sorted(lst, key=key)[:n]
tdec = lambda t: float(dec3[t][19]) if t in dec3 else 0.0
q3_b7 = sorted(set(quick(b7_3['DECIDED'], 20, tdec) + quick(b7_3['OOT'], 40, tdec) + quick(b7_3['RM'], 8, tdec)
                   + b7_3['DROP'][:8] + sum((v[:3] for k, v in b7_3.items() if k.startswith('X_')), [])))
q3_bpf = sorted(set(q3_b7) | set(rest[:150]))

# ---------------- S4: pilot shards s0000..s0003 ----------------
S4SH = ['s0000', 's0001', 's0002', 's0003']
bpf4, dec4 = {}, {}
certs4 = {}
for s in S4SH:
    for r in rows(f'{RUN}/results/{s}/s4/bpf.tsv.gz'):
        bpf4[r[0]] = r
    for r in rows(f'{RUN}/results/{s}/s4/dec.tsv.gz'):
        dec4[r[0]] = r
    for l in open(f'{RUN}/results/{s}/s4/dec.certs'):
        certs4[l.split()[0]] = l
cat4 = {}
for t, r in dec4.items():
    cat4.setdefault(r[1] + ':' + r[7], []).append(t)
print('S4 pool:', {k: len(v) for k, v in cat4.items()}, file=sys.stderr)
b7_4 = {'DECIDED': sorted(cat4['DECIDED:-']),
        'OOT': samp(cat4['UNDECIDED:OutOfTime'], 70),
        'RM': samp(cat4['UNDECIDED:RecordMemory'], 30)}
for k, v in cat4.items():
    if k not in ('DECIDED:-', 'UNDECIDED:OutOfTime', 'UNDECIDED:RecordMemory'):
        b7_4['X_' + k] = samp(v, 20)
s4_b7 = sorted(set(sum(b7_4.values(), [])))
drop4 = [t for t, r in bpf4.items() if r[4] == '0']
s4_bpf = sorted(set(s4_b7) | set(samp(drop4, 80)))
t4 = lambda t: float(dec4[t][19])
q4_b7 = sorted(set(quick(b7_4['DECIDED'], 6, t4) + quick(b7_4['OOT'], 3, t4) + quick(b7_4['RM'], 2, t4)))
q4_bpf = sorted(set(q4_b7) | set(samp(drop4, 10)))

# ---------------- edge cases ----------------
def lines(p):
    return [l.split()[0] for l in open(p) if l.strip() and not l.startswith('#')]
e_up = sorted(set(lines(f'{TESTS}/bb5_known.txt') + lines(f'{TESTS}/halt_bb7_m2_107.txt')
                  + lines(f'{TESTS}/bb5_hard_undecided_sample.txt') + lines(f'{REVIEW}/big5_mis.txt')
                  + lines(f'{TESTS}/ch40.txt') + samp(lines(f'{TESTS}/rand5.txt'), 2000)
                  + samp(lines(f'{TESTS}/rand6.txt'), 1000)))
e_mid = sorted(samp(list(bpf3), 400))            # S3-shard machines at small limits: OutOfSpace/RecordMemory/OOT
e_halt = sorted(set(lines(f'{TESTS}/halt_bb7_m2_107.txt')))  # halting 7-state machines at S3 limits

S3L = '--time-limit 100000000 --space-limit 262144 --max-record-mb 512'
S4L = '--time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048'
UPL = '--time-limit 250000 --space-limit 1024'
MIDL = '--time-limit 10000000 --space-limit 4096 --max-record-mb 16'
sets = [
    # name, tool, bpf-args / bouncer7-args, input list, quick?
    ('s3_bpf', 'bpf', '--first ' + S3L, s3_bpf, 0),
    ('s3_bpfall', 'bpf', S3L, s3_bpf, 0),
    ('s3_b7', 'b7', S3L, s3_b7, 0),
    ('s4_bpf', 'bpf', '--first ' + S4L, s4_bpf, 0),
    ('s4_b7', 'b7', S4L + ' --max-candidates 100', s4_b7, 0),
    ('q3_bpf', 'bpf', '--first ' + S3L, q3_bpf, 1),
    ('q3_bpfall', 'bpf', S3L, q3_bpf, 1),
    ('q3_b7', 'b7', S3L, q3_b7, 1),
    ('q4_bpf', 'bpf', '--first ' + S4L, q4_bpf, 1),
    ('q4_b7', 'b7', S4L + ' --max-candidates 100', q4_b7, 1),
    ('e_up_bpf', 'bpf', UPL, e_up, 2),
    ('e_up_bpffirst', 'bpf', '--first ' + UPL, e_up, 2),
    ('e_up_b7', 'b7', UPL, e_up, 2),
    ('e_mid_bpf', 'bpf', MIDL, e_mid, 2),
    ('e_mid_b7', 'b7', MIDL, e_mid, 2),
    ('e_halt_bpf', 'bpf', S3L, e_halt, 2),
    ('e_halt_b7', 'b7', S3L, e_halt, 2),
]
with open(f'{OUT}/sets.tsv', 'w') as f:
    f.write('# set\ttool\targs\tlevel(0=full only,1=quick+full,2=edge: quick+full)\tn\n')
    for name, tool, args, lst, q in sets:
        n = write(name, lst)
        f.write(f'{name}\t{tool}\t{args}\t{q}\t{n}\n')
        print(name, tool, n, file=sys.stderr)
# production rows for the cross-check
def dump(name, src, keys):
    with open(f'{OUT}/prod/{name}.tsv', 'w') as f:
        for t in keys:
            if t in src:
                f.write('\t'.join(src[t]) + '\n')
dump('s3_bpf', bpf3, s3_bpf); dump('s3_b7', dec3, s3_b7)
dump('s4_bpf', bpf4, s4_bpf); dump('s4_b7', dec4, s4_b7)
with open(f'{OUT}/prod/s4_b7.certs', 'w') as f:
    for t in s4_b7:
        if t in certs4:
            f.write(certs4[t])
cert3 = {}
for s in S3SH:
    for l in open(f'{RUN}/results/{s}/s3/dec.certs'):
        cert3[l.split()[0]] = l
with open(f'{OUT}/prod/s3_b7.certs', 'w') as f:
    for t in s3_b7:
        if t in cert3:
            f.write(cert3[t])
with open(f'{OUT}/strata.tsv', 'w') as f:
    for k, v in b7_3.items():
        for t in v: f.write(f's3\t{k}\t{t}\n')
    for k, v in b7_4.items():
        for t in v: f.write(f's4\t{k}\t{t}\n')
