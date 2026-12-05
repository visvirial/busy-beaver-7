#!/usr/bin/env python3
"""gen_sample.py N_TC N_CY SEED [fb]: random certificates from pubrepo/certs -> s_XXXX.v (one lemma each) + sample.tsv.
fb=0: TC lemmas use bp_TC2x_spec ... false (chunked check only when P > PMIN) to measure its success rate."""
import glob, random, sys, os
nt, nc, seed = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
fb = (sys.argv[4] if len(sys.argv) > 4 else '1') == '1'
rows = []
for f in sorted(glob.glob('$WORK/tools_bb7/pubrepo/certs/b*.tsv')):
    for l in open(f):
        r = l.rstrip('\n').split('\t')
        if r[0] == 'tm': continue
        rows.append(r)
rnd = random.Random(seed)
tc = [r for r in rows if r[1] == 'TC']; cy = [r for r in rows if r[1] == 'CYCLER']
pick = rnd.sample(tc, nt) + rnd.sample(cy, min(nc, len(cy)))
HDR = ('Require Import List. Import ListNotations.\nFrom BusyCoq Require Import Individual72.\n'
       'Require Import NArith.\nFrom BusyCoq Require Import TC72.\nFrom BitPack Require Import BP BPTC.\n')
out = open('sample.tsv', 'w'); out.write('id\ttm\tkind\tT\tP\td\tn0\tsrc\n')
for i, r in enumerate(pick):
    tm, kind, t0, p, d, L, R, T, n0, file, lemma = r
    p, d, T, n0 = int(p), int(d), int(T), int(n0)
    if kind == 'TC':
        app = f'bp_TC2x_spec _ {T}%N {p}%N {abs(d)} {"R" if d > 0 else "L"} {"true" if fb else "false"}'
    else:
        app = f'bp_CY2_spec _ {T}%N {p}%N {n0}%N'
    sid = f's{i:04d}'
    open(sid + '.v', 'w').write(HDR + f'Lemma nh_1: ~halts (TM_from_str "{tm}") c0.\n'
        f'Proof. apply ({app}). vm_cast_no_check (eq_refl true). Time Qed.\n')
    out.write(f'{sid}\t{tm}\t{kind}\t{T}\t{p}\t{d}\t{n0}\t{file}:{lemma}\n')
