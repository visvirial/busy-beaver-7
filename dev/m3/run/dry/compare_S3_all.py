#!/usr/bin/env python3
"""dry run vs measure/results/S3_all.tsv: decided set, per-machine result/cert columns, bpf records, S4 filter set."""
import gzip, glob, os
D = os.path.dirname(os.path.abspath(__file__)); M3 = os.path.dirname(os.path.dirname(D))
ref = {}
for l in open(f"{M3}/bouncer/measure/results/S3_all.tsv"):
    r = l.rstrip("\n").split("\t")
    if r[0] == "tm": continue
    ref[r[0]] = r
dec = {}; bpf = {}
for f in glob.glob(f"{D}/results/s*/s3/dec.tsv.gz"):
    for l in gzip.open(f, "rt"):
        r = l.rstrip("\n").split("\t")
        if r[0].startswith("#") or r[0] == "tm": continue
        dec[r[0]] = r
for f in glob.glob(f"{D}/results/s*/s3/bpf.tsv.gz"):
    for l in gzip.open(f, "rt"):
        r = l.rstrip("\n").split("\t")
        if r[0].startswith("#") or r[0] == "tm": continue
        bpf[r[0]] = r
coq = set(l.strip() for l in open(f"{D}/results/decided_s3.txt"))
rd = {k for k, r in ref.items() if r[3] == "DECIDED"}
print(f"machines: ref {len(ref)}, bpf rows {len(bpf)} (set equal: {set(bpf) == set(ref)}), bouncer7 rows {len(dec)}")
print(f"S3_all DECIDED {len(rd)}; dry bouncer7 DECIDED {sum(1 for r in dec.values() if r[1]=='DECIDED')}; dry Coq-proven {len(coq)}")
print(f"decided set identical (Coq-proven == S3_all DECIDED): {coq == rd}  (missing {len(rd-coq)}, extra {len(coq-rd)})")
lost = [k for k in rd if int(bpf[k][4]) == 0]
print(f"S3_all DECIDED dropped by bpf: {len(lost)}")
# per-machine columns 2..19 of bouncer7 output vs ref columns (result dir n0 n1 split shifts reason ... candidates split_ok)
bad = [k for k, r in dec.items() if r[1:19] != ref[k][3:21]]
print(f"bouncer7 rows with any column != S3_all (time excluded): {len(bad)}")
# bpf records/sim_steps/reason vs ref, and candidates>0 <=> ref candidates>0
br = [k for k, r in bpf.items() if (r[2], r[3]) != (ref[k][17], ref[k][18]) or (int(r[4]) > 0) != (int(ref[k][19]) > 0)]
print(f"bpf rows whose records/sim_steps/(candidates>0) differ from S3_all: {len(br)}")
s4 = set()
for f in glob.glob(f"{D}/results/s*/s3/s4in.txt"):
    s4 |= set(l.strip() for l in open(f) if l.strip())
s4ref = {k for k, r in ref.items() if r[3] == "UNDECIDED" and int(r[17]) >= 5000 and int(r[19]) <= 200}
print(f"S4 filter: dry {len(s4)}, from S3_all {len(s4ref)}, identical {s4 == s4ref}")
