#!/usr/bin/env python3
"""certs (bouncer7 --certs format: `tm dir n0 n1 [(w, r); ...] [(k, n); ...]`) ->
one Coq file per machine proving  ~halts (TM_from_str "...") c0  with BouncersVM72.
usage: gen_vm.py CERTS OUTDIR [--select tm1,tm2,...] [--prefix P]"""
import sys, re, os, argparse
ap = argparse.ArgumentParser()
ap.add_argument("certs"); ap.add_argument("outdir")
ap.add_argument("--select", default=None)
ap.add_argument("--prefix", default="BV_")
a = ap.parse_args()
sel = set(a.select.split(",")) if a.select else None
os.makedirs(a.outdir, exist_ok=True)
def pad(tm):
    g = tm.split('_')
    return '_'.join(g + ['------'] * (7 - len(g)))
def nlist(s):
    pairs = re.findall(r"\((\d+), (\d+)\)", s)
    return "[" + "; ".join(f"({x}, {y})" for x, y in pairs) + "]"
n = 0
for line in open(a.certs):
    m = re.match(r"(\S+) ([LR]) (\d+) (\d+) (\[.*?\]) (\[.*\])$", line.strip())
    if not m: continue
    tm, d, n0, n1, sp, sh = m.groups()
    if sel is not None and tm not in sel: continue
    name = a.prefix + pad(tm).replace('-', 'H')
    body = f"""(** {pad(tm)} does not halt: bouncer certificate (bouncer7), checked by BouncersVM72 (vm_compute).
    dir={d} n0={n0} n1={n1} |split|={len(re.findall(r'[(]', sp))} |shifts|={len(re.findall(r'[(]', sh))} *)
From BusyCoq Require Import Individual72 BouncersVM72.
Require Import String NArith List. Import ListNotations. Open Scope string.

Definition split_cert : list (N * N) := {nlist(sp)}%N.
Definition shift_cert : list (N * N) := {nlist(sh)}%N.

Lemma nonhalt : ~halts (TM_from_str "{pad(tm)}") c0.
Proof.
  apply (verify_bouncer_v_correct _ {d} {n0}%N {n1}%N split_cert shift_cert).
  Time vm_cast_no_check (eq_refl true).
Time Qed.

Print Assumptions nonhalt.
"""
    open(os.path.join(a.outdir, name + ".v"), "w").write(body)
    n += 1
print(f"{n} files -> {a.outdir}", file=sys.stderr)
