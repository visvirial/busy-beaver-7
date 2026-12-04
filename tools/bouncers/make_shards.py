#!/usr/bin/env python3
"""make_shards.py INPUT OUTDIR [--nshard 1000]: split the machine list of the bouncer run into stride shards.

INPUT (plain or .gz) has one machine per line (standard format); blank lines are skipped. Line i (counting only
non-blank lines, from 0) goes to OUTDIR/s<i mod N, 4 digits>.txt, in input order. Writes OUTDIR/shards.tsv
(shard, number of machines, md5 of the shard file) and prints the md5 of all lines (each with a newline).

For stage 1 of the bouncer run the input was the list of the 12,422,945 machines that the GPU scan left undecided
(main scan rows `UNKNOWN`, plus the rows of the `OUT` rerun that are not `TC`, `CYCLER` or `HALT`; md5 of the
lines 8d94f0c7b3ccaeffb350d164cae15906), split into 1000 shards s0000 ... s0999."""
import argparse, gzip, hashlib, os, sys


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('input')
    ap.add_argument('outdir')
    ap.add_argument('--nshard', type=int, default=1000)
    a = ap.parse_args()
    n = a.nshard
    os.makedirs(a.outdir, exist_ok=True)
    if any(f.startswith('s') and f.endswith('.txt') for f in os.listdir(a.outdir)):
        sys.exit('make_shards.py: %s already has shard files' % a.outdir)
    op = gzip.open if a.input.endswith('.gz') else open
    outs = [open(os.path.join(a.outdir, 's%04d.txt' % k), 'w') for k in range(n)]
    md5 = hashlib.md5()
    total = 0
    with op(a.input, 'rt') as f:
        for line in f:
            tm = line.strip()
            if not tm:
                continue
            md5.update((tm + '\n').encode())
            outs[total % n].write(tm + '\n')
            total += 1
    for o in outs:
        o.close()
    with open(os.path.join(a.outdir, 'shards.tsv'), 'w') as t:
        t.write('#shard\tn\tmd5\n')
        for k in range(n):
            p = os.path.join(a.outdir, 's%04d.txt' % k)
            data = open(p, 'rb').read()
            t.write('s%04d\t%d\t%s\n' % (k, data.count(b'\n'), hashlib.md5(data).hexdigest()))
    print('%d machines -> %d shards, md5 of the lines %s' % (total, n, md5.hexdigest()))


if __name__ == '__main__':
    main()
