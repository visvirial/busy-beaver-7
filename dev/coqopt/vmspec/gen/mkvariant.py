#!/usr/bin/env python3
"""mkvariant.py CERTS.tsv OUTDIR [FastTC72|VMTC72] : write OUTDIR/mXX.v (FastTC72 proofs), negative controls, coqflags,
and add the controls' TMs to ../bench/neg.tsv (vmspec copy of the harness)."""
import os, sys
certs, out = sys.argv[1], sys.argv[2]
MOD = sys.argv[3] if len(sys.argv) > 3 else "FastTC72"
SPEC = {"FastTC72": "fcheck_spec", "VMTC72": "vcheck_spec"}[MOD]
HERE = os.path.dirname(os.path.abspath(__file__))
HDR = """Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
From BusyCoq Require Import %s.
""" % MOD
def lemma(tm, T, P, k, d):
    return (HDR + f'Lemma nh_1: ~halts (TM_from_str "{tm}") c0.\n'
            f'Proof. apply ({SPEC} _ {T}%N {P}%N {k}%N {d}%N). vm_cast_no_check (eq_refl true). Time Qed.\n'
            'Print Assumptions nh_1.\n')
os.makedirs(out, exist_ok=True)
rows = {}
for l in open(certs):
    f = l.rstrip('\n').split('\t')
    i, tm, kind, T, P, k, d, st = f[0], f[1], f[2], int(f[3]), int(f[4]), int(f[5]), int(f[6]), f[7]
    rows[i] = (tm, T, P, k, d)
    if st == 'OK':
        open(os.path.join(out, i + '.v'), 'w').write(lemma(tm, T, P, k, d))
open(os.path.join(out, 'coqflags'), 'w').write('-Q $WORK/tools_bb7/coqopt/vmspec/lib BusyCoq\n')
tm2, T2, P2, k2, d2 = rows['m02']
tm14, T14, P14, k14, d14 = rows['m14']
tm8, T8, P8, k8, d8 = rows['m08']
neg = {
  'neg_P':    (tm2, T2, P2 + 1, k2, d2),        # wrong period
  'neg_P2':   (tm2, T2, P2 - 1, k2, d2),
  'neg_Pdbl': (tm2, T2, 2 * P2, k2, d2),        # 2P is a valid period but shift must be 2d -> rejected with d
  'neg_d':    (tm2, T2, P2, k2, d2 + 1),        # wrong shift
  'neg_dm':   (tm2, T2, P2, k2, d2 - 1),
  'info_Tminus1': (tm2, T2 - 1, P2, k2, d2),    # t0 one step earlier: still a valid TC witness (info only)
  'neg_T2':   (tm2, T2 + 1, P2, k2, d2),
  'neg_k':    (tm2, T2, P2, k2 - 1, d2),        # too few kept cells behind the head
  'neg_P0':   (tm2, T2, 0, k2, d2),             # zero period
  'neg_cyc':  (tm14, T14, P14 + 1, k14, 0),     # cycler, wrong period
  'neg_cycd': (tm14, T14, P14, k14, 1),         # cycler with a shift
  'neg_T8':   (tm8, 1000, P8, k8, d8),          # early t0 (before the TC regime)
  'neg_halt': ('1RB0LE_1LC1RF_0RB1RD_1LE1LD_0LB0LC_0RG1RA_---1RA', 184913142 + 10, 1, 0, 0),
  'info_Pdbl_ok': (tm2, T2, 2 * P2, k2, 2 * d2), # 2P with 2d: valid, expected to PASS (info only)
}
for n, (tm, T, P, k, d) in neg.items():
    open(os.path.join(out, n + '.v'), 'w').write(lemma(tm, T, P, k, d))
nt = os.path.join(HERE, '..', 'bench', 'neg.tsv')
have = {l.split('\t')[0] for l in open(nt)}
with open(nt, 'a') as f:
    for n, v in neg.items():
        if n not in have: f.write(f'{n}\t{v[0]}\n')
