# postest.py INPUT_ZIP HALTERS OURS -- position tests in the 17.8M input order for "pass-2" GPU halters (steps > 6e9,
# certainly > 1.8e8 kernel iterations) around our missed halters, and residues of our positions mod k.
import sys, zipfile, bisect, math, io
zpath, hpath, opath = sys.argv[1:4]
H = {}
for l in open(hpath):
    a = l.split(); H[a[0]] = int(a[1])
ours = {l.split('\t')[0] for l in open(opath)}
pos = {}; p2 = []; N = 0
with zipfile.ZipFile(zpath) as z:
    with z.open('7x2_holdouts_17823260.txt') as f:
        for i, l in enumerate(io.TextIOWrapper(f)):
            t = l.split()[0]; N = i + 1
            if t in ours: pos[t] = i
            s = H.get(t)
            if s is not None and s > 6e9: p2.append(i)
print('N', N, 'ours found', len(pos), 'pass-2 proxy halters (steps>6e9)', len(p2))
P = sorted(pos.values())
for W in (1, 2, 4, 8, 16, 32, 64, 128, 256, 1024, 8192):
    c = [bisect.bisect_right(p2, p + W) - bisect.bisect_left(p2, p - W) for p in P]
    exp = len(p2) / N * 2 * W
    print('W=+-%5d  pass-2 halters near ours: total %5d expected %8.1f  ratio %.2f' % (W, sum(c), exp * len(P), sum(c) / (exp * len(P))))
# gaps: distance from each of ours to nearest pass-2 halter vs. random positions
import random
random.seed(1)
def nd(p):
    j = bisect.bisect_left(p2, p); d = []
    if j < len(p2): d.append(p2[j] - p)
    if j > 0: d.append(p - p2[j - 1])
    return min(d)
ro = sorted(nd(p) for p in P); rr = sorted(nd(random.randrange(N)) for _ in range(20000))
print('nearest pass-2 halter distance: ours median %d, random median %d' % (ro[len(ro) // 2], rr[len(rr) // 2]))
for k in (2, 3, 4, 5, 6, 7, 8, 10, 12, 16, 20, 24, 32, 64, 128, 256):
    cnt = [0] * k
    for p in P: cnt[p % k] += 1
    e = len(P) / k; chi = sum((x - e) ** 2 / e for x in cnt)
    print('mod %3d: chi2 %.1f (df %d)  max bucket %d/%d' % (k, chi, k - 1, max(cnt), len(P)))
