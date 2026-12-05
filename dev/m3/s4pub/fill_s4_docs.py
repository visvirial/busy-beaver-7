#!/usr/bin/env python3
"""fill_s4_docs.py REPO [--local-check TEXT] [--status-check TEXT] [--method-check TEXT] [--date YYYY-MM-DD] [--dry-run]

Replace the @...@ placeholders of the stage-2 (S4) documentation in the public repo working copy REPO with numbers
computed from REPO/certs/bouncers (the manifest files.tsv and the certificate files), and update the
'Last update:' line of the README STATUS block. Run it AFTER make_bouncer_certs.py --mode s4 and
gen_bouncers.py manifest. Fails if a placeholder is left anywhere in the tracked text files.

Placeholders:
  @S4_DECIDED@ @S4_FILES@ @S4_SHARDS@ @BOUNCERS_TOTAL@ @BOUNCER_FILES@ @LEMMAS_TOTAL@ @BOUNCERS_GZ_MB@
  @S4_EST_COREH@ @COREH_TOTAL@ @S4_RENDER_GB@     (computed)
  @S4_LOCAL_CHECK@  (README, end of the stage-2 cost paragraph)  -- --local-check TEXT
  @S4_STATUS_CHECK@ (README STATUS block, how the stage-2 files were checked) -- --status-check TEXT
  @S4_METHOD_CHECK@ (docs/method.md, end of the 'Proof files' bullet) -- --method-check TEXT
"""
import argparse, datetime, glob, os, re, subprocess, sys

ap = argparse.ArgumentParser()
ap.add_argument('repo')
ap.add_argument('--local-check', default=None)
ap.add_argument('--method-check', default=None)
ap.add_argument('--status-check', default=None)
ap.add_argument('--date', default=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d'))
ap.add_argument('--dry-run', action='store_true')
a = ap.parse_args()
R = os.path.abspath(a.repo)
sys.path.insert(0, os.path.join(R, 'scripts'))
import gen_bouncers  # noqa: E402

TC_CYCLER = 233138          # bitpack lemmas (unchanged)
BITPACK_COREH = 148         # README: bitpack files, reference core-hours

man, n_all, _ = gen_bouncers.read_manifest(R)
st = gen_bouncers.read_stages(R)
if 2 not in st or 1 not in st:
    sys.exit('fill: the manifest has no stage lines (run make_bouncer_certs.py --mode s4 and gen_bouncers.py manifest)')
n1, n2 = st[1][0], st[2][0]
assert n1 == 351200 and n1 + n2 == n_all, (n1, n2, n_all)
s2_rows = {f: v for f, v in man.items() if gen_bouncers.stage(f.split('/')[0]) == 2}
s1_rows = {f: v for f, v in man.items() if gen_bouncers.stage(f.split('/')[0]) == 1}
assert len(s1_rows) == 13279, len(s1_rows)
s2_shards = [s for s in gen_bouncers.shards(R) if gen_bouncers.stage(s) == 2]
gz = sum(os.path.getsize(p) for p in glob.glob(os.path.join(R, 'certs', 'bouncers', '*.certs.gz')))
s1_coreh = sum(v[1] for v in s1_rows.values()) / 3.6e6
s2_coreh = sum(v[1] for v in s2_rows.values()) / 3.6e6
render_bytes = 0
for s in s2_shards:
    bad = []
    certs = gen_bouncers.read_shard(R, s, bad)
    assert not bad, bad[:1]
    for fid, g in gen_bouncers.plan_shard(s, certs):
        render_bytes += len(gen_bouncers.render(gen_bouncers.source(s), g))

c = lambda n: '{:,}'.format(n)
val = {
    'S4_DECIDED': c(n2), 'S4_FILES': c(len(s2_rows)), 'S4_SHARDS': c(len(s2_shards)),
    'BOUNCERS_TOTAL': c(n_all), 'BOUNCER_FILES': c(len(man)), 'LEMMAS_TOTAL': c(TC_CYCLER + n_all),
    'BOUNCERS_GZ_MB': str(round(gz / 1e6)), 'S4_EST_COREH': c(round(s2_coreh)),
    'COREH_TOTAL': c(int(round(BITPACK_COREH + s1_coreh + s2_coreh, -1))), 'S4_RENDER_GB': '%.1f' % (render_bytes / 1e9),
}
if a.local_check is not None:
    val['S4_LOCAL_CHECK'] = a.local_check
if a.status_check is not None:
    val['S4_STATUS_CHECK'] = a.status_check
if a.method_check is not None:
    val['S4_METHOD_CHECK'] = a.method_check
for k, v in val.items():
    print('%-16s %s' % (k, v[:100]))

files = subprocess.run(['git', '-C', R, 'ls-files'], capture_output=True, text=True, check=True).stdout.split('\n')
files = [f for f in files if f and not f.startswith('certs/bouncers/') and not f.startswith('busycoq')]
left = {}
for f in files:
    p = os.path.join(R, f)
    try:
        s = open(p, encoding='utf-8').read()
    except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
        continue
    t = re.sub(r'@([A-Z0-9_]+)@', lambda m: val.get(m.group(1), m.group(0)), s)
    if f == 'README.md':
        t = re.sub(r'^Last update: \d{4}-\d{2}-\d{2} UTC$', 'Last update: %s UTC' % a.date, t, flags=re.M)
    for m in re.findall(r'@[A-Z0-9_]+@', t):
        left.setdefault(m, []).append(f)
    if t != s and not a.dry_run:
        open(p, 'w', encoding='utf-8').write(t)
        print('fill: updated', f)
if left:
    for k, v in left.items():
        print('fill: placeholder %s still in %s' % (k, ' '.join(sorted(set(v)))))
    sys.exit(1)
print('fill: no placeholder left')
