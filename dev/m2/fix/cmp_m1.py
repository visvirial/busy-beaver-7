#!/usr/bin/env python3
# cmp_m1.py M1.tsv NEW.tsv : streaming row-by-row comparison of gpulin_m1 and M2 outputs (same input order).
# NEW rows whose tm does not start with a digit are skipped (M1 dropped such input lines).
# Prints counts of: identical rows, status transitions, M1 TC/CYCLER rows with changed fields, removals (must be 0).
import sys
from collections import Counter
DET = ("TC", "CYCLER")
m1 = open(sys.argv[1]); nw = open(sys.argv[2])
same = 0; trans = Counter(); changed_det = Counter(); removed = []; n = 0
for a in m1:
    while True:
        b = nw.readline()
        if not b: sys.exit("NEW shorter than M1")
        if b[0].isdigit(): break
    A = a.rstrip("\n").split("\t"); B = b.rstrip("\n").split("\t")
    if A[0] != B[0]: sys.exit("row %d: tm mismatch %s %s" % (n, A[0], B[0]))
    n += 1
    if A == B: same += 1; continue
    trans[(A[1], B[1])] += 1
    if A[1] in DET:
        if B[1] != A[1]: removed.append((A, B))
        else:
            diff = tuple(i for i in range(len(A)) if A[i] != B[i]); changed_det[(A[1], diff)] += 1
for b in nw:
    if b[0].isdigit(): sys.exit("NEW longer than M1")
print("rows %d identical %d changed %d removed %d" % (n, same, n - same, len(removed)))
for k, v in sorted(trans.items()): print("  %s -> %s: %d" % (k[0], k[1], v))
for k, v in sorted(changed_det.items()): print("  %s kept, fields changed %s: %d" % (k[0], ",".join(map(str, k[1])), v))
for A, B in removed[:20]: print("  REMOVED", A, B)
