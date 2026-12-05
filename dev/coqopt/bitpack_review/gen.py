#!/usr/bin/env python3
# gen.py OUTDIR MODE   MODE = new | base ; writes mXX.v from bench.tsv (reviewer's own generator)
import sys, os
out, mode = sys.argv[1], sys.argv[2]
HDR = ("Require Import List. Import ListNotations.\nFrom BusyCoq Require Import Individual72.\n"
       "Require Import NArith.\nFrom BusyCoq Require Import TC72.\n")
for line in open('$WORK/tools_bb7/coqopt/bench/bench.tsv'):
    f = line.rstrip('\n').split('\t')
    if f[0] == 'id': continue
    i, tm, kind, T, P, n0, d = f[:7]
    if mode == 'new':
        h = HDR + "From BitPack Require Import BP BPTC.\n"
        if kind == 'TC':
            dd = int(d); pf = "apply (bp_TC2_spec _ %s%%N %s%%N %d %s)." % (T, P, abs(dd), 'R' if dd > 0 else 'L')
        else:
            pf = "apply (bp_CY2_spec _ %s%%N %s%%N %s%%N)." % (T, P, n0)
    else:
        h = HDR
        if kind == 'TC':
            pf = "apply (decide_TC_spec _ [([%s%%N],O)])." % T
        else:
            pf = "apply (decide_TC_spec _ [([%s%%N],N.to_nat %s%%N)])." % (T, n0)
    open(os.path.join(out, i + '.v'), 'w').write(
        h + 'Lemma nh_1: ~halts (TM_from_str "%s") c0.\nProof. %s vm_cast_no_check (eq_refl true). Time Qed.\nPrint Assumptions nh_1.\n' % (tm, pf))
