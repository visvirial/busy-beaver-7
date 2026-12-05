#!/usr/bin/env python3
# sample/mk.py: write sample/f_XX.v (20 VMTC72 lemmas each) and sample/chk.v (statement + assumptions check)
import os
D = os.path.dirname(os.path.abspath(__file__))
HDR = """Require Import List. Import ListNotations.
From BusyCoq Require Import Individual72.
Require Import NArith.
From BusyCoq Require Import TC72.
"""
rows = [l.rstrip('\n').split('\t') for l in open(os.path.join(D, 'certs2.tsv'))]
files = []
for fi in range(0, len(rows), 20):
    name = f'f_{fi//20:02d}'; files.append(name)
    with open(os.path.join(D, name + '.v'), 'w') as f:
        f.write(HDR + 'From BusyCoq Require Import VMTC72.\n')
        for i, r in enumerate(rows[fi:fi+20]):
            f.write(f'Lemma nh_{i+1}: ~halts (TM_from_str "{r[1]}") c0.\n'
                    f'Proof. apply (vcheck_spec _ {r[3]}%N {r[4]}%N {r[5]}%N {r[6]}%N). vm_cast_no_check (eq_refl true). Time Qed.\n')
with open(os.path.join(D, 'chk.v'), 'w') as f:
    f.write(HDR)
    for fi, name in enumerate(files):
        f.write(f'Require Sample.{name}.\n')
    for fi, name in enumerate(files):
        for i, r in enumerate(rows[fi*20:fi*20+20]):
            f.write(f'Definition c_{fi}_{i+1} : ~halts (TM_from_str "{r[1]}") c0 := Sample.{name}.nh_{i+1}.\n')
    f.write('Definition all_ok := (' + ', '.join(f'c_{fi}_{i+1}' for fi in range(len(files)) for i in range(len(rows[fi*20:fi*20+20]))) + ').\nPrint Assumptions all_ok.\n')
print(' '.join(files))
