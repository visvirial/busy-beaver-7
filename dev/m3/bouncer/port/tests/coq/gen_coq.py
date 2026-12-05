#!/usr/bin/env python3
"""certs file (bouncer7 --certs) -> Coq file that checks each certificate with
Bouncers72.verify_bouncer (meithecatte's Bouncers.v at 7 states), evaluated with `lazy`
(vm_compute is exponential on Program definitions, see m3/review).
usage: gen_coq.py certs.txt out.v [max_n0]"""
import sys, re
src, out = sys.argv[1], sys.argv[2]
max_n0 = int(float(sys.argv[3])) if len(sys.argv) > 3 else 20000
def pad(tm):
    g = tm.split('_')
    return '_'.join(g + ['------'] * (7 - len(g)))
def nlist(s):  # "[(1, 2); (3, 4)]" -> N-literal list
    pairs = re.findall(r"\((\d+), (\d+)\)", s)
    return "[" + "; ".join(f"({a}, {b})" for a, b in pairs) + "]"
lines = ["From BusyCoq Require Import Basic72 Individual72.",
         "Require Import String NArith List. Open Scope string.",
         "Import ListNotations.", "Import Bouncers72.",
         "Definition np (l : list (N * N)) : list (nat * nat) := map (fun '(a, b) => (N.to_nat a, N.to_nat b)) l.",
         "Definition vb (s : string) (d : dir) (n0 n1 : N) (sp sh : list (N * N)) : bool :=",
         "  verify_bouncer (TM_from_str s) d (N.to_nat n0) (N.to_nat n1) (np sp) (np sh).", ""]
k = 0
for line in open(src):
    m = re.match(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$", line.strip())
    if not m: continue
    tm, d, n0, n1, sp, sh = m.groups()
    if int(n0) > max_n0: continue
    lines.append(f'(* {tm} *)')
    lines.append(f'Lemma cert_{k} : vb "{pad(tm)}" {d} {n0}%N {n1}%N {nlist(sp)}%N {nlist(sh)}%N = true.')
    lines.append('Proof. Time lazy. reflexivity. Time Qed.')
    k += 1
open(out, 'w').write("\n".join(lines) + "\n")
print(f"{k} lemmas -> {out}")
