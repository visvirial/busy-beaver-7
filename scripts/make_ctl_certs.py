#!/usr/bin/env python3
"""make_ctl_certs.py: build certs/ctl/ from the Coq check of the CTL run (maintainers only).

usage: scripts/make_ctl_certs.py --decided DECIDED.tsv --final FINAL.tsv [FINAL.tsv ...] [--rescue RESCUE.tsv ...]
                                 [--input HOLDOUTS.txt.gz] [--stage a] [--root R] [--replace]

DECIDED.tsv  the decider result of the run: TM <tab> config index <tab> seconds <tab> host:chunk (chunk = cNNNN,
             the chunk of 5,000 input machines the machine was decided in)
FINAL.tsv    the Coq check of the run (bb7stageA_coq driver, rounds/*/final.tsv): TM <tab> config index <tab>
             status <tab> certificate term; status OK<k> means the lemma rendered from that certificate term was
             compiled successfully (pass k)
--rescue     certificates found after the Coq check for machines whose lemma failed there (a different decider
             parameter, e.g. another NG_n/bs_n): TM <tab> certificate term, or TM <tab> status <tab> seconds <tab>
             certificate term (only status OK is used); every row must be a machine of DECIDED.tsv without an OK
             status in FINAL.tsv, and its lemma must have compiled
--allow-other-config
             accept an OK row of FINAL.tsv whose configuration is not the deciding one (its certificate was printed by
             that other configuration); it is recorded like a rescue (coq_pass r, config = the deciding one)
--input      the input list of the run (one TM per line, optionally after other columns): every certificate must be
             about an input machine

Only machines with an OK status (or a rescue row) get a certificate line "<tm> <certificate term>"; the line is the
compiled term, unchanged. Decided machines without one are left out and counted. The provenance of every certificate (input chunk, decider configuration, Coq pass) is written to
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
    ap.add_argument('--rescue', nargs='*', default=[]); ap.add_argument('--allow-other-config', action='store_true')
    ap.add_argument('--input'); ap.add_argument('--stage', default='a'); ap.add_argument('--replace', action='store_true')
    a = ap.parse_args()
    chunk, dcfg = {}, {}
    for l in open(a.decided):
        x = l.rstrip('\n').split('\t')
        m = re.search(r':c(\d{4})$', x[3])
        if not m:
            sys.exit('make_ctl_certs.py: no chunk for %s' % x[0])
        chunk[x[0]] = int(m.group(1)); dcfg[x[0]] = int(x[1])
    cert, notok, prov, other = {}, collections.Counter(), {}, 0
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
                # the certificate was printed by another configuration than the deciding one (e.g. a test sample
                # run outside the cascade): still a compiled lemma, recorded like a rescue (coq_pass r)
                if not a.allow_other_config:
                    sys.exit('make_ctl_certs.py: %s: configuration %s in the Coq check, %d in the decider result'
                             % (tm, cfg, dcfg[tm]))
                other += 1
                cert[tm] = term; prov[tm] = (chunk[tm], dcfg[tm], 'r'); continue
            cert[tm] = term; prov[tm] = (chunk[tm], int(cfg), st[2:])
    final = len(cert) - other
    for p in a.rescue:
        for l in open(p):
            x = l.rstrip('\n').split('\t')
            if len(x) not in (2, 4):
                sys.exit('make_ctl_certs.py: %s: malformed rescue row %r' % (p, l))
            tm, term = x[0], x[-1]
            if len(x) == 4 and x[1] != 'OK':
                notok['rescue ' + x[1]] += 1; continue
            if tm not in chunk:
                sys.exit('make_ctl_certs.py: rescued %s is not in the decider result' % tm)
            if tm in cert and (prov[tm][2] != 'r' or cert[tm] != term):
                sys.exit('make_ctl_certs.py: rescued %s already has a compiled certificate' % tm)
            cert[tm] = term; prov[tm] = (chunk[tm], dcfg[tm], 'r')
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
        f.write((PROV_HEADER + ''.join('%s\tc%04d\t%d\t%s\n' % ((tm,) + prov[tm]) for tm in sorted(prov)))
                .encode('ascii'))
    passes = collections.Counter(v[2] for v in prov.values())
    print('make_ctl_certs: %d certificates in %d shards (coq_pass %s; %d rescued, %d from another configuration); '
          'not compiled: %s; '
          '%d of %d decided machines left out'
          % (len(cert), len(by), ', '.join('%s %d' % kv for kv in sorted(passes.items())), len(cert) - final - other, other,
             ', '.join('%s %d' % kv for kv in sorted(notok.items())) or 'none', len(chunk) - len(cert), len(chunk)))


if __name__ == '__main__':
    main()
