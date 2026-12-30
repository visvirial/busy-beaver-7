#!/usr/bin/env python3
"""check_sources.py [ROOT]: offline consistency check of coq/proofs and certs (no Coq needed).

The proof files are a pure function of certs/ (scripts/gen_bitpack.py). This check requires:
  - every certificate row is well formed (7-state TM, kind TC with d != 0 or CYCLER with d = 0, p > 0, T > 0, ...)
    and no TM has two rows;
  - coq/proofs/<shard>/ contains exactly the files gen_bitpack.py renders from certs/, byte for byte (so every
    certificate row has exactly one lemma  ~halts (TM_from_str "<tm>") c0  with that row's hints, and there is no
    other lemma or file);
  - the file and lemma columns of certs/ name that lemma;
  - independently of the rendering, the lemma statements found in coq/proofs are about distinct TMs, each with a
    certificate row of the matching kind that names this file and lemma, and every row has such a lemma;
  - the bouncer part (scripts/gen_bouncers.py check): every certificate in certs/bouncers/ is well formed, the
    rendering of every bouncer proof file has the lemma count and sha256 listed in the manifest
    certs/bouncers/files.tsv and no other file is listed, no machine has two bouncer certificates, the machine set
    has the count and sha256 stated in the manifest, and no bouncer machine has a TC/CYCLER certificate or a row in
    halters/*.tsv;
  - the CTL part (scripts/gen_ctl.py check): the same for certs/ctl/ and its manifest certs/ctl/files.tsv, and no
    CTL machine has a TC/CYCLER certificate, a bouncer certificate or a row in halters/*.tsv;
  - the RRBA part (scripts/gen_rrba.py check): the same for certs/rrba/ and its manifest certs/rrba/files.tsv (and
    the configuration list and chunk table of every stage), and no RRBA machine has a TC/CYCLER, bouncer or CTL
    certificate or a row in halters/*.tsv (so the four proof families and the halters are pairwise disjoint);
  - the halt part (scripts/gen_halt.py check): every certificate in certs/halt/ is well formed, the rendering of
    every halt proof file has the lemma count and sha256 listed in the manifest certs/halt/files.tsv and no other
    file is listed, the machines of certs/halt/<table>.tsv are exactly those of halters/<table>.tsv with the same
    step counts (for all three tables), the machine set has the count and sha256 stated in the manifest, and no
    halting machine has a TC/CYCLER certificate (the other families exclude the halters themselves, see above);
  - the accel part (scripts/gen_accel.py check): the same for certs/accel/ and its manifest certs/accel/files.tsv, and no
    machine of it has a certificate of any other family or a row in halters/*.tsv;
  - the dedicated proofs (scripts/gen_special.py check): coq/special/ holds exactly the files of certs/special/index.tsv, they
    use no forbidden command and no undeclared framework file, the manifest certs/special/files.tsv is the rendering of the
    index, and no machine of it occurs in another family or in halters/*.tsv.
Exit 0 only if no problem is found."""
import glob, os, re, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..'))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
import gen_accel  # noqa: E402
import gen_bitpack  # noqa: E402
import gen_bouncers  # noqa: E402
import gen_ctl  # noqa: E402
import gen_halt  # noqa: E402
import gen_rrba  # noqa: E402
import gen_special  # noqa: E402

LEMMA = re.compile(r'^Lemma (nh_\d+): ~halts \(TM_from_str "([^"]*)"\) c0\.\n(Proof\..*)$', re.M)


def main():
    bad = []
    files, certs, _ = gen_bitpack.plan(ROOT, bad)
    disk = gen_bitpack.on_disk(ROOT)
    for rel, p in disk.items():
        if rel not in files:
            bad.append('unexpected file coq/proofs/%s' % rel)
        elif open(p).read() != files[rel]:
            bad.append('coq/proofs/%s differs from the scripts/gen_bitpack.py rendering of certs/' % rel)
    for rel in files:
        if rel not in disk:
            bad.append('missing file coq/proofs/%s' % rel)
    for shard, text in certs.items():
        if open(os.path.join(ROOT, 'certs', shard + '.tsv')).read() != text:
            bad.append('certs/%s.tsv: file/lemma columns or row order differ from the rendering' % shard)
    # independent cross-check: the lemmas found in the files vs. the certificate rows
    cert = {}
    for f in sorted(glob.glob(os.path.join(ROOT, 'certs', '*.tsv'))):
        for l in open(f):
            x = l.rstrip('\n').split('\t')
            if x[0] != 'tm' and len(x) == 11:
                cert[x[0]] = (x[1], x[9], x[10])
    claimed = {}
    for rel, p in disk.items():
        if not rel.endswith('.v'):
            continue
        for name, tm, proof in LEMMA.findall(open(p).read()):
            kind = 'CYCLER' if ('bp_CY2_spec' in proof or 'N.to_nat' in proof) else 'TC'
            if tm in claimed:
                bad.append('TM claimed twice: %s (%s, %s)' % (tm, claimed[tm], rel))
            claimed[tm] = rel
            c = cert.get(tm)
            if c is None:
                bad.append('lemma without certificate: %s (%s)' % (tm, rel))
            elif c[0] != kind:
                bad.append('kind mismatch %s: cert %s, lemma %s' % (tm, c[0], kind))
            elif (c[1] + '.v', c[2]) != (rel, name):
                bad.append('certificate of %s names %s %s, the lemma is %s %s' % (tm, c[1], c[2], rel, name))
    for tm in cert:
        if tm not in claimed:
            bad.append('certificate without lemma: %s' % tm)
    print('check_sources: %d proof files, %d lemmas, %d certificate rows, %d problems' %
          (len([r for r in disk if r.endswith('.v')]), len(claimed), len(cert), len(bad)))
    if os.path.isdir(os.path.join(ROOT, 'certs', 'bouncers')):
        msg, bb = gen_bouncers.check(ROOT, min(8, os.cpu_count() or 1))
        print('check_sources: ' + msg)
        bad += bb
    if os.path.isdir(os.path.join(ROOT, 'certs', 'ctl')):
        msg, bc = gen_ctl.check(ROOT, min(8, os.cpu_count() or 1))
        print('check_sources: ' + msg)
        bad += bc
    if os.path.isdir(os.path.join(ROOT, 'certs', 'rrba')):
        msg, br = gen_rrba.check(ROOT, min(8, os.cpu_count() or 1))
        print('check_sources: ' + msg)
        bad += br
    if os.path.isdir(os.path.join(ROOT, 'certs', 'halt')):
        msg, bh = gen_halt.check(ROOT)
        print('check_sources: ' + msg)
        bad += bh
    if os.path.isdir(os.path.join(ROOT, 'certs', 'accel')):
        msg, ba = gen_accel.check(ROOT)
        print('check_sources: ' + msg)
        bad += ba
    if os.path.isdir(os.path.join(ROOT, 'certs', 'special')) or os.path.isdir(os.path.join(ROOT, 'coq', 'special')):
        msg, bs = gen_special.check(ROOT)
        print('check_sources: ' + msg)
        bad += bs
    for b in bad[:100]:
        print('PROBLEM', b)
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
