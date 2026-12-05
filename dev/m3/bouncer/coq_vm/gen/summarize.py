#!/usr/bin/env python3
"""summarize.py RESDIR PARAMS.tsv OUT.tsv : join run_one .res lines with cert parameters, print stats."""
import sys, glob, statistics as st
resdir, params, out = sys.argv[1:4]
P = {}
for i, line in enumerate(open(params)):
    if i == 0: hdr = line.split(); continue
    f = line.rstrip("\n").split("\t"); P["BV_" + f[0].replace("-", "H")] = dict(zip(hdr, f))
rows = []
for fn in glob.glob(resdir + "/*.res"):
    n, rc, ev, qed, wall, rss, closed = open(fn).read().rstrip("\n").split("\t")
    p = P[n]
    rows.append(dict(name=n, tm=p["tm"], rc=int(rc), qed=float(qed or "nan"), wall=float(wall), rss_mb=int(rss) / 1024, closed=closed, **{k: p[k] for k in ["dir","n0","n1","nsplit","nshift","maxrep","shift_n_sum","max_k"]}))
rows.sort(key=lambda r: -r["qed"] if r["qed"] == r["qed"] else 0)
with open(out, "w") as f:
    keys = ["tm","rc","closed","qed","wall","rss_mb","dir","n0","n1","nsplit","nshift","maxrep","shift_n_sum","max_k"]
    f.write("\t".join(keys) + "\n")
    for r in rows: f.write("\t".join(str(round(r[k], 3)) if isinstance(r[k], float) else str(r[k]) for k in keys) + "\n")
ok = [r for r in rows if r["rc"] == 0 and r["closed"] == "closed"]
print(f"files {len(rows)}  ok(Qed, closed) {len(ok)}  fail {len(rows)-len(ok)}")
def q(v, p): v = sorted(v); return v[min(len(v)-1, int(p * len(v)))]
for key in ["qed", "wall", "rss_mb"]:
    v = [r[key] for r in ok]
    if v: print(f"{key}: mean {st.mean(v):.2f} p50 {q(v,.5):.2f} p90 {q(v,.9):.2f} p99 {q(v,.99):.2f} max {max(v):.2f} sum {sum(v):.1f}")
tot = [int(r["n0"]) + int(r["n1"]) + int(r["shift_n_sum"]) for r in ok]
if ok:
    rate = sum(tot) / sum(r["qed"] for r in ok)
    print(f"throughput (n0+n1+shift_n_sum)/Qed = {rate:.3g} steps/s")
