#!/bin/bash
# p0_mc100.sh : does --max-candidates 100 lose S3 decisions? (host_c, 4 threads, 8G scope, ~1.5 h)
#   Runs S3 + --max-candidates 100 on the 19,570 residual sample and compares with measure/results/S3_all.tsv.
#   Adopt MC3=100 for production only if lost <= 1% of the 563 and mean time drops >= 20%.
set -euo pipefail
H=$(cd "$(dirname "$0")/.." && pwd); O=$H/pilot/p0_mc100; mkdir -p "$O"; cd "$O"
systemd-run --user --scope --quiet -p MemoryMax=8G -p MemorySwapMax=0 /usr/bin/time -v -o S3mc.time \
  "$H/port/bouncer7/target/release/bouncer7" --threads 4 --time-limit 100000000 --space-limit 262144 \
  --max-record-mb 512 --max-candidates 100 --certs S3mc.certs "$H/measure/residual.txt" S3mc.tsv 2> S3mc.err
python3 - "$H/measure/results/S3_all.tsv" S3mc.tsv <<'PY' | tee compare.txt
import sys
def load(f, col_res, col_t):
    d = {}
    for l in open(f):
        if l.startswith('#') or l.startswith('tm\t'): continue
        r = l.rstrip('\n').split('\t'); d[r[0]] = (r[col_res], float(r[col_t]))
    return d
a = load(sys.argv[1], 3, -1); b = load(sys.argv[2], 1, -1)
da = {k for k, v in a.items() if v[0] == 'DECIDED'}; db = {k for k, v in b.items() if v[0] == 'DECIDED'}
host_c = {l.split('\t')[0] for l in open(sys.argv[1]) if l.split('\t')[2] == 'host_c'}  # same host for the time ratio
ta = sum(a[k][1] for k in host_c) / len(host_c); tb = sum(b[k][1] for k in host_c if k in b) / len(host_c)
print(f'S3 decided {len(da)}, S3+mc100 decided {len(db)}, lost {len(da-db)}, new {len(db-da)}')
print(f'mean time S3 {ta:.3f} s (host_c rows), S3+mc100 {tb:.3f} s (same rows), ratio {tb/ta:.2f}')
print('ADOPT MC3=100' if len(da - db) <= 0.01 * len(da) and tb <= 0.8 * ta else 'KEEP MC3=0')
PY
