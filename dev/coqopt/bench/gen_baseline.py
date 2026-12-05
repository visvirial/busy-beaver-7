#!/usr/bin/env python3
"""gen_baseline.py: write baseline/mXX.v (current TC72 proof style, one lemma nh_1 per file) and
baseline/neg_*.v negative controls from bench.tsv."""
import os
D = os.path.dirname(os.path.abspath(__file__))
HDR = """Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
"""
def lemma(tm, cert):
    return (f'Lemma nh_1: ~halts (TM_from_str "{tm}") c0.\n'
            f'Proof. apply (decide_TC_spec _ [{cert}]). vm_cast_no_check (eq_refl true). Time Qed.\n'
            'Print Assumptions nh_1.\n')
def cert(kind, T, n0):
    return f'([{T}%N],O)' if kind == 'TC' else f'([{T}%N],N.to_nat {n0}%N)'
out = os.path.join(D, 'baseline'); os.makedirs(out, exist_ok=True)
rows = [l.rstrip('\n').split('\t') for l in open(os.path.join(D, 'bench.tsv'))][1:]
by = {r[0]: r for r in rows}
for r in rows:
    i, tm, kind, T, P, n0 = r[:6]
    open(os.path.join(out, i + '.v'), 'w').write(HDR + lemma(tm, cert(kind, T, n0)))
# negative controls (must FAIL): budget too small, cycle length too small, halting machine
neg = {
  'neg_T': (by['m02'][1], cert('TC', 1000, 0)),
  'info_Tm1': (by['m01'][1], cert('TC', int(by['m01'][3]) - 1000, 0)),
  'neg_n0': (by['m14'][1], cert('CYCLER', by['m14'][3], 1)),
  'neg_halt': ('1RB0LE_1LC1RF_0RB1RD_1LE1LD_0LB0LC_0RG1RA_---1RA', cert('TC', 184913142 + 10, 0)),
}
for k, (tm, c) in neg.items():
    open(os.path.join(out, k + '.v'), 'w').write(HDR + lemma(tm, c))
# the halting control's TM, recorded so run.sh can check the statement
open(os.path.join(D, 'neg.tsv'), 'w').write('id\ttm\n' + ''.join(f'{k}\t{v[0]}\n' for k, v in neg.items()))
