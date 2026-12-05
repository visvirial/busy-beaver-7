#!/usr/bin/env python3
# analyze.py REPO RSS.tsv SUMMARY.tsv LOGDIR SHARD...: per-file wall vs estimate, per-lemma cost, TM set, assumptions
import sys, os, re, glob, collections
R, RSS, SUM, LOGS = sys.argv[1:5]; shards = sys.argv[5:]
sys.path.insert(0, R + '/scripts'); import gen_bitpack as g
bad = []; files, certs, ests = g.plan(R, bad)
wall = {}
for l in open(RSS):
    e, m, p = l.rstrip('\n').split('\t'); rel = '/'.join(p.split('/')[-2:])[:-2]; wall[rel] = (float(e), int(m))
summ = {l.split('\t')[0]: l.rstrip('\n').split('\t') for l in open(SUM)}
tot_w = tot_e = nl = nf = 0; maxrss = 0; axs = collections.Counter(); qed = 0.0
tms_lemma = set(); tms_cert = set(); notok = []
for sh in shards:
    for l in open(f'{R}/certs/{sh}.tsv'):
        if not l.startswith('tm\t'): tms_cert.add(l.split('\t')[0])
    for rel in sorted(k for k in ests if k.startswith(sh + '/')):
        s = summ.get(rel)
        if not s or s[1] != 'OK': notok.append((rel, s)); continue
        n, e = ests[rel]; w, m = wall[rel]; tot_w += w; tot_e += e; nl += n; nf += 1; maxrss = max(maxrss, m)
        src = open(f'{R}/coq/proofs/{rel}.v').read()
        tms_lemma |= set(re.findall(r'^Lemma nh_\d+: ~halts \(TM_from_str "([^"]+)"\) c0\.$', src, re.M))
        log = open(f'{LOGS}/{rel}.log').read()
        qed += sum(float(x) for x in re.findall(r'^Finished transaction in ([0-9.]+) secs', log, re.M))
        for a in re.findall(r'^((?:PrimInt63|Uint63|[A-Za-z_.]+)\.[A-Za-z0-9_]+) :', log, re.M): axs[a] += 1
        if 'Closed under the global context' in log: axs['<closed>'] += 1
print('shards', shards, 'files OK', nf, 'lemmas', nl, 'not OK', notok[:5])
print('wall %.0f s, estimate %.0f s, ratio %.3f; Qed sum %.0f s; per lemma wall %.3f s; max RSS %d MB'
      % (tot_w, tot_e, tot_w / tot_e, qed, tot_w / nl, maxrss // 1024))
print('TM sets equal:', tms_lemma == tms_cert, len(tms_lemma), len(tms_cert))
print('assumptions:', sorted(axs))
