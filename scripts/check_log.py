#!/usr/bin/env python3
"""check_log.py SOURCE.v LOG: check one compiled proof file and its coqc output.

Source checks
  - no Admitted / admit / Axiom / Parameter / Hypothesis / Variable / Conjecture / ... anywhere
  - every line is one of: the leading comment, the imports (NArith, List, BusyCoq's Individual72 / TC72 / BPTC),
    a claim  Lemma NAME: ~halts (TM_from_str "<7-state TM>") c0.  followed by exactly one proof line of the forms
    rendered by scripts/gen_bitpack.py (bp_TC2_spec, bp_CY2_spec, or busycoq's decide_TC_spec) ending in
    'Time Qed.' and by 'Print Assumptions NAME.', and the final  Definition ALL := (...). Print Assumptions ALL.
    (so a proof file cannot redefine halts, c0, TM_from_str or anything else)
Log checks (coqc stdout+stderr, last line 'EXIT <code>' appended by build.sh)
  - EXIT 0, no 'Error' line
  - one 'Finished transaction ... (successful)' per Time Qed
  - one assumptions block ('Axioms:' or 'Closed under the global context') per Print Assumptions command,
    every listed axiom in the allowlist: PrimInt63.* (the bitpack checker uses int, add, sub, mul, lsr, land, eqb,
    ltb), Uint63.eqb_refl, Uint63.eqb_correct
Bouncer proof files (rendered by scripts/gen_bouncers.py; recognized by the import of BouncersT72I) have their own
grammar: the leading comment, exactly the three import lines of gen_bouncers.py, then for i = 1, 2, ... the four lines
    Definition sp_<i> : list (N * N) := [(a, b); ...]%N.
    Definition sh_<i> : list (N * N) := [(a, b); ...]%N.
    Lemma nh_<i>: ~halts (TM_from_str "<7-state TM>") c0.
    Proof. apply (verify_bouncer_t72i_correct _ <L|R> <n0>%N <n1>%N sp_<i> sh_<i>). vm_cast_no_check (eq_refl true). Time Qed.
(a list may be empty: []%N) and finally  Definition ALL := (nh_1, ..., nh_k). Print Assumptions ALL.  Their log
must contain exactly one assumptions block, 'Closed under the global context' (no axiom at all is allowed for the bouncer checker).
Prints 'lemmas N' and exits 0 if everything passes; otherwise prints the problems and exits 1."""
import os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gen_bitpack import PROOF_RE  # noqa: E402

ALLOWED = re.compile(r'^(PrimInt63\.[A-Za-z0-9_]+|Uint63\.eqb_refl|Uint63\.eqb_correct)$')
FORBID = re.compile(r'\b(Admitted|admit|Axiom|Axioms|Parameter|Parameters|Hypothesis|Hypotheses|Variable|Variables|'
                    r'Conjecture|Context|Declare\s+ML|Unset\s+Guard|Unset\s+Positivity|Unset\s+Universe|Extract|'
                    r'Fail)\b')
TM = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
LEMMA = re.compile(r'^Lemma (\w+): ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')
IMPORTS = ('Require Import NArith.', 'Require Import List. Import ListNotations.')
FROM = re.compile(r'^From BusyCoq Require Import ((?:Individual72|TC72|BPTC)(?: (?:Individual72|TC72|BPTC))*)\.$')
ALL = re.compile(r'^Definition ALL := \((\w+(?:, \w+)*)\)\.$')
B_IMPORTS = ['From BusyCoq Require Import BouncersT72I.', 'From BusyCoq Require Import Individual72.',
             'Require Import String NArith List. Import ListNotations. Open Scope string.']
PAIRS = r'\[(?:\(\d+, \d+\)(?:; \(\d+, \d+\))*)?\]'     # may be empty: []%N
B_DEF = re.compile(r'^Definition (sp|sh)_(\d+) : list \(N \* N\) := ' + PAIRS + r'%N\.$')
B_LEMMA = re.compile(r'^Lemma nh_(\d+): ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')
B_PROOF = re.compile(r'^Proof\. apply \(verify_bouncer_t72i_correct _ [LR] \d+%N \d+%N sp_(\d+) sh_(\d+)\)\. '
                     r'vm_cast_no_check \(eq_refl true\)\. Time Qed\.$')


def leading_comment(lines, bad):
    """index of the first line after the leading comment block (0 if there is none)"""
    i = 0
    if lines and lines[0].startswith('(*'):
        while i < len(lines) and not lines[i].rstrip().endswith('*)'):
            i += 1
        i += 1
        head = '\n'.join(lines[:i])
        if head.count('(*') != 1 or head.count('*)') != 1:
            bad.append('the leading comment must be a single comment block')
    return i


def bouncer_source(lines, bad):
    """grammar of a gen_bouncers.py file; returns the lemma names"""
    i = leading_comment(lines, bad)
    if lines[i:i + 3] != B_IMPORTS:
        bad.append('line %d: the imports are not those of scripts/gen_bouncers.py' % (i + 1))
        return []
    i += 3
    names = []
    while i + 3 < len(lines) and lines[i].startswith('Definition sp_'):
        k = len(names) + 1
        d1, d2, lm, pf = (B_DEF.match(lines[i]), B_DEF.match(lines[i + 1]), B_LEMMA.match(lines[i + 2]),
                          B_PROOF.match(lines[i + 3]))
        if not (d1 and d2 and lm and pf) or (d1.group(1), d2.group(1)) != ('sp', 'sh') or \
                {d1.group(2), d2.group(2), lm.group(1), pf.group(1), pf.group(2)} != {str(k)}:
            bad.append('line %d: lemma %d is not of the generated four-line form' % (i + 1, k))
            return names
        names.append('nh_%d' % k)
        i += 4
    if not names:
        bad.append('no lemma')
    if lines[i:] != ['Definition ALL := (%s).' % ', '.join(names), 'Print Assumptions ALL.', '']:
        bad.append('line %d: the file does not end with Definition ALL := (nh_1, ...). Print Assumptions ALL.' % (i + 1))
    return names


def main():
    src_path, log_path = sys.argv[1], sys.argv[2]
    src = open(src_path).read()
    log = open(log_path).read()
    bad = []

    if FORBID.search(src.replace('Print Assumptions', '')):
        bad.append('forbidden token in source: %r' % FORBID.search(src.replace('Print Assumptions', '')).group(0))
    lines = src.split('\n')
    bouncer = 'From BusyCoq Require Import BouncersT72I.' in lines
    names = []
    for i, L in enumerate([] if bouncer else lines):
        if L.startswith('Lemma') or L.startswith('Theorem') or L.startswith('Remark') or L.startswith('Fact') \
                or L.startswith('Corollary') or L.startswith('Proposition') or L.startswith('Example'):
            m = LEMMA.match(L)
            if not m:
                bad.append('line %d: statement not of the form Lemma X: ~halts (TM_from_str "...") c0.' % (i + 1))
                continue
            names.append(m.group(1))
            nxt = lines[i + 1] if i + 1 < len(lines) else ''
            pa = lines[i + 2] if i + 2 < len(lines) else ''
            if not PROOF_RE.match(nxt):
                bad.append('line %d: proof of %s is not one of the generated proof lines' % (i + 2, m.group(1)))
            if pa.strip() != 'Print Assumptions %s.' % m.group(1):
                bad.append('line %d: missing Print Assumptions %s.' % (i + 3, m.group(1)))
    if len(set(names)) != len(names):
        bad.append('duplicate lemma names')
    # line grammar: nothing but the leading comment, imports, lemma triples and the final ALL
    i = leading_comment(lines, bad)
    if bouncer:
        names = bouncer_source(lines, bad)
        i = len(lines)
    expect_lemma_part = 0
    for j in range(i, len(lines)):
        L = lines[j]
        if expect_lemma_part:
            expect_lemma_part -= 1; continue
        if LEMMA.match(L):
            expect_lemma_part = 2; continue
        if L in IMPORTS or FROM.match(L) or L == 'Print Assumptions ALL.' or (L == '' and j == len(lines) - 1):
            continue
        m2 = ALL.match(L)
        if m2 and m2.group(1).split(', ') == names:
            continue
        bad.append('line %d: unexpected line %r' % (j + 1, L[:60]))
    n_pa = len(re.findall(r'^Print Assumptions \w+\.\s*$', src, re.M))
    n_qed = src.count('Time Qed.')

    m = re.search(r'^EXIT (\d+)\s*$', log, re.M)
    if not m or m.group(1) != '0':
        bad.append('coqc exit status %s' % (m.group(1) if m else 'missing'))
    if re.search(r'^Error', log, re.M):
        bad.append('Error in log')
    n_ok = len(re.findall(r'^Finished transaction in .*\(successful\)\s*$', log, re.M))
    if n_ok != n_qed:
        bad.append('%d successful Time Qed in log, %d in source' % (n_ok, n_qed))

    blocks = []
    ll = log.split('\n'); i = 0
    while i < len(ll):
        L = ll[i]
        if L.startswith('Closed under the global context'):
            blocks.append([]); i += 1; continue
        if L.startswith('Axioms:'):
            axs = []; i += 1
            while i < len(ll) and ll[i] and not ll[i].startswith(('Finished', 'File', 'Axioms', 'Closed', 'Error',
                                                                     'EXIT', 'Warning')):
                if not ll[i].startswith(' '):
                    axs.append(ll[i].split(' :')[0].strip())
                i += 1
            blocks.append(axs); continue
        i += 1
    if len(blocks) != n_pa:
        bad.append('%d assumption blocks in log, %d Print Assumptions in source' % (len(blocks), n_pa))
    for b in blocks:
        for a in b:
            if bouncer:
                bad.append('axiom in a bouncer file (none is allowed): %s' % a)
            elif not ALLOWED.match(a):
                bad.append('axiom outside the allowlist: %s' % a)
    if bouncer and n_pa != 1:
        bad.append('%d Print Assumptions in a bouncer file, expected 1' % n_pa)

    if bad:
        for b in sorted(set(bad)):
            print('PROBLEM', src_path, b)
        sys.exit(1)
    print('lemmas %d' % len(names))


if __name__ == '__main__':
    main()
