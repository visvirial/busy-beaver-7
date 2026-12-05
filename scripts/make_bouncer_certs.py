#!/usr/bin/env python3
"""make_bouncer_certs.py RESULTS [--root R] [--mode s3|s4] [--decided FILE]: build certs/bouncers/ from the bouncer
run's result tree.

--mode s3 (stage 1 of the bouncer run) writes certs/bouncers/<shard>.certs.gz, --mode s4 (stage 2: the machines of
each slice that stage 1 left undecided, with larger decider limits) writes certs/bouncers/<shard>_s2.certs.gz; the
certificate files of that stage that are already there are removed first, and a shard without any proven machine
gets no file. With --decided FILE, the proven machines of all shards together must be exactly the sorted list FILE
(the run's own final list, e.g. decided_s3.txt). The other stage's files are left alone; a machine already in them
is an error.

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
    ap.add_argument('--mode', default='s3', choices=('s3', 's4'))
    ap.add_argument('--decided', help='sorted list of all proven machines of this stage, compared with the result')
    a = ap.parse_args()
    root = os.path.abspath(a.root)
    out = os.path.join(root, 'certs', 'bouncers')
    os.makedirs(out, exist_ok=True)
    suffix = {'s3': '', 's4': '_s2'}[a.mode]
    seen = {}
    for sh in gen_bouncers.shards(root):          # the other stage's machines
        if (sh.endswith('_s2')) != (suffix == '_s2'):
            bad = []
            for c in gen_bouncers.read_shard(root, sh, bad):
                seen[c[0]] = sh + ' (already in certs/bouncers/)'
            if bad:
                sys.exit('make_bouncer_certs.py: %s' % bad[0])
    total = 0
    written = []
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
        if not keep:
            continue
        buf = io.BytesIO()
        with gzip.GzipFile(filename='', mode='wb', fileobj=buf, compresslevel=9, mtime=0) as g:
            g.write(''.join(keep).encode('ascii'))
        written.append((shard + suffix, buf.getvalue()))
        total += len(keep)
    if a.decided:
        mine = sorted(t for t, sh in seen.items() if not sh.endswith('(already in certs/bouncers/)'))
        if [l.rstrip('\n') for l in open(a.decided)] != mine:
            sys.exit('make_bouncer_certs.py: the proven machines differ from %s' % a.decided)
    for f in os.listdir(out):                    # replace this stage's files
        if f.endswith('.certs.gz') and (f[:-len('.certs.gz')].endswith('_s2')) == (suffix == '_s2'):
            os.remove(os.path.join(out, f))
    for name, data in written:
        with open(os.path.join(out, name + '.certs.gz'), 'wb') as f:
            f.write(data)
    print('make_bouncer_certs: %d result dirs, %d files, %d machines -> %s'
          % (len(dirs), len(written), total, out), file=sys.stderr)


if __name__ == '__main__':
    main()
