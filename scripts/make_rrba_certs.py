#!/usr/bin/env python3
"""make_rrba_certs.py: build certs/rrba/ from the output directories of tools/rrba/run_shard.sh (maintainers only).

usage: scripts/make_rrba_certs.py --stage a [--root R] [--input LIST] [--maxt TABLE] [--replace] RUNDIR [RUNDIR ...]

RUNDIR       the output directory of one run_shard.sh job, named after its input chunk (<letters><digits>, e.g.
             c0123, 4 or 5 digits); the job must be finished (dec.done, coq.done, check.done). Used: configs.tsv (the
             cascade of the run, copied there by run_shard.sh), dec.tsv (rrba72's row of every input machine),
             dec.certs (the DECIDED rows with their parameters) and decided.tsv (the machines whose lemma compiled and
             passed tools/rrba/rbatch.py check).
--stage      the stage letter: shards <stage><NNN>, NNN = chunk number // 10
--input      the input list of the stage (one TM per line): every machine of every chunk must be in it
--maxt       write fast certificates (coq/framework/RRBAFast72.v): TABLE has one row `tm<TAB>maxT` for at least every
             machine of decided.tsv, a value at most the maxT of its configuration that still decides the machine
--replace    overwrite existing shard files / the chunk table of this stage

Only the machines of decided.tsv get a certificate; the certificate is their dec.certs line, unchanged
(tm cfg minb0 minb1 n_skip loop1 k maxT; with --maxt: the maxT of the table and the ninth field `fast`), and the configuration in decided.tsv must be the one of that line.
DECIDED machines whose lemma failed in the Coq stage of run_shard.sh are left out and counted. Checks: every
RUNDIR has the same configs.tsv, which must equal docs/rrba_stage<STAGE>_configs.tsv (written if missing), and the
parameters of every certificate must be those of its configuration; dec.tsv has one row per input machine, dec.certs
one line per DECIDED row; no chunk is given twice and no machine is in two chunks.
Writes certs/rrba/<shard>.certs.gz (sorted by machine; gzip with mtime 0, so the bytes depend only on the lines) and
certs/rrba/chunks/<stage>.tsv (chunk, input machines, sha256 of the input list = the tm column of dec.tsv, DECIDED,
proven). Run scripts/gen_rrba.py manifest afterwards.
"""
import argparse, collections, gzip, hashlib, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_rrba  # noqa: E402


def die(msg):
    sys.exit('make_rrba_certs.py: ' + msg)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    ap.add_argument('--stage', required=True); ap.add_argument('--input'); ap.add_argument('--maxt'); ap.add_argument('--replace', action='store_true')
    ap.add_argument('rundirs', nargs='+')
    a = ap.parse_args()
    root, st = os.path.abspath(a.root), a.stage
    if len(st) != 1 or not st.islower():
        die('--stage must be one lowercase letter')
    inp = None
    if a.input:
        inp = set(l.rstrip('\n') for l in open(a.input))
    maxt = dict(l.split() for l in open(a.maxt)) if a.maxt else None
    cfgtext, shard_lines, chunks, seen = None, collections.defaultdict(list), {}, {}
    nfail = 0
    for rd in a.rundirs:
        ch = os.path.basename(os.path.normpath(rd))
        if not gen_rrba.CHUNKRE.match(ch):
            die('%s: the run directory must be named after its chunk (<letters><4-5 digits>)' % rd)
        if ch in chunks:
            die('chunk %s given twice' % ch)
        for f in ('dec.done', 'coq.done', 'check.done', 'configs.tsv', 'dec.tsv', 'dec.certs', 'decided.tsv'):
            if not os.path.exists(os.path.join(rd, f)):
                die('%s: missing %s (unfinished run_shard.sh job?)' % (rd, f))
        t = open(os.path.join(rd, 'configs.tsv')).read()
        if cfgtext is None:
            cfgtext = t
        elif t != cfgtext:
            die('%s: configs.tsv differs from that of %s' % (rd, a.rundirs[0]))
        tms, ndec = [], 0
        for l in open(os.path.join(rd, 'dec.tsv')):
            x = l.rstrip('\n').split('\t')
            if len(x) != 5 or x[1] not in ('DECIDED', 'UNDECIDED'):
                die('%s/dec.tsv: malformed row' % rd)
            tms.append(x[0]); ndec += x[1] == 'DECIDED'
            if x[0] in seen:
                die('%s is in chunks %s and %s' % (x[0], seen[x[0]], ch))
            seen[x[0]] = ch
            if inp is not None and x[0] not in inp:
                die('%s (chunk %s) is not in the input list' % (x[0], ch))
        certs = {}
        for l in open(os.path.join(rd, 'dec.certs')):
            l = l.rstrip('\n')
            m = gen_rrba.CERTRE.match(l)
            if not m or m.group(1) in certs:
                die('%s/dec.certs: malformed or duplicate line %r' % (rd, l[:80]))
            certs[m.group(1)] = l
        if len(certs) != ndec:
            die('%s: %d dec.certs lines, %d DECIDED rows' % (rd, len(certs), ndec))
        proven = 0
        for l in open(os.path.join(rd, 'decided.tsv')):
            tm, cfg = l.rstrip('\n').split('\t')
            c = certs.get(tm)
            if c is None or c.split(' ')[1] != cfg:
                die('%s/decided.tsv: %s has no dec.certs line with configuration %s' % (rd, tm, cfg))
            if maxt is not None:
                x = c.split(' ')
                if tm not in maxt or int(maxt[tm]) > int(x[7]):
                    die('%s: no maxT in %s, or one above that of the configuration' % (tm, a.maxt))
                c = ' '.join(x[:7] + [maxt[tm], 'fast'])
            shard_lines[gen_rrba.shard_of_chunk(st, ch)].append(c)
            proven += 1
        nfail += ndec - proven
        h = hashlib.sha256(''.join(t + '\n' for t in tms).encode('ascii')).hexdigest()
        chunks[ch] = (len(tms), h, ndec, proven)
    # the cascade of the stage
    cp = os.path.join(root, 'docs', 'rrba_stage%s_configs.tsv' % st.upper())
    if os.path.exists(cp):
        if open(cp).read() != cfgtext:
            die('the configs.tsv of the runs differs from %s' % os.path.relpath(cp, root))
    else:
        with open(cp, 'w') as f:
            f.write(cfgtext)
    cfgs = gen_rrba.read_configs(root, st)
    if cfgs is None:
        die('malformed configuration list %s' % os.path.relpath(cp, root))
    for sh, lines in shard_lines.items():
        for l in lines:
            x = gen_rrba.CERTRE.match(l).groups()
            if not gen_rrba.params_ok(cfgs.get(x[1]), x):
                die('%s: parameters differ from configuration %s' % (x[0], x[1]))
    d = os.path.join(root, gen_rrba.DIRNAME)
    os.makedirs(os.path.join(root, gen_rrba.CHUNK_DIR), exist_ok=True)
    old = [s for s in gen_rrba.shards(root) if gen_rrba.stage(s) == st]
    ct = os.path.join(root, gen_rrba.CHUNK_DIR, st + '.tsv')
    if (old or os.path.exists(ct)) and not a.replace:
        die('stage %s already has shard files or a chunk table (use --replace)' % st)
    for s in old:
        os.remove(os.path.join(d, s + '.certs.gz'))
    for sh in sorted(shard_lines):
        data = ''.join(l + '\n' for l in sorted(shard_lines[sh])).encode('ascii')
        p = os.path.join(d, sh + '.certs.gz')
        with open(p + '.tmp', 'wb') as raw:
            with gzip.GzipFile(filename='', mode='wb', fileobj=raw, mtime=0, compresslevel=9) as f:
                f.write(data)
        os.replace(p + '.tmp', p)
    with open(ct + '.tmp', 'w') as f:
        f.write(gen_rrba.CHUNK_HEADER + '\n')
        for ch in sorted(chunks):
            f.write('%s\t%d\t%s\t%d\t%d\n' % ((ch,) + chunks[ch]))
    os.replace(ct + '.tmp', ct)
    n = sum(len(v) for v in shard_lines.values())
    print('make_rrba_certs: stage %s: %d chunks, %d input machines, %d DECIDED, %d certificates in %d shards, '
          '%d DECIDED without a compiled lemma (left out)'
          % (st, len(chunks), sum(c[0] for c in chunks.values()), sum(c[2] for c in chunks.values()), n,
             len(shard_lines), nfail), file=sys.stderr)


if __name__ == '__main__':
    main()
