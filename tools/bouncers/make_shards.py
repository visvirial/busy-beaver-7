#!/usr/bin/env python3
"""make_shards.py INPUT OUTDIR [--nshard 1000] [--prefix s]: split the machine list of the bouncer run into stride shards.

INPUT (plain or .gz) has one machine per line (standard format); blank lines are skipped. Line i (counting only
non-blank lines, from 0) goes to OUTDIR/<prefix><i mod N, 4 digits>.txt, in input order. Writes OUTDIR/shards.tsv
(shard, number of machines, md5 of the shard file) and prints the md5 of all lines (each with a newline).

For stage 1 of the bouncer run the input was the list of the 12,422,945 machines that the GPU scan left undecided
(main scan rows `UNKNOWN`, plus the rows of the `OUT` rerun that are not `TC`, `CYCLER` or `HALT`; md5 of the
lines 8d94f0c7b3ccaeffb350d164cae15906), split into 1000 shards s0000 ... s0999. Run C2 (run_shard.sh s5) uses
--prefix c, so its shard names c0000 ... cannot be confused with those of stages 1 and 2."""
import argparse, gzip, hashlib, os, sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('input')
    ap.add_argument('outdir')
    ap.add_argument('--nshard', type=int, default=1000)
    ap.add_argument('--prefix', default='s')
    a = ap.parse_args()
    n = a.nshard
    if not 1 <= n <= 10000 or not a.prefix.isalnum():
        sys.exit('make_shards.py: --nshard must be 1..10000 and --prefix alphanumeric')
    name = lambda k: '%s%04d' % (a.prefix, k)
    os.makedirs(a.outdir, exist_ok=True)
    if any(f.startswith(a.prefix) and f.endswith('.txt') for f in os.listdir(a.outdir)):
        sys.exit('make_shards.py: %s already has shard files' % a.outdir)
    op = gzip.open if a.input.endswith('.gz') else open
    outs = [[] for k in range(n)]   # kept in memory: N may exceed the open-file limit
    md5 = hashlib.md5()
    total = 0
    with op(a.input, 'rt') as f:
        for line in f:
            tm = line.strip()
            if not tm:
                continue
            md5.update((tm + '\n').encode())
            outs[total % n].append(tm + '\n')
            total += 1
    for k in range(n):
        with open(os.path.join(a.outdir, name(k) + '.txt'), 'w') as o:
            o.writelines(outs[k])
    with open(os.path.join(a.outdir, 'shards.tsv'), 'w') as t:
        t.write('#shard\tn\tmd5\n')
        for k in range(n):
            p = os.path.join(a.outdir, name(k) + '.txt')
            data = open(p, 'rb').read()
            t.write('%s\t%d\t%s\n' % (name(k), data.count(b'\n'), hashlib.md5(data).hexdigest()))
    print('%d machines -> %d shards, md5 of the lines %s' % (total, n, md5.hexdigest()))


if __name__ == '__main__':
    main()
