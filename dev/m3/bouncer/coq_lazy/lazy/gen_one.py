#!/usr/bin/env python3
"""One cert line (bouncer7 --certs format) -> standalone Coq file proving
Bouncers72.verify_bouncer ... = true with `lazy` (or `cbv`) + Qed.
usage: gen_one.py certs_file line_no(1-based) out.v [lazy|cbv]"""
import sys, re
src, ln, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
red = sys.argv[4] if len(sys.argv) > 4 else "lazy"
line = open(src).read().splitlines()[ln - 1].strip()
m = re.match(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$", line)
tm, d, n0, n1, sp, sh = m.groups()
g = tm.split('_'); g += ['------'] * (7 - len(g)); tm7 = '_'.join(g)
nl = lambda s: "[" + "; ".join(f"({a}, {b})" for a, b in re.findall(r"\((\d+), (\d+)\)", s)) + "]"
open(out, "w").write(f"""From BusyCoq Require Import Basic72 Individual72.
Require Import String NArith List. Open Scope string.
Import ListNotations.
Import Bouncers72.
Definition np (l : list (N * N)) : list (nat * nat) := map (fun '(a, b) => (N.to_nat a, N.to_nat b)) l.
(* {tm} *)
Definition tm := TM_from_str "{tm7}".
Definition n0 := N.to_nat {n0}%N.
Definition n1 := N.to_nat {n1}%N.
Definition sp := np {nl(sp)}%N.
Definition sh := np {nl(sh)}%N.
Lemma cert : verify_bouncer tm {d} n0 n1 sp sh = true.
Proof. Time {red}. Time reflexivity. Time Qed.
Lemma nonhalt : ~ halts tm c0.
Proof. Time exact (verify_bouncer_correct tm {d} n0 n1 sp sh cert). Time Qed.
""")
