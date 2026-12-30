#!/usr/bin/env python3
"""gen_accel.py: render the proof files of the accelerated checker from certs/accel/ (coq/framework/BlockSim72.v).

BlockSim72.accel runs a machine on a run-length encoded tape and decides halting, cycling and translated cycling, so a
proof costs as many operations as the accelerated simulation (tools/blocksim/) instead of one per machine step. Like the
bouncer, CTL, RRBA and halt files, the proof files are not committed. They are a pure, deterministic function of the
committed certificates certs/accel/<shard>.certs.gz and are rendered on demand into _build/accel/. The manifest
certs/accel/files.tsv lists every file with its lemma count, estimated compile time and the sha256 of its text;
`render` refuses to write a file whose text differs from the manifest, and `check` re-renders everything and compares.

usage: scripts/gen_accel.py [--root R] render [--out DIR] [FILE ...]
         write the proof files (default: all) to DIR (default _build/accel) as DIR/<shard>/<file>.v;
         FILE is a file id <shard>/<file>, accel/<shard>/<file> or a path ending in <shard>/<file>.v
       scripts/gen_accel.py [--root R] check
         validate every certificate, re-render every file and compare with the manifest; check that no machine has two
         certificates, that the machine set (and that of either kind) matches the manifest's count and sha256, and that
         no machine has a certificate of another family (certs/*.tsv, certs/bouncers/, certs/ctl/, certs/rrba/) or a
         row in halters/*.tsv (whose machines are those of certs/halt/)
       scripts/gen_accel.py [--root R] manifest
         rewrite certs/accel/files.tsv from the certificates (maintainers only)
       scripts/gen_accel.py [--root R] certs [--first J] LIST
         rewrite certs/accel/*.certs.gz from LIST, certificate lines in any order (maintainers only). With --first the
         shards are numbered from J and all other shards are kept: the children of halters, which are not in the
         holdout list, are in n100
       scripts/gen_accel.py [--root R] locate TM
         print the file id and lemma name of a machine

Certificate line (one machine per line, gzip-compressed per shard, sorted by machine, single spaces):
    <tm> <H|N> <p> <K> <N> <steps>
    H, N    the claim: the machine halts / does not halt. Shards h<NNN> hold only H lines, shards n<NNN> only N lines,
            so no file mixes the two claims
    p       block size of the run-length encoded tape, 1 to 12
    K       largest number of cell-by-cell steps inside one window
    N       largest number of chain operations (the operations counted by tools/blocksim plus 16)
    steps   H: the number of steps until the undefined transition is reached, counting it, as computed by
            tools/blocksim; N: `-`. It is information only: neither the lemma nor its proof mentions it
Every line becomes exactly one lemma (i = position in the file, from 1), one of

    Lemma h_<i>: halts (TM_from_str "<tm>") c0.
    Proof. apply (accel_halts _ <p> (Pos.to_nat <K>) <N>). vm_cast_no_check (eq_refl (Some true)). Time Qed.

    Lemma nh_<i>: ~halts (TM_from_str "<tm>") c0.
    Proof. apply (accel_nonhalts _ <p> (Pos.to_nat <K>) <N>). vm_cast_no_check (eq_refl (Some false)). Time Qed.

and every file ends with  Definition ALL := (...). Print Assumptions ALL.  The theorems hold for all p, K and N; the
values are hints only: a wrong value, or a wrong claim, makes Qed fail and can never produce a false lemma.

Packing (deterministic, depends only on the certificate lines): shard number j of a kind holds the machines
j*1000 ... j*1000+999 of the sorted list of that kind (n100: of the list of the children of halters). Per shard, the machines are sorted by estimated Qed time and then
by TM; files are filled in this order and closed when the estimate reaches TARGET_S seconds or the file has MAX_PER_FILE
lemmas. Files are <shard>/<shard>_A<nnnn>.v. The estimate (reference machine: one core, Coq 8.20.1, the unit of the other
generators) is EST_FILE per file plus EST_LEMMA + N * (EST_OP + EST_OP_P * p) per lemma. The form was fitted to the
measured times of all 224,316 machines of the first list (90% within 40% of it).
"""
import argparse, gzip, hashlib, io, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_bouncers  # noqa: E402

TARGET_S = 300.0
MAX_PER_FILE = 100
PER_SHARD = 1000
EST_FILE = 1.0                         # loading the framework, Print Assumptions ALL
EST_LEMMA = 0.3
EST_OP, EST_OP_P = 0.6e-6, 0.05e-6     # seconds per chain operation: constant part, part per cell of a block

TM = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
HINTS = r'(1[0-2]|[1-9]) ([1-9]\d{0,7}) ([1-9]\d{0,11})'       # p K N
CERTRE = re.compile('^(' + TM + ') (?:(H) ' + HINTS + r' ([1-9]\d{0,29})|(N) ' + HINTS + ' (-))$')
SHARDRE = re.compile(r'^[hn]\d{3}$')
DIRNAME = os.path.join('certs', 'accel')
MANIFEST = os.path.join(DIRNAME, 'files.tsv')
MHEADER = 'file\tlemmas\test_ms\tsha256\n'

HDR = """(* BB(7) holdouts: %s by the accelerated block simulator (coq/framework/BlockSim72.v: %s).
   Generated by scripts/gen_accel.py from %s; do not edit. *)
From BusyCoq Require Import Individual72 BlockSim72.
Require Import String PArith. Open Scope string.
"""
IMPORTS = ['From BusyCoq Require Import Individual72 BlockSim72.', 'Require Import String PArith. Open Scope string.']
assert HDR.endswith(''.join(l + '\n' for l in IMPORTS))
# kind: (lemma prefix, claim, theorem, value of the checker, title)
KINDS = {'H': ('h', 'halts', 'accel_halts', 'true', 'halting'),
         'N': ('nh', '~halts', 'accel_nonhalts', 'false', 'non-halting')}
PROOF = 'Proof. apply (%s _ %s (Pos.to_nat %s) %s). vm_cast_no_check (eq_refl (Some %s)). Time Qed.'
# scripts/check_log.py accepts exactly these two lines per lemma, all of one kind in a file
LEMMA_RE = {k: re.compile(r'^Lemma %s_(\d+): %s \(TM_from_str "(%s)"\) c0\.$' % (v[0], v[1], TM)) for k, v in KINDS.items()}
PROOF_RE = {k: re.compile('^' + re.escape(PROOF % (v[2], '@', '@', '@', v[3])).replace('@', '%s') %
                          tuple(HINTS.split(' ')) + '$') for k, v in KINDS.items()}


def est(c):
    """estimated Qed seconds of certificate c = (tm, kind, p, K, N, steps)"""
    return EST_LEMMA + int(c[4]) * (EST_OP + EST_OP_P * int(c[2]))


def lemma(i, c):
    pre, claim, thm, val, _ = KINDS[c[1]]
    return 'Lemma %s_%d: %s (TM_from_str "%s") c0.\n%s\n' % (pre, i, claim, c[0], PROOF % (thm, c[2], c[3], c[4], val))


def source(shard):
    return 'certs/accel/%s.certs.gz' % shard


def render(src, certs):
    """the text of one proof file; src is named in its header comment; all certificates have the same kind"""
    kind, = set(c[1] for c in certs)
    pre, _, thm, _, title = KINDS[kind]
    return (HDR % (title, thm, src) + ''.join(lemma(i, c) for i, c in enumerate(certs, 1)) +
            'Definition ALL := (%s).\nPrint Assumptions ALL.\n'
            % ', '.join('%s_%d' % (pre, i) for i in range(1, len(certs) + 1)))


def parse(line):
    """the certificate (tm, kind, p, K, N, steps) of a line, or None"""
    m = CERTRE.match(line)
    return m and tuple(x for x in m.groups() if x is not None)


def shards(root):
    d = os.path.join(root, DIRNAME)
    if not os.path.isdir(d):
        return []
    return [f[:-len('.certs.gz')] for f in sorted(os.listdir(d)) if f.endswith('.certs.gz')]


def unexpected_files(root):
    d = os.path.join(root, DIRNAME)
    if not os.path.isdir(d):
        return []
    return sorted(f for f in os.listdir(d) if f != 'files.tsv' and not re.match(r'^[hn]\d{3}\.certs\.gz$', f))


def read_shard(root, shard, bad):
    """[(tm, kind, p, K, N, steps)] in file order; problems are appended to bad"""
    if not SHARDRE.match(shard):
        bad.append('unexpected certificate file %s/%s.certs.gz' % (DIRNAME, shard))
        return []
    with gzip.open(os.path.join(root, DIRNAME, shard + '.certs.gz'), 'rt', encoding='ascii', newline='') as f:
        text = f.read()
    if not text.endswith('\n'):
        bad.append('%s/%s.certs.gz: empty or no final newline' % (DIRNAME, shard))
    out, prev = [], ''
    for ln, l in enumerate(text.split('\n')[:-1], 1):
        c = parse(l)
        if not c:
            bad.append('%s/%s.certs.gz:%d: malformed certificate line' % (DIRNAME, shard, ln)); continue
        if c[1] != shard[0].upper():
            bad.append('%s/%s.certs.gz:%d: %s certificate in this shard' % (DIRNAME, shard, ln, c[1])); continue
        if c[0] <= prev:
            bad.append('%s/%s.certs.gz:%d: lines not sorted by machine (or a duplicate)' % (DIRNAME, shard, ln))
        prev = c[0]
        out.append(c)
    return out


def plan_shard(shard, certs):
    """[(file id, [certs])] for one shard."""
    groups, cur, e = [], [], EST_FILE
    for c in sorted(certs, key=lambda c: (est(c), c[0])):
        cur.append(c); e += est(c)
        if e >= TARGET_S or len(cur) >= MAX_PER_FILE:
            groups.append(cur); cur, e = [], EST_FILE
    if cur:
        groups.append(cur)
    return [('%s/%s_A%04d' % (shard, shard, k), g) for k, g in enumerate(groups, 1)]


def file_est_ms(g):
    return int(round((EST_FILE + sum(est(c) for c in g)) * 1000))


def all_files(root):
    """([(file, lemmas, est_ms, sha256)], {kind: [tm]}, problems)"""
    rows, tms, bad = [], {}, []
    for f in unexpected_files(root):
        bad.append('unexpected file %s/%s' % (DIRNAME, f))
    for sh in shards(root):
        certs = read_shard(root, sh, bad)
        for fid, g in plan_shard(sh, certs):
            rows.append((fid, len(g), file_est_ms(g), hashlib.sha256(render(source(sh), g).encode('ascii')).hexdigest()))
        tms.setdefault(sh[0].upper(), []).extend(c[0] for c in certs)
    return rows, tms, bad


def read_manifest(root):
    """({file id: (lemmas, est_ms, sha256)}, machines, set sha256, {kind: (machines, sha256)});
    ({}, 0, '', {}) if there is no manifest."""
    p = os.path.join(root, MANIFEST)
    if not os.path.exists(p):
        return {}, 0, '', {}
    rows, n, h, per = {}, 0, '', {}
    for l in open(p):
        l = l.rstrip('\n')
        if l.startswith('#'):
            m = re.match(r'^# machines (\d+) sha256 ([0-9a-f]{64})$', l)
            if m:
                n, h = int(m.group(1)), m.group(2)
            m = re.match(r'^# kind ([HN]) machines (\d+) sha256 ([0-9a-f]{64})$', l)
            if m:
                per[m.group(1)] = (int(m.group(2)), m.group(3))
            continue
        x = l.split('\t')
        if x[0] == 'file' or len(x) != 4:
            continue
        rows[x[0]] = (int(x[1]), int(x[2]), x[3])
    return rows, n, h, per


def kind_sets(tms):
    return {k: (len(v), gen_bouncers.set_hash(v)) for k, v in sorted(tms.items())}


def other_claims(root):
    """{tm: where} for the certificates of all other families and the halter tables (machine strings only)"""
    import gen_rrba
    res = gen_rrba.other_claims(root)
    for sh in gen_rrba.shards(root):
        bad = []
        for c in gen_rrba.read_shard(root, sh, bad):
            res.setdefault(c[0], 'certs/rrba/%s.certs.gz' % sh)
        if bad:
            sys.exit('gen_accel.py: %s' % bad[0])
    return res


def norm_id(s):
    s = s.replace('\\', '/')
    if s.endswith('.v'):
        s = s[:-2]
    parts = s.split('/')
    if len(parts) < 2:
        raise ValueError('not an accel file id: %s' % s)
    return '/'.join(parts[-2:])


def cmd_render(a):
    man, _, _, _ = read_manifest(a.root)
    if not man:
        sys.exit('gen_accel.py: no manifest %s' % MANIFEST)
    want = None
    if a.files:
        want = set(norm_id(f) for f in a.files)
        unknown = sorted(want - set(man))
        if unknown:
            sys.exit('gen_accel.py: not in the manifest: %s' % ' '.join(unknown[:5]))
    n = 0
    for shard in sorted(set(f.split('/')[0] for f in (want or man))):
        bad = []
        if shard not in shards(a.root):
            sys.exit('gen_accel.py: no certificate file %s' % source(shard))
        certs = read_shard(a.root, shard, bad)
        if bad:
            sys.exit('gen_accel.py: %s' % bad[0])
        planned = plan_shard(shard, certs)
        if set(f for f, _ in planned) != set(f for f in man if f.split('/')[0] == shard):
            sys.exit('gen_accel.py: the files of shard %s differ from the manifest (run check)' % shard)
        for fid, g in planned:
            if want is not None and fid not in want:
                continue
            text = render(source(shard), g)
            if hashlib.sha256(text.encode('ascii')).hexdigest() != man[fid][2] or len(g) != man[fid][0]:
                sys.exit('gen_accel.py: rendering of %s differs from the manifest (run check)' % fid)
            p = os.path.join(a.out, fid + '.v')
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if not os.path.exists(p) or open(p, encoding='ascii').read() != text:
                with open(p + '.tmp', 'w', encoding='ascii') as f:
                    f.write(text)
                os.replace(p + '.tmp', p)
            n += 1
    print('gen_accel: %d files rendered to %s' % (n, os.path.relpath(a.out, a.root)), file=sys.stderr)


def check(root):
    """(one-line summary, [problems]) of the complete check (see the module docstring)"""
    man, mn, mh, mper = read_manifest(root)
    rows, tms, bad = all_files(root)
    if not man:
        bad.append('missing manifest %s' % MANIFEST)
    seen = set()
    for r in rows:
        m = man.get(r[0])
        if m is None:
            bad.append('file %s is not in the manifest' % r[0])
        elif r[1:] != m:
            bad.append('file %s: lemmas/estimate/sha256 differ from the manifest' % r[0])
        seen.add(r[0])
    for f in man:
        if f not in seen:
            bad.append('manifest file %s is not rendered from the certificates' % f)
    allt = [t for v in tms.values() for t in v]
    if len(set(allt)) != len(allt):
        bad.append('%d machines have more than one accel certificate' % (len(allt) - len(set(allt))))
    h = gen_bouncers.set_hash(allt)
    if (len(allt), h) != (mn, mh):
        bad.append('machine set: %d machines, sha256 %s; the manifest says %d, %s' % (len(allt), h, mn, mh))
    ks = kind_sets(tms)
    if ks != mper:
        bad.append('machine sets per kind differ from the manifest')
    oth = other_claims(root)
    ov = sorted(t for t in set(allt) if t in oth)
    for t in ov[:20]:
        bad.append('accel machine %s also in %s' % (t, oth[t]))
    if len(ov) > 20:
        bad.append('... %d accel machines in total also have another certificate or a halters row' % len(ov))
    return ('gen_accel check: %d shards, %d files, %d lemmas, machine set sha256 %s%s, %d problems'
            % (len(shards(root)), len(rows), len(allt), h,
               ''.join('; %s: %d lemmas' % (KINDS[k][4], v[0]) for k, v in ks.items()), len(bad))), bad


def cmd_check(a):
    msg, bad = check(a.root)
    print(msg)
    for b in bad[:100]:
        print('PROBLEM', b)
    return 1 if bad else 0


def cmd_manifest(a):
    rows, tms, bad = all_files(a.root)
    allt = [t for v in tms.values() for t in v]
    if len(set(allt)) != len(allt):
        bad.append('duplicate machines')
    if bad:
        for b in bad[:100]:
            print('PROBLEM', b)
        sys.exit('gen_accel.py: invalid certificates, nothing written')
    p = os.path.join(a.root, MANIFEST)
    with open(p + '.tmp', 'w') as f:
        f.write('# machines %d sha256 %s\n' % (len(allt), gen_bouncers.set_hash(allt)))
        for k, (n, h) in kind_sets(tms).items():
            f.write('# kind %s machines %d sha256 %s\n' % (k, n, h))
        f.write(MHEADER)
        for r in rows:
            f.write('%s\t%d\t%d\t%s\n' % r)
    os.replace(p + '.tmp', p)
    print('gen_accel: manifest with %d files, %d machines, %.0f reference core-hours'
          % (len(rows), len(allt), sum(r[2] for r in rows) / 3.6e6), file=sys.stderr)


def cmd_certs(a):
    by, seen = {}, set()
    for ln, l in enumerate(open(a.list, encoding='ascii'), 1):
        c = parse(l.rstrip('\n'))
        if not c or c[0] in seen:
            sys.exit('gen_accel.py: %s:%d: malformed line or duplicate machine' % (a.list, ln))
        seen.add(c[0]); by.setdefault(c[1], []).append(c)
    d = os.path.join(a.root, DIRNAME)
    os.makedirs(d, exist_ok=True)
    old = set(shards(a.root))
    for k, v in sorted(by.items()):
        v.sort()
        for j in range(0, len(v), PER_SHARD):
            sh = '%s%03d' % (k.lower(), (a.first or 0) + j // PER_SHARD)
            buf = io.BytesIO()
            with gzip.GzipFile(filename='', mode='wb', fileobj=buf, compresslevel=9, mtime=0) as g:
                g.write(''.join(' '.join(c) + '\n' for c in v[j:j + PER_SHARD]).encode('ascii'))
            with open(os.path.join(d, sh + '.certs.gz'), 'wb') as f:
                f.write(buf.getvalue())
            old.discard(sh)
        print('gen_accel: %d certificates of kind %s' % (len(v), k), file=sys.stderr)
    if old and a.first is None:
        sys.exit('gen_accel.py: remove the old shards %s' % ' '.join(sorted(old)))


def cmd_locate(a):
    for shard in shards(a.root):
        certs = read_shard(a.root, shard, [])
        if any(c[0] == a.tm for c in certs):
            for fid, g in plan_shard(shard, certs):
                for i, c in enumerate(g, 1):
                    if c[0] == a.tm:
                        print('accel/%s\t%s_%d' % (fid, KINDS[c[1]][0], i)); return 0
    print('not found', file=sys.stderr)
    return 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(HERE, '..'))
    sp = ap.add_subparsers(dest='cmd', required=True)
    p = sp.add_parser('render'); p.add_argument('--out'); p.add_argument('files', nargs='*')
    sp.add_parser('check')
    sp.add_parser('manifest')
    p = sp.add_parser('certs'); p.add_argument('list'); p.add_argument('--first', type=int)
    p = sp.add_parser('locate'); p.add_argument('tm')
    a = ap.parse_args()
    a.root = os.path.abspath(a.root)
    if a.cmd == 'render':
        a.out = os.path.abspath(a.out or os.path.join(a.root, '_build', 'accel'))
    sys.exit({'render': cmd_render, 'check': cmd_check, 'manifest': cmd_manifest, 'certs': cmd_certs,
              'locate': cmd_locate}[a.cmd](a) or 0)


if __name__ == '__main__':
    main()
