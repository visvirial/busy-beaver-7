#!/usr/bin/env python3
"""Compare upstream `beaver bstr` output (Debug-printed Cert) with bouncer7 TSV.
usage: compare_upstream.py upstream.tsv port.tsv"""
import re, sys
def up_parse(path):
    d = {}
    for line in open(path):
        tm, kind, rest = line.rstrip("\n").split("\t")[:3]
        if kind == "ERR":
            d[tm] = ("ERR", rest); continue
        m = re.match(r"Cert \{ dir: (\w), run_steps: (\d+), cycle_steps: (\d+), tape_split: \[(.*?)\], shift_rules: \[(.*)\] \}$", rest)
        split = ";".join(f"{a},{b}" for a, b in re.findall(r"\((\d+), (\d+)\)", m.group(4))) or "-"
        shifts = ";".join(f"{a},{b}" for a, b in re.findall(r"tail_len: (\d+), steps_taken: (\d+)", m.group(5))) or "-"
        d[tm] = ("OK", (m.group(1), m.group(2), m.group(3), split, shifts))
    return d
def port_parse(path):
    d = {}
    for line in open(path):
        if line.startswith("#") or line.startswith("tm\t"): continue
        f = line.rstrip("\n").split("\t")
        if f[1] == "DECIDED": d[f[0]] = ("OK", tuple(f[2:7]))
        else: d[f[0]] = ("ERR", f[7])
    return d
u, p = up_parse(sys.argv[1]), port_parse(sys.argv[2])
assert set(u) == set(p), "machine sets differ"
same = diff = 0
from collections import Counter
c = Counter()
for tm in u:
    if u[tm] == p[tm]: same += 1; c[u[tm][0] + ("" if u[tm][0]=="OK" else ":"+u[tm][1])] += 1
    else:
        diff += 1
        if diff <= 10: print("DIFF", tm, u[tm], p[tm])
print(f"machines={len(u)} identical={same} different={diff}")
for k, v in sorted(c.items()): print(f"  {k}: {v}")
