#!/usr/bin/env python3
"""gen_variant.py OUTDIR [K]: bench proof files (mXX.v, neg_*.v, info_*.v, coqflags) using BitPack.BP
(bp_TC_spec / bp_CY_spec). Certificate: T (busycoq iteration budget), P, |d|, sign(d) from bench.tsv."""
import os, sys
D = sys.argv[1]; os.makedirs(D, exist_ok=True)
MODE = sys.argv[2] if len(sys.argv) > 2 else 'tc2'
BENCH = '$WORK/tools_bb7/coqopt/bench/bench.tsv'
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'final')
rows = [l.rstrip('\n').split('\t') for l in open(BENCH)][1:]
by = {r[0]: r for r in rows}
HDR = ('Require Import List. Import ListNotations.\nFrom BusyCoq Require Import Individual72.\n'
       'Require Import NArith.\nFrom BusyCoq Require Import TC72.\nFrom BitPack Require Import BP BPTC.\n')
def tc(T, P, d):
    f = 'bp_TC2_spec' if MODE == 'tc2' else 'bp_TC_spec'
    return f'{f} _ {T}%N {P}%N {abs(d)} {"R" if d > 0 else "L"}'
def cy(T, n0, P=None):
    if MODE == 'tc2': return f'bp_CY2_spec _ {T}%N {P if P is not None else n0 - 1}%N {n0}%N'
    return f'bp_CY_spec _ {T}%N (N.to_nat {n0}%N)'
def lemma(tm, app):
    return (HDR + f'Lemma nh_1: ~halts (TM_from_str "{tm}") c0.\n'
            f'Proof. apply ({app}). vm_cast_no_check (eq_refl true). Time Qed.\nPrint Assumptions nh_1.\n')
for r in rows:
    id_, tm, kind, T, P, n0, d = r[0], r[1], r[2], int(r[3]), int(r[4]), int(r[5]), int(r[6])
    app = tc(T, P, d) if kind == 'TC' else cy(T, n0, P)
    open(os.path.join(D, id_ + '.v'), 'w').write(lemma(tm, app))
m02, m06, m08, m14 = by['m02'], by['m06'], by['m08'], by['m14']
HALT = '1RB0LE_1LC1RF_0RB1RD_1LE1LD_0LB0LC_0RG1RA_---1RA'
neg = {
  'neg_T':     (m02[1], tc(1000, int(m02[4]), int(m02[6]))),
  'neg_P':     (m06[1], tc(int(m06[3]), int(m06[4]) - 1, int(m06[6]))),
  'neg_d':     (m06[1], tc(int(m06[3]), int(m06[4]), int(m06[6]) + 1)),
  'neg_sgn':   (m06[1], tc(int(m06[3]), int(m06[4]), -int(m06[6]))),
  'neg_P2':    (m08[1], tc(int(m08[3]), int(m08[4]) + 1, int(m08[6]))),
  'neg_sgn2':  (m08[1], tc(int(m08[3]), int(m08[4]), -int(m08[6]))),
  'info_Tm1b':    (m08[1], tc(int(m08[3]) - 1, int(m08[4]), int(m08[6]))),
  'neg_n0':    (m14[1], cy(int(m14[3]), 1)),
  'neg_halt':  (HALT, tc(184913142 + 10, 1, 1)),
  'neg_haltc': (HALT, cy(184913142 + 10, 1000)),
  'info_Tm1':  (by['m01'][1], tc(int(by['m01'][3]) - 1000, int(by['m01'][4]), int(by['m01'][6]))),
}
for k, (tm, app) in neg.items():
    open(os.path.join(D, k + '.v'), 'w').write(lemma(tm, app))
# neg.tsv in run.sh lives in bench/; our extra controls need rows there -> we pass our own copy via run_bp.sh
open(os.path.join(D, 'neg_extra.tsv'), 'w').write(''.join(f'{k}\t{v[0]}\n' for k, v in neg.items()))
open(os.path.join(D, 'coqflags'), 'w').write(f'-Q $WORK/tools_bb7/coqopt/lib BusyCoq -Q {SRC} BitPack\n')
