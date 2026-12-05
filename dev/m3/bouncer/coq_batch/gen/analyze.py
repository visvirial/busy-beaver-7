#!/usr/bin/env python3
"""analyze.py EXPDIR CERTS : summarize exp/<checker>_n<N>/ runs of bbatch.py."""
import sys, os, re, statistics as st

exp, certs = sys.argv[1], sys.argv[2]
cp = {}
for line in open(certs):
    p = line.split()
    if len(p) >= 4:
        cp[p[0]] = (p[1], int(p[2]), int(p[3]))
sh = {}
for line in open(certs):
    m = re.match(r"(\S+) [LR] \d+ \d+ \[.*?\] (\[.*\])$", line.strip())
    if m:
        sh[m.group(1)] = sum(int(n) for _, n in re.findall(r"\((\d+), (\d+)\)", m.group(2)))


def q(xs, f):
    xs = sorted(xs); return xs[min(len(xs) - 1, int(f * len(xs)))]


runs = {}
print("| setting | files | coqc runs | total wall (6 parallel) | Σwall core-s | core-s/machine | ΣQed s | Qed/machine mean | load etc. overhead/machine | file wall max | peak RSS max MB | OK/FAILED | check |")
print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|")
for d in sorted(os.listdir(exp)):
    m = re.match(r"(\w+?)_n(\d+)(?:_(each|all))?$", d)
    if not m: continue
    r = os.path.join(exp, d, "r")
    if not os.path.exists(os.path.join(r, "lemmas.tsv")): continue
    files = [l.rstrip("\n").split("\t") for l in open(os.path.join(r, "files.tsv"))]
    lem = [l.rstrip("\n").split("\t") for l in open(os.path.join(r, "lemmas.tsv"))]
    ok = {p[0]: float(p[3]) for p in lem if p[1] == "OK"}
    nfail = sum(1 for p in lem if p[1] == "FAILED")
    walls = [float(p[4]) for p in files]
    rss = max(int(p[5]) for p in files) / 1024
    qsum = sum(ok.values())
    twp = os.path.join(exp, d, "total_wall.txt")
    tw = (open(twp).read().split() or ["?"])[-1] if os.path.exists(twp) else "?"
    chk = open(os.path.join(exp, d, "check.txt")).read().strip().splitlines()[0] if os.path.exists(os.path.join(exp, d, "check.txt")) else "?"
    n = len(ok)
    print(f"| {m.group(1)} N={m.group(2)} pa={m.group(3) or 'each'} | {len(set(p[0] for p in files))} | {len(files)} | {tw} s | {sum(walls):.0f} | {sum(walls)/max(n,1):.2f} | {qsum:.0f} | {qsum/max(n,1):.2f} | {(sum(walls)-qsum)/max(n,1):.2f} | {max(walls):.0f} | {rss:.0f} | {n}/{nfail} | {chk} |")
    runs[d] = ok

# paired comparison vm vs t72 (same N=30 batches -> same batching, per-lemma Qed)
a, b = runs.get("vm_n30_each") or runs.get("vm_n30"), runs.get("t72_n30_each") or runs.get("t72_n30")
if a and b:
    print("\n## vm (flip closure) vs t72 (tabulated) per-lemma Qed, same N=30 batch layout")
    print("| dir | n | Σvm s | Σt72 s | Σ ratio t72/vm | per-machine ratio p50 | p10 | p90 |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|")
    for dd in ("L", "R", None):
        ks = [k for k in a if k in b and (dd is None or cp[k][0] == dd) and a[k] > 0.5]
        if not ks: continue
        ra = [b[k] / a[k] for k in ks]
        sa, sb = sum(a[k] for k in ks), sum(b[k] for k in ks)
        print(f"| {dd or 'all'} | {len(ks)} | {sa:.0f} | {sb:.0f} | {sb/sa:.3f} | {q(ra,.5):.3f} | {q(ra,.1):.3f} | {q(ra,.9):.3f} |")
    print("(Only machines with Qed > 0.5 s.)")
    # L vs R normalized by work: Qed / (n0 + n1 + shift_n_sum)
    print("\n## L vs R: Qed / (n0 + n1 + Σshift n) [μs/step], Qed>0.5 s")
    print("| checker | L p50 | R p50 | R/L |")
    print("|---|---:|---:|---:|")
    for nm, rr in (("vm", a), ("t72", b)):
        v = {}
        for dd in "LR":
            xs = [rr[k] / (cp[k][1] + cp[k][2] + sh[k]) * 1e6 for k in rr if cp[k][0] == dd and rr[k] > 0.5]
            v[dd] = st.median(xs)
        print(f"| {nm} | {v['L']:.4f} | {v['R']:.4f} | {v['R']/v['L']:.3f} |")
