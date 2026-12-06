#!/usr/bin/env python3
"""make_halters_sweep.py: build halters/halters_sweep.tsv from the halting sweep (maintainers only).

usage: scripts/make_halters_sweep.py --results R [R ...] --naive N [N ...] --input HOLDOUTS [HOLDOUTS ...]
                                     [--limit 1e10] [--hcanon BIN] [--out halters/halters_sweep.tsv]
                                     [--summary SUMMARY.json] [--excluded EXCLUDED.tsv] [--partial] [--root R]

The sweep ran tools/haltsim.c (macro mode) on every machine of the sweep input for at most LIMIT steps.

--results  result rows of the sweep (files, or directories searched recursively for *.tsv):
           tm <tab> status <tab> steps <tab> seconds <tab> reason, one row per input machine, with
           status HALT | NOHALT_AT_LIMIT | ERROR (haltsim output format). A file name that occurs twice (a chunk
           collected twice) must have identical content and is counted once.
--naive    rows of the independent re-run of the HALT rows with haltsim --naive (same format, files or directories)
--input    the sweep input list (one TM per line, first column; plain or .gz; several files are concatenated)
--hcanon   tools/hcanon.c binary; built with gcc into a temporary directory if omitted

A HALT row is written to the table only if
  - its machine is in the sweep input, 1 <= steps <= LIMIT and the reason is 'halt';
  - the naive re-run of the machine reports HALT at exactly the same step count;
  - hcanon (a third simulator; run until every state has been entered, or until the machine halts) gives the
    canonical form canon == tm (the holdout list is in this form), and if it halts first, at the same step;
  - the machine is not already listed in another halters/*.tsv (a listed machine must have the same step count
    there; it is counted as 'already listed' and not repeated).
For the rows with steps <= 2^30 hcanon is also run to the halt (span and steps in the summary).
Every other HALT row is reported (and written to --excluded). Without --partial the script also requires that the
result rows cover the input exactly (same count, same multiset of machines by a 64-bit hash sum) and that every
HALT row has a naive row; with --partial (sweep or re-run still running) these are only reported.
Exit status: 0 if the table was written and no row was excluded for a mismatch, 1 otherwise.
The --summary JSON holds the numbers used in the documentation (dev/haltsweep/fill_sweep_docs.py).
"""
import argparse, collections, glob, gzip, hashlib, json, os, subprocess, sys, tempfile

COLS = ['tm', 'steps', 'canon', 'claimed_steps', 'step_check']
BINS = [(0, 2 ** 30), (2 ** 30, 2 * 10 ** 9), (2 * 10 ** 9, 4 * 10 ** 9), (4 * 10 ** 9, 8 * 10 ** 9),
        (8 * 10 ** 9, 10 ** 10)]


def files_of(args):
    out = []
    for p in args:
        if os.path.isdir(p):
            out += sorted(glob.glob(os.path.join(p, '**', '*.tsv'), recursive=True))
        elif os.path.isfile(p):
            out.append(p)
        else:
            sys.exit('make_halters_sweep.py: no such file or directory: %s' % p)
    return out


def unique_files(paths, what):
    """Drop a second copy of a file name if its content is identical; fail if it differs."""
    seen, out, dup = {}, [], 0
    for p in paths:
        h = hashlib.sha256(open(p, 'rb').read()).hexdigest()
        b = os.path.basename(p)
        if b in seen:
            if seen[b] != h:
                sys.exit('make_halters_sweep.py: two different %s files named %s' % (what, b))
            dup += 1
            continue
        seen[b] = h
        out.append(p)
    return out, dup


def h64(tm):
    return int.from_bytes(hashlib.blake2b(tm.encode(), digest_size=8).digest(), 'little')


def read_rows(paths, keep):
    """Stream haltsim rows; return (count, hash sum, status/reason counter, seconds, {tm: row} for keep(row))."""
    n, hs, cnt, sec, sel = 0, 0, collections.Counter(), 0.0, {}
    for p in paths:
        for l in open(p):
            x = l.rstrip('\n').split('\t')
            if len(x) < 5:
                sys.exit('make_halters_sweep.py: %s: malformed row %r' % (p, l[:200]))
            n += 1
            hs = (hs + h64(x[0])) & (2 ** 64 - 1)
            cnt[(x[1], x[4])] += 1
            sec += float(x[3])
            if keep(x):
                if x[0] in sel and sel[x[0]] != x:
                    sys.exit('make_halters_sweep.py: two different rows for %s' % x[0])
                sel[x[0]] = x
    return n, hs, cnt, sec, sel


def hcanon_rows(binary, tms, cap, early=True):
    p = subprocess.run([binary, str(cap)] + (['1'] if early else []), input=''.join(t + '\n' for t in tms), capture_output=True,
                       text=True, check=True)
    res = {}
    for l in p.stdout.splitlines():
        x = l.split('\t')
        res[x[0]] = x
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
    ap.add_argument('--results', required=True, nargs='+'); ap.add_argument('--naive', required=True, nargs='+')
    ap.add_argument('--input', required=True, nargs='+'); ap.add_argument('--limit', default='1e10')
    ap.add_argument('--hcanon'); ap.add_argument('--out'); ap.add_argument('--summary'); ap.add_argument('--excluded')
    ap.add_argument('--partial', action='store_true')
    a = ap.parse_args()
    root = os.path.abspath(a.root)
    out = a.out or os.path.join(root, 'halters', 'halters_sweep.tsv')
    limit = int(float(a.limit)) if 'e' in a.limit.lower() else int(a.limit)
    problems, excluded = [], []

    # 1. sweep result rows
    rfiles, rdup = unique_files(files_of(a.results), 'result')
    n_res, hs_res, cnt, seconds, sel = read_rows(rfiles, lambda x: x[1] in ('HALT', 'ERROR'))
    bad = [s for s, _ in cnt if s not in ('HALT', 'NOHALT_AT_LIMIT', 'ERROR')]
    if bad:
        sys.exit('make_halters_sweep.py: unknown status %r in the result rows' % bad[0])
    halt = {tm: x for tm, x in sel.items() if x[1] == 'HALT'}
    errors = {tm: x for tm, x in sel.items() if x[1] == 'ERROR'}
    # 2. input coverage
    n_in, hs_in, want = 0, 0, set(halt) | set(errors)
    for p in a.input:
        op = gzip.open if p.endswith('.gz') else open
        with op(p, 'rt') as f:
            for l in f:
                if not l.strip():
                    continue
                tm = l.split()[0]
                n_in += 1
                hs_in = (hs_in + h64(tm)) & (2 ** 64 - 1)
                want.discard(tm)
    covered = n_res == n_in and hs_res == hs_in
    if not covered:
        msg = 'result rows do not cover the input exactly: %d rows, %d input machines%s' % (
            n_res, n_in, '' if n_res != n_in else ' (same count, different machines)')
        (print('note: ' + msg, file=sys.stderr) if a.partial else problems.append(msg))
    for tm in sorted(want):
        excluded.append((tm, halt.get(tm, errors.get(tm))[2], 'not in the sweep input'))
    # 3. naive re-run
    nfiles, ndup = unique_files(files_of(a.naive), 'naive')
    _, _, ncnt, nsec, naive = read_rows(nfiles, lambda x: True)
    extra_naive = len(set(naive) - set(halt))
    ok, unverified = {}, []
    for tm, x in sorted(halt.items()):
        if tm in want:
            continue
        s = int(x[2])
        if x[4] != 'halt' or not 1 <= s <= limit:
            excluded.append((tm, x[2], 'bad HALT row (reason %s)' % x[4])); continue
        if tm not in naive:
            unverified.append(tm); continue
        y = naive[tm]
        if y[1] != 'HALT' or int(y[2]) != s:
            excluded.append((tm, x[2], 'naive re-run: %s %s' % (y[1], y[2]))); continue
        ok[tm] = s
    if unverified:
        msg = '%d HALT rows have no naive re-run row yet' % len(unverified)
        (print('note: ' + msg, file=sys.stderr) if a.partial else problems.append(msg))
    # 4. canonical form (hcanon, third simulator)
    tmp = None
    binary = a.hcanon
    if not binary:
        tmp = tempfile.mkdtemp(prefix='hcanon.')
        binary = os.path.join(tmp, 'hcanon')
        subprocess.run(['gcc', '-O2', '-o', binary, os.path.join(root, 'tools', 'hcanon.c')], check=True)
    hc = hcanon_rows(binary, sorted(ok), limit + 1)
    # machines halting within 2^30 steps (the main scan's step limit): full hcanon run for their span
    low = hcanon_rows(binary, sorted(t for t, s in ok.items() if s <= 2 ** 30), 2 ** 30 + 1, early=False)
    if tmp:
        os.remove(binary); os.rmdir(tmp)
    for tm in sorted(ok):
        y = hc.get(tm)
        if y is None or y[1] not in ('EARLY', 'HALT') or y[7] != tm or (y[1] == 'HALT' and int(y[2]) != ok[tm]):
            excluded.append((tm, ok[tm], 'hcanon: %s' % ('\t'.join(y[1:3] + y[7:8]) if y else 'no row')))
            del ok[tm]
    # 5. overlap with the other halters tables
    listed, prev = {}, {}
    for f in sorted(glob.glob(os.path.join(root, 'halters', '*.tsv'))):
        if os.path.abspath(f) == os.path.abspath(out):
            continue
        rows = [l.rstrip('\n').split('\t') for l in open(f)]
        col = {c: i for i, c in enumerate(rows[0])}
        for r in rows[1:]:
            for key in (r[col['tm']], r[col['canon']]):
                prev.setdefault(key, (os.path.basename(f), int(r[col['steps']])))
    for tm in sorted(ok):
        if tm in prev:
            f, s = prev[tm]
            if s != ok[tm]:
                excluded.append((tm, ok[tm], 'listed in %s with steps %d' % (f, s)))
            else:
                listed[tm] = f
            del ok[tm]
    # 6. write
    rows = sorted(ok.items(), key=lambda kv: (kv[1], kv[0]))
    with open(out + '.new', 'w') as f:
        f.write('\t'.join(COLS) + '\n')
        for tm, s in rows:
            f.write('%s\t%d\t%s\t%d\tok\n' % (tm, s, hc[tm][7], int(halt[tm][2])))
    os.replace(out + '.new', out)
    if a.excluded:
        with open(a.excluded, 'w') as f:
            for e in excluded:
                f.write('%s\t%s\t%s\n' % e)
    st = collections.Counter()
    for (s, r), c in cnt.items():
        st[s + ':' + r] += c
    bins = [sum(1 for _, s in rows if lo < s <= hi) for lo, hi in BINS]
    summ = {
        'input_machines': n_in, 'result_rows': n_res, 'covered': covered, 'duplicate_result_files': rdup,
        'status_reason': dict(sorted(st.items())), 'core_hours': round(seconds / 3600, 1),
        'sweep_halt_rows': len(halt), 'naive_rows': len(naive), 'naive_rows_not_halt_rows': extra_naive,
        'naive_core_hours': round(nsec / 3600, 1), 'unverified': len(unverified), 'excluded': len(excluded),
        'already_listed': dict(collections.Counter(listed.values())), 'table_rows': len(rows),
        'below_2p30': bins[0],
        'below_2p30_min_span': min((int(low[t][5]) for t, _ in rows if t in low and low[t][1] == 'HALT'), default=None),
        'below_2p30_steps_differ': sum(1 for t, s in rows if t in low and (low[t][1] != 'HALT' or int(low[t][2]) != s)),
        'min_steps': rows[0][1] if rows else None, 'max_steps': rows[-1][1] if rows else None,
        'bins': bins, 'limit': limit, 'error_rows': len(errors),
    }
    if summ['below_2p30_steps_differ']:
        problems.append('%d rows with steps <= 2^30: the full hcanon run differs' % summ['below_2p30_steps_differ'])
    if a.summary:
        with open(a.summary, 'w') as f:
            json.dump(summ, f, indent=1)
    print(json.dumps(summ, indent=1))
    for e in excluded[:20]:
        print('excluded: %s\t%s\t%s' % e, file=sys.stderr)
    for p in problems:
        print('PROBLEM: ' + p, file=sys.stderr)
    print('%s: %d rows' % (os.path.relpath(out, root), len(rows)), file=sys.stderr)
    return 1 if excluded or problems else 0


if __name__ == '__main__':
    sys.exit(main())
