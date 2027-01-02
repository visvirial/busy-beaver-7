#!/usr/bin/env python3
"""gen_special.py: machines with a dedicated, hand-written Coq proof (coq/special/).

All other proof files are rendered from certificates, so scripts/check_log.py can check them line by line. A dedicated
proof cannot be checked that way: it could, for example, redefine `halts` before it states its theorem. Therefore the
claim itself is made in another file. For every row of certs/special/index.tsv this script renders the claim file

    From BusyCoq Require Import Individual72.
    From BusyCoq Require <module>.
    Require Import String. Open Scope string.
    Lemma h_1: halts (TM_from_str "<tm>") c0.
    Proof. exact <module>.<theorem>. Time Qed.
    Definition ALL := (h_1). Print Assumptions ALL.          (two lines)

(`nh_1: ~halts ...` for claim N). If the column `proof` of the row is `compute`, the theorem has a premise <computation> = true
and the claim file carries out the computation (so it is not part of the library build):
    Proof. apply <module>.<theorem>. vm_cast_no_check (eq_refl true). Time Qed.
<module> is required but not imported, so none of its notations and short names exist
in the claim file: `halts`, `TM_from_str` and `c0` are those of the framework, and Coq accepts the file only if the
dedicated theorem is convertible to exactly this statement. Print Assumptions covers the dedicated proof as well.
The dedicated files are compiled with the framework, into _build/lib (scripts/build.sh).

certs/special/index.tsv, tab-separated, sorted by machine:
    tm  claim (H halts, N does not halt)  module (coq/special/<module>.v)  theorem  proof (exact, compute)  uses (extra framework modules, comma
    separated, or -)  est_ms (compile time of the claim file)  steps (H: information only, or -)  source
certs/special/files.tsv is the manifest: file, lemmas, est_ms, sha256 of the claim file; file = <h|n>/<module>.

usage: scripts/gen_special.py [--root R] render [--out DIR] [FILE ...]   write the claim files (default _build/special)
       scripts/gen_special.py [--root R] check                           validate index, manifest and coq/special/
       scripts/gen_special.py [--root R] manifest                        rewrite the manifest (maintainers only)
"""
import argparse, glob, gzip, hashlib, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
INDEX, MANIFEST, SRC = 'certs/special/index.tsv', 'certs/special/files.tsv', 'coq/special'
HEADER = 'tm\tclaim\tmodule\ttheorem\tproof\tuses\test_ms\tsteps\tsource'
MHEADER = 'file\tlemmas\test_ms\tsha256\n'
TM = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
IDENT = r'[A-Za-z][A-Za-z0-9_]*'
FRAMEWORK = ('BB72', 'Individual72')      # every dedicated file may use these; more are listed in `uses`
IMPORT = 'From BusyCoq Require Import Individual72.'
SCOPE = 'Require Import String. Open Scope string.'
REQUIRE_RE = re.compile(r'^From BusyCoq Require (' + IDENT + r')\.$')
LEMMA_RE = {'H': re.compile(r'^Lemma h_1: halts \(TM_from_str "(' + TM + r')"\) c0\.$'),
            'N': re.compile(r'^Lemma nh_1: ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')}
PROOF_RE = {'exact': re.compile(r'^Proof\. exact (' + IDENT + r')\.(' + IDENT + r')\. Time Qed\.$'),
            'compute': re.compile(r'^Proof\. apply (' + IDENT + r')\.(' + IDENT + r')\. vm_cast_no_check \(eq_refl true\)\. Time Qed\.$')}
# not allowed in coq/special/ (comments and strings removed): anything that assumes a statement, switches off a check of
# the kernel, loads code or files, or acts outside the file without being imported
FORBID = re.compile(r'\b(Admitted|admit|give_up|Axioms?|Parameters?|Hypothes[ie]s|Variables?|Conjecture|Context|Declare|Unset|Set|'
                    r'Extract|Extraction|Load|Redirect|Drop|Cd|Fail|Export|Global|global|export|native_compute|'
                    r'bypass_check|Canonical|Coercion|Add|Include|Module|Primitive|Register|Comments)\b')


def read_index(root):
    """rows (dicts) and problems"""
    rows, bad = [], []
    p = os.path.join(root, INDEX)
    if not os.path.exists(p):
        return rows, bad
    ll = open(p, encoding='ascii').read().split('\n')
    if ll[0] != HEADER or ll[-1] != '':
        return rows, ['%s: bad header or no newline at the end' % INDEX]
    for n, l in enumerate(ll[1:-1], 2):
        x = l.split('\t')
        if not (len(x) == 9 and re.fullmatch(TM, x[0]) and x[1] in ('H', 'N') and re.fullmatch(IDENT, x[2])
                and re.fullmatch(IDENT, x[3]) and x[4] in PROOF_RE and re.fullmatch(r'-|%s(,%s)*' % (IDENT, IDENT), x[5])
                and re.fullmatch(r'[1-9]\d*', x[6]) and re.fullmatch(r'-|[1-9]\d*', x[7]) and x[8]):
            bad.append('%s:%d: malformed row' % (INDEX, n)); continue
        rows.append(dict(zip(HEADER.split('\t'), x)))
    if [r['tm'] for r in rows] != sorted(set(r['tm'] for r in rows)):
        bad.append('%s: not sorted by machine, or a machine occurs twice' % INDEX)
    if len(set(r['module'] for r in rows)) != len(rows):
        bad.append('%s: a module occurs twice' % INDEX)
    return rows, bad


def file_id(r):
    return '%s/%s' % (r['claim'].lower(), r['module'])


def uses(r):
    return [] if r['uses'] == '-' else r['uses'].split(',')


def render(r):
    name, stmt = ('h_1', 'halts') if r['claim'] == 'H' else ('nh_1', '~halts')
    proof = 'exact %s.%s.' if r['proof'] == 'exact' else 'apply %s.%s. vm_cast_no_check (eq_refl true).'
    return '\n'.join(['(* Generated by scripts/gen_special.py from certs/special/index.tsv; do not edit. *)', IMPORT,
                      'From BusyCoq Require %s.' % r['module'], SCOPE,
                      'Lemma %s: %s (TM_from_str "%s") c0.' % (name, stmt, r['tm']),
                      'Proof. %s Time Qed.' % (proof % (r['module'], r['theorem'])),
                      'Definition ALL := (%s).' % name, 'Print Assumptions ALL.', ''])


def manifest_text(rows):
    return MHEADER + ''.join('%s\t1\t%s\t%s\n' % (file_id(r), r['est_ms'], hashlib.sha256(render(r).encode()).hexdigest())
                             for r in sorted(rows, key=file_id))


def read_manifest(root):
    """{file id: (lemmas, est_ms, sha256)}"""
    p = os.path.join(root, MANIFEST)
    if not os.path.exists(p):
        return {}
    return {x[0]: (int(x[1]), int(x[2]), x[3]) for x in (l.rstrip('\n').split('\t') for l in open(p)) if x[0] != 'file'}


def strip_comments(s):
    """the source without comments (nested) and strings"""
    out, i, d, q = [], 0, 0, False
    while i < len(s):
        if q:
            q = s[i] != '"'; i += 1; continue
        if s[i] == '"':
            q = True; i += 1; continue
        if s.startswith('(*', i):
            d += 1; i += 2; out.append(' '); continue
        if d and s.startswith('*)', i):
            d -= 1; i += 2; continue
        if not d:
            out.append(s[i])
        i += 1
    return ''.join(out), d == 0 and not q


def check_source(root, r):
    """the token rules and the BusyCoq imports of a dedicated file (they must be covered by the verification key)"""
    p = '%s/%s.v' % (SRC, r['module']); bad = []
    if not os.path.isfile(os.path.join(root, p)):
        return ['missing file %s' % p]
    code, closed = strip_comments(open(os.path.join(root, p), encoding='utf-8').read())
    if not closed:
        bad.append('%s: unterminated comment or string' % p)
    m = FORBID.search(code)
    if m:
        bad.append('%s: forbidden token %r' % (p, m.group(0)))
    ok = set(FRAMEWORK) | set(uses(r))
    froms = re.findall(r'\bFrom\s+(\S+)\s+Require\s+(?:Import\s+)?([^.]*)\.\s', code)
    if len(froms) != len(re.findall(r'\bFrom\b', code)):
        bad.append('%s: From ... Require command not understood' % p)
    for lib, mods in froms:
        for x in mods.split():
            if lib != 'BusyCoq' or x not in ok:
                bad.append('%s: import %s.%s is not declared in the index' % (p, lib, x))
    if re.search(r'\bBusyCoq\s*\.', code):
        bad.append('%s: qualified BusyCoq name' % p)
    for u in uses(r):
        if not os.path.isfile(os.path.join(root, 'coq/framework/%s.v' % u)):
            bad.append('%s: no framework file %s.v' % (INDEX, u))
    return bad


def other_claims(root, tms):
    """machines of tms that occur in a certificate or halter table of another family"""
    res = {}
    fs = sorted(glob.glob(os.path.join(root, 'certs', '*.tsv')) + glob.glob(os.path.join(root, 'halters', '*.tsv')) +
                [f for d in ('bouncers', 'ctl', 'rrba', 'accel') for f in glob.glob(os.path.join(root, 'certs', d, '*.certs.gz'))] +
                glob.glob(os.path.join(root, 'certs', 'halt', '*.tsv')))
    pats = [(t, t.encode()) for t in tms]
    for f in fs:
        s = (gzip.open if f.endswith('.gz') else open)(f, 'rb').read()
        for t, b in pats:
            if b in s:
                res.setdefault(t, os.path.relpath(f, root))
    return res


def check(root):
    rows, bad = read_index(root)
    for r in rows:
        bad += check_source(root, r)
    have = set(os.path.relpath(f, os.path.join(root, SRC)) for f in glob.glob(os.path.join(root, SRC, '**', '*'), recursive=True))
    for f in sorted(have - set(r['module'] + '.v' for r in rows) - {'README.md'}):
        bad.append('unexpected file %s/%s' % (SRC, f))
    for r in rows:
        if os.path.exists(os.path.join(root, 'coq/framework/%s.v' % r['module'])):
            bad.append('%s/%s.v has the name of a framework file' % (SRC, r['module']))
    p = os.path.join(root, MANIFEST)
    if (open(p).read() if os.path.exists(p) else '') != manifest_text(rows):
        bad.append('%s differs from the rendering of the index' % MANIFEST)
    for t, f in sorted(other_claims(root, [r['tm'] for r in rows]).items()):
        bad.append('special machine %s also in %s' % (t, f))
    return 'gen_special check: %d dedicated proofs, %d problems' % (len(rows), len(bad)), bad


def cmd_render(a):
    rows, bad = read_index(a.root)
    man = read_manifest(a.root)
    if bad:
        sys.exit('gen_special.py: %s' % bad[0])
    want = set('/'.join((f[:-2] if f.endswith('.v') else f).split('/')[-2:]) for f in a.files) or set(man)
    by = {file_id(r): r for r in rows}
    for f in sorted(want):
        if f not in man or f not in by:
            sys.exit('gen_special.py: not in the manifest: %s' % f)
        text = render(by[f])
        if hashlib.sha256(text.encode()).hexdigest() != man[f][2]:
            sys.exit('gen_special.py: rendering of %s differs from the manifest (run check)' % f)
        p = os.path.join(a.out, f + '.v')
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, 'w').write(text)
    print('gen_special: %d files rendered to %s' % (len(want), os.path.relpath(a.out, a.root)), file=sys.stderr)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(HERE, '..'))
    sp = ap.add_subparsers(dest='cmd', required=True)
    p = sp.add_parser('render'); p.add_argument('--out'); p.add_argument('files', nargs='*')
    sp.add_parser('check'); sp.add_parser('manifest')
    a = ap.parse_args()
    a.root = os.path.abspath(a.root)
    if a.cmd == 'render':
        a.out = os.path.abspath(a.out or os.path.join(a.root, '_build', 'special'))
        return cmd_render(a)
    if a.cmd == 'manifest':
        rows, bad = read_index(a.root)
        if bad:
            sys.exit('gen_special.py: %s' % bad[0])
        open(os.path.join(a.root, MANIFEST), 'w').write(manifest_text(rows)); return 0
    msg, bad = check(a.root)
    print(msg)
    for b in bad:
        print('PROBLEM', b)
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
