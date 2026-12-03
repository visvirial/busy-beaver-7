#!/usr/bin/env python3
"""make_bouncer_certs.py RESULTS [--root R] [--mode s3]: build certs/bouncers/ from the bouncer run's result tree.

RESULTS/<shard>/<mode>/ (shard s0000 ... s0999) must contain
  dec.certs    the bouncer7 --certs output of the shard (one line per DECIDED machine)
  lemmas.tsv   the Coq run of the shard: tm, OK/FAILED, file, Qed seconds
  decided.txt  the Coq-proven machines of the shard (sorted)
Each dec.certs line is copied unchanged (after a format check) to certs/bouncers/<shard>.certs.gz, in the original
order, if and only if its machine has an OK row in lemmas.tsv. The script requires that every certificate was
proven (no FAILED lemma), that decided.txt equals that set, that no machine appears twice in the whole run, and
that the line format is exactly the one scripts/gen_bouncers.py accepts. The gzip files are written with mtime 0
and no file name, so they depend only on the content. Afterwards run `scripts/gen_bouncers.py manifest`."""
import argparse, glob, gzip, io, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_bouncers  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('results')
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    ap.add_argument('--mode', default='s3')
    a = ap.parse_args()
    out = os.path.join(os.path.abspath(a.root), 'certs', 'bouncers')
    os.makedirs(out, exist_ok=True)
    seen = {}
    total = 0
    dirs = sorted(glob.glob(os.path.join(a.results, 's[0-9][0-9][0-9][0-9]', a.mode)))
    if not dirs:
        sys.exit('make_bouncer_certs.py: no %s/sNNNN/%s directories' % (a.results, a.mode))
    for d in dirs:
        shard = os.path.basename(os.path.dirname(d))
        ok = set()
        for l in open(os.path.join(d, 'lemmas.tsv')):
            x = l.rstrip('\n').split('\t')
            if len(x) >= 2 and x[1] == 'OK':
                ok.add(x[0])
            elif len(x) >= 2:
                sys.exit('%s: lemma %s is %s' % (shard, x[0], x[1]))
        lines = open(os.path.join(d, 'dec.certs'), encoding='ascii').read().split('\n')
        if lines[-1] != '':
            sys.exit('%s: dec.certs has no final newline' % shard)
        keep = []
        for l in lines[:-1]:
            m = gen_bouncers.CERTRE.match(l)
            if not m or gen_bouncers.NUMRE.search(m.group(5) + m.group(6)):
                sys.exit('%s: malformed certificate line %r' % (shard, l[:100]))
            tm = m.group(1)
            if tm not in ok:
                sys.exit('%s: certificate of %s without an OK lemma' % (shard, tm))
            if tm in seen:
                sys.exit('%s: %s also in %s' % (shard, tm, seen[tm]))
            seen[tm] = shard
            keep.append(l + '\n')
        if set(l.split(' ', 1)[0] for l in keep) != ok:
            sys.exit('%s: OK lemmas without a certificate line' % shard)
        dec = [l.rstrip('\n') for l in open(os.path.join(d, 'decided.txt'))]
        if dec != sorted(ok):
            sys.exit('%s: decided.txt differs from the OK lemmas' % shard)
        buf = io.BytesIO()
        with gzip.GzipFile(filename='', mode='wb', fileobj=buf, compresslevel=9, mtime=0) as g:
            g.write(''.join(keep).encode('ascii'))
        with open(os.path.join(out, shard + '.certs.gz'), 'wb') as f:
            f.write(buf.getvalue())
        total += len(keep)
    print('make_bouncer_certs: %d shards, %d machines -> %s' % (len(dirs), total, out), file=sys.stderr)


if __name__ == '__main__':
    main()
