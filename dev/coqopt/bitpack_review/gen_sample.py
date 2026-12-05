#!/usr/bin/env python3
# gen_sample.py OUTDIR SEED NTC : all CYCLER certs (2 files) + NTC random TC certs (2 files) + largest-T TC cert
import sys, glob, random, os
out, seed, ntc = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rows = []
for f in sorted(glob.glob('$WORK/tools_bb7/pubrepo/certs/*.tsv')):
    for line in open(f):
        x = line.rstrip('\n').split('\t')
        if x[0] == 'tm': continue
        rows.append(x)
cy = [r for r in rows if r[1] == 'CYCLER']
tc = [r for r in rows if r[1] == 'TC']
rnd = random.Random(seed); pick = rnd.sample(tc, ntc)
big = max(tc, key=lambda r: int(r[7]) + 2 * int(r[3]))
HDR = ("Require Import List. Import ListNotations.\nFrom BusyCoq Require Import Individual72.\n"
       "Require Import NArith.\nFrom BusyCoq Require Import TC72.\nFrom BitPack Require Import BP BPTC.\n")
def pf(r):
    tm, kind, t0, p, d, L, R, T, n0 = r[:9]
    if kind == 'TC':
        dd = int(d); return "bp_TC2_spec _ %s%%N %s%%N %d %s" % (T, p, abs(dd), 'R' if dd > 0 else 'L')
    return "bp_CY2_spec _ %s%%N %s%%N %s%%N" % (T, p, n0)
def write(name, rs):
    s = HDR
    with open(os.path.join(out, name + '.tsv'), 'w') as g:
        for i, r in enumerate(rs, 1):
            s += 'Lemma nh_%d: ~halts (TM_from_str "%s") c0.\nProof. apply (%s). vm_cast_no_check (eq_refl true). Time Qed.\n' % (i, r[0], pf(r))
            g.write('nh_%d\t%s\t%s\t%s\n' % (i, r[0], r[1], '\t'.join(r[2:9])))
    s += ''.join('Print Assumptions nh_%d.\n' % i for i in range(1, len(rs) + 1))
    open(os.path.join(out, name + '.v'), 'w').write(s)
h = len(cy) // 2
write('cyA', cy[:h]); write('cyB', cy[h:])
write('tcA', pick[:ntc // 2]); write('tcB', pick[ntc // 2:]); write('big', [big])
print(len(cy), ntc, big[:9])
