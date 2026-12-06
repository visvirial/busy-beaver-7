#!/usr/bin/env python3
"""fill_sweep_docs.py REPO SUMMARY.json [--date YYYY-MM-DD] [--dry-run] [--allow-incomplete]

Replace the @SWEEP_...@ placeholders of the halting-sweep documentation (README.md, halters/README.md,
docs/method.md) in the public repo working copy REPO with the numbers of SUMMARY.json, written by
scripts/make_halters_sweep.py --summary on the final data, and update the 'Last update:' line of the README STATUS
block. Refuses an incomplete summary (results not covering the input, HALT rows without a naive re-run, excluded
rows, already-listed rows, rows <= 2^30 steps with a span within the main scan's limit 2^20) unless
--allow-incomplete. Fails if a placeholder is left anywhere in the tracked text files.

Placeholders:
  @SWEEP_HALTERS@ @SWEEP_HALT_ROWS@ @SWEEP_EXCLUDED@ @SWEEP_LISTED@ @SWEEP_LIMIT_ROWS@ @SWEEP_ESCAPE@ @SWEEP_CYCLE@
  @SWEEP_ERRORS@ @SWEEP_COREH@ @SWEEP_NAIVE_COREH@ @SWEEP_MIN_STEPS@ @SWEEP_MAX_STEPS@ @SWEEP_BINS@ @SWEEP_LOW@
  @SWEEP_REMAINING@ @SWEEP_DATE@
"""
import argparse, datetime, json, os, re, subprocess, sys

ap = argparse.ArgumentParser()
ap.add_argument('repo'); ap.add_argument('summary')
ap.add_argument('--date', default=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d'))
ap.add_argument('--dry-run', action='store_true'); ap.add_argument('--allow-incomplete', action='store_true')
a = ap.parse_args()
R = os.path.abspath(a.repo)
S = json.load(open(a.summary))

INPUT = 11982511
CTL_A = 44422  # stage A of the CTL run (certs/ctl/), disjoint from the halters (scripts/check_sources.py)
why = []
if not S['covered'] or S['input_machines'] != INPUT or S['result_rows'] != INPUT:
    why.append('the result rows do not cover the %d input machines' % INPUT)
if S['unverified']:
    why.append('%d HALT rows without a naive re-run' % S['unverified'])
if S['excluded']:
    why.append('%d excluded rows' % S['excluded'])
if S['already_listed']:
    why.append('already listed: %r' % S['already_listed'])
if S['below_2p30'] and not (S['below_2p30_min_span'] or 0) > 2 ** 20:
    why.append('a machine halting within 2^30 steps has span %s <= 2^20' % S['below_2p30_min_span'])
if S['below_2p30_steps_differ']:
    why.append('full hcanon run differs for %d rows' % S['below_2p30_steps_differ'])
n_table = sum(1 for _ in open(os.path.join(R, 'halters', 'halters_sweep.tsv'))) - 1
if n_table != S['table_rows']:
    why.append('halters/halters_sweep.tsv has %d rows, the summary %d' % (n_table, S['table_rows']))
for w in why:
    print('fill: ' + w)
if why and not a.allow_incomplete:
    sys.exit('fill: incomplete summary, nothing written')

st = S['status_reason']
c = lambda n: '{:,}'.format(n)
e = lambda n: '%.3e' % n
val = {
    'SWEEP_HALTERS': c(S['table_rows']), 'SWEEP_HALT_ROWS': c(S['sweep_halt_rows']), 'SWEEP_EXCLUDED': c(S['excluded']),
    'SWEEP_LISTED': c(sum(S['already_listed'].values())),
    'SWEEP_LIMIT_ROWS': c(st.get('NOHALT_AT_LIMIT:limit', 0)), 'SWEEP_ESCAPE': c(st.get('NOHALT_AT_LIMIT:escape', 0)),
    'SWEEP_CYCLE': c(st.get('NOHALT_AT_LIMIT:cycle', 0)), 'SWEEP_ERRORS': c(S['error_rows']),
    'SWEEP_COREH': c(int(round(S['core_hours'], -1))), 'SWEEP_NAIVE_COREH': c(int(round(S['naive_core_hours']))),
    'SWEEP_MIN_STEPS': e(S['min_steps']), 'SWEEP_MAX_STEPS': e(S['max_steps']),
    'SWEEP_BINS': ', '.join(c(b) for b in S['bins']), 'SWEEP_LOW': c(S['below_2p30']),
    'SWEEP_REMAINING': c(INPUT - CTL_A - S['table_rows']), 'SWEEP_DATE': a.date,
}
assert sum(S['bins']) == S['table_rows'], (S['bins'], S['table_rows'])
for k, v in val.items():
    print('%-18s %s' % (k, v))

files = subprocess.run(['git', '-C', R, 'ls-files'], capture_output=True, text=True, check=True).stdout.split('\n')
files = [f for f in files if f and not f.startswith('certs/') and not f.startswith('busycoq')]
left = {}
for f in files:
    p = os.path.join(R, f)
    try:
        s = open(p, encoding='utf-8').read()
    except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
        continue
    t = re.sub(r'@(SWEEP_[A-Z0-9_]+)@', lambda m: val.get(m.group(1), m.group(0)), s)
    if f == 'README.md':
        t = re.sub(r'^Last update: \d{4}-\d{2}-\d{2} UTC$', 'Last update: %s UTC' % a.date, t, flags=re.M)
    for m in re.findall(r'@SWEEP_[A-Z0-9_]+@', t):
        if f != 'dev/haltsweep/fill_sweep_docs.py':
            left.setdefault(m, []).append(f)
    if t != s and not a.dry_run and f != 'dev/haltsweep/fill_sweep_docs.py':
        open(p, 'w', encoding='utf-8').write(t)
        print('fill: updated', f)
if left:
    for k, v in left.items():
        print('fill: placeholder %s still in %s' % (k, ' '.join(sorted(set(v)))))
    sys.exit(1)
print('fill: no placeholder left')
