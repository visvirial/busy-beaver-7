#!/usr/bin/env python3
"""Per-machine summary of sweep.sh output dirs. usage: analyze_sweep.py DIR [DIR...]"""
import sys
from collections import Counter
allsolved = {}
for sw in sys.argv[1:]:
    for fam in ("cps", "rwl", "ng", "mcps"):
        d = f"{sw}/{fam}"
        lines = [l.strip() for l in open(d + "/in.txt")]
        tot = Counter(l.split()[0] for l in lines)
        failset = set(l.strip() for l in open(d + "/failed_lines.txt"))
        fail = Counter(l.split()[0] for l in failset)
        solved = [t for t in tot if fail[t] < tot[t]]
        succ = Counter(" ".join(l.split()[1:]) for l in lines if l not in failset)
        print(sw, fam, "machines", len(tot), "solved", len(solved), succ.most_common(3))
        for t in solved:
            allsolved.setdefault(t, set()).add(fam)
print("union solved", len(allsolved))
with open("decider_solved.tsv", "w") as f:
    for t, v in allsolved.items():
        f.write(t + "\t" + ",".join(sorted(v)) + "\n")
