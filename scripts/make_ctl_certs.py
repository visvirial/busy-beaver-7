#!/usr/bin/env python3
"""make_ctl_certs.py: build certs/ctl/ from the Coq check of the CTL run (maintainers only).

usage: scripts/make_ctl_certs.py --decided DECIDED.tsv --final FINAL.tsv [FINAL.tsv ...] [--input HOLDOUTS.txt.gz]
                                 [--stage a] [--root R] [--replace]

DECIDED.tsv  the decider result of the run: TM <tab> config index <tab> seconds <tab> host:chunk (chunk = cNNNN,
             the chunk of 5,000 input machines the machine was decided in)
FINAL.tsv    the Coq check of the run (bb7stageA_coq driver, rounds/*/final.tsv): TM <tab> config index <tab>
             status <tab> certificate term; status OK<k> means the lemma rendered from that certificate term was
             compiled successfully (pass k)
--input      the input list of the run (one TM per line, optionally after other columns): every certificate must be
             about an input machine

Only machines with an OK status get a certificate line "<tm> <certificate term>"; the line is the compiled term,
unchanged. The provenance of every certificate (input chunk, decider configuration, Coq pass) is written to
certs/ctl/provenance/<stage>.tsv.gz (see certs/README.md). Machines are put into the shard <stage><chunk // 10> (3 digits) and sorted by TM within a shard.
Existing shard files of this stage are only overwritten with --replace. Run scripts/gen_ctl.py manifest afterwards.
"""
import argparse, collections, gzip, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_ctl  # noqa: E402


PROV_HEADER = 'tm\tchunk\tconfig\tcoq_pass\n'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    ap.add_argument('--decided', required=True); ap.add_argument('--final', required=True, nargs='+')
    ap.add_argument('--input'); ap.add_argument('--stage', default='a'); ap.add_argument('--replace', action='store_true')
    a = ap.parse_args()
    chunk, dcfg = {}, {}
    for l in open(a.decided):
        x = l.rstrip('\n').split('\t')
        m = re.search(r':c(\d{4})$', x[3])
        if not m:
            sys.exit('make_ctl_certs.py: no chunk for %s' % x[0])
        chunk[x[0]] = int(m.group(1)); dcfg[x[0]] = int(x[1])
    cert, notok, prov = {}, collections.Counter(), {}
    for p in a.final:
        for l in open(p):
            tm, cfg, st, term = l.rstrip('\n').split('\t')
            if not st.startswith('OK'):
                notok[st] += 1; continue
            if tm in cert and cert[tm] != term:
                sys.exit('make_ctl_certs.py: two different compiled certificates for %s' % tm)
            if tm not in chunk:
                sys.exit('make_ctl_certs.py: %s is not in the decider result' % tm)
            if int(cfg) != dcfg[tm]:
                sys.exit('make_ctl_certs.py: %s: configuration %s in the Coq check, %d in the decider result'
                         % (tm, cfg, dcfg[tm]))
            cert[tm] = term; prov[tm] = (chunk[tm], int(cfg), int(st[2:]))
    if a.input:
        op = gzip.open if a.input.endswith('.gz') else open
        want = set(cert)
        with op(a.input, 'rt') as f:
            for l in f:
                want.discard(l.split()[0] if l.strip() else '')
        if want:
            sys.exit('make_ctl_certs.py: %d machines are not in the input list, e.g. %s' % (len(want), min(want)))
    by = collections.defaultdict(list)
    for tm, term in cert.items():
        line = '%s %s' % (tm, term)
        if not gen_ctl.CERTRE.match(line):
            sys.exit('make_ctl_certs.py: malformed certificate line %r' % line)
        by['%s%03d' % (a.stage, chunk[tm] // 10)].append(line)
    d = os.path.join(os.path.abspath(a.root), 'certs', 'ctl')
    os.makedirs(d, exist_ok=True)
    for sh, lines in sorted(by.items()):
        p = os.path.join(d, sh + '.certs.gz')
        if os.path.exists(p) and not a.replace:
            sys.exit('make_ctl_certs.py: %s exists (use --replace)' % p)
        with gzip.GzipFile(p, 'wb', mtime=0) as f:          # mtime 0: the same lines give the same bytes
            f.write(''.join(l + '\n' for l in sorted(lines)).encode('ascii'))
    pd = os.path.join(d, 'provenance'); os.makedirs(pd, exist_ok=True)
    p = os.path.join(pd, a.stage + '.tsv.gz')
    if os.path.exists(p) and not a.replace:
        sys.exit('make_ctl_certs.py: %s exists (use --replace)' % p)
    with gzip.GzipFile(p, 'wb', mtime=0) as f:
        f.write((PROV_HEADER + ''.join('%s\tc%04d\t%d\t%d\n' % ((tm,) + prov[tm]) for tm in sorted(prov)))
                .encode('ascii'))
    print('make_ctl_certs: %d certificates in %d shards; not compiled: %s'
          % (len(cert), len(by), ', '.join('%s %d' % kv for kv in sorted(notok.items())) or 'none'))


if __name__ == '__main__':
    main()
