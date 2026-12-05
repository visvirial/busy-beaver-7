#!/usr/bin/env python3
# make_bench2.py: bench sets from the identification runs (runs/id{3,4}.prof of the a742cf7c prof build, host_a):
#   cycS3  10 S3 machines whose time is >= 50% symbolic cycle check, strata D4/D5 (decided) and U3/U4 (undecided),
#          new time 7-43 s each, chosen to span the fast/shift step mix (production cyc time: D 72%, U 28%)
#   cycS4  all 20 S4 machines of id4 with >= 50% cycle time
#   uniS3  the 400 uniform S3 machines of id3; uniS4 the 100 uniform S4 machines of id4
#   icS3 / icS4: small subsets for callgrind (3 + 3 machines)
import os
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def load(st):
    meta = [l.rstrip('\n').split('\t') for l in open(f'{D}/sets/id{st}.meta')]
    prof = [l.rstrip('\n').split('\t') for l in open(f'{D}/runs/id{st}.prof') if l.startswith('PROF\t')]
    return [(m, p) for m, p in zip(meta, prof)]
r3, r4 = load(3), load(4)
def t(p): return float(p[15])
def cyc(p): return t(p) > 0 and float(p[5]) / t(p) >= 0.5
def find(rows, kind, lo, hi):
    return min((x for x in rows if x[0][0] == kind and cyc(x[1]) and lo <= t(x[1]) <= hi), key=lambda x: t(x[1]))
pick3 = [find(r3, 'heavy:D5', 19, 20), find(r3, 'heavy:D5', 30, 31), find(r3, 'heavy:D5', 42, 43),
         find(r3, 'heavy:D4', 7.1, 7.3), find(r3, 'heavy:D4', 10.7, 10.9), find(r3, 'heavy:D4', 12.4, 12.6),
         find(r3, 'heavy:U4', 8.2, 8.35), find(r3, 'heavy:U4', 10.6, 10.8), find(r3, 'heavy:U4', 15.1, 15.3),
         find(r3, 'heavy:U3', 12.0, 12.2)]
sets = {
    'cycS3': pick3,
    'cycS4': [x for x in r4 if cyc(x[1])],
    'uniS3': [x for x in r3 if x[0][0] == 'uniform'],
    'uniS4': [x for x in r4 if x[0][0] == 'uniform'],
    'icS3': [find(r3, 'heavy:D4', 2.9, 3.05), find(r3, 'heavy:U4', 4.6, 4.8), find(r3, 'heavy:D4', 4.3, 4.45)],
}
c4 = sorted(sets['cycS4'], key=lambda x: t(x[1]))
sets['icS4'] = c4[:3]
os.makedirs(f'{D}/bench2', exist_ok=True)
with open(f'{D}/bench2/bench_info.tsv', 'w') as info:
    info.write('set\ttm\tkind\tprod_result\tprod_split_ok\tprod_time_s\tnew_time_s(id run)\tcycle_share\n')
    for s, rows in sets.items():
        with open(f'{D}/bench2/{s}.in', 'w') as o:
            for m, p in rows:
                o.write(m[2] + '\n')
                info.write(f'{s}\t{m[2]}\t{m[0]}\t{m[3]}\t{m[20]}\t{m[21]}\t{t(p):.2f}\t{float(p[5])/t(p) if t(p) else 0:.3f}\n')
        print(s, len(rows), 'new %.1f s' % sum(t(p) for m, p in rows), 'prod %.1f s' % sum(float(m[21]) for m, p in rows))
