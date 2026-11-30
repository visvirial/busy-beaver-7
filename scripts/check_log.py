#!/usr/bin/env python3
"""check_log.py SOURCE.v LOG: check one compiled proof file and its coqc output.

Source checks
  - no Admitted / admit / Axiom / Parameter / Hypothesis / Variable / Conjecture / ... anywhere
  - every Lemma has the claim form  Lemma NAME: ~halts (TM_from_str "<7-state TM>") c0.
    and is closed by 'Time Qed.' and followed by 'Print Assumptions NAME.'
Log checks (coqc stdout+stderr, last line 'EXIT <code>' appended by build.sh)
  - EXIT 0, no 'Error' line
  - one 'Finished transaction ... (successful)' per Time Qed
  - one assumptions block ('Axioms:' or 'Closed under the global context') per Print Assumptions command,
    every listed axiom in the allowlist: PrimInt63.*, Uint63.eqb_refl, Uint63.eqb_correct
Prints 'lemmas N' and exits 0 if everything passes; otherwise prints the problems and exits 1."""
import re, sys

ALLOWED = re.compile(r'^(PrimInt63\.[A-Za-z0-9_]+|Uint63\.eqb_refl|Uint63\.eqb_correct)$')
FORBID = re.compile(r'\b(Admitted|admit|Axiom|Axioms|Parameter|Parameters|Hypothesis|Hypotheses|Variable|Variables|'
                    r'Conjecture|Context|Declare\s+ML|Unset\s+Guard|Unset\s+Positivity|Unset\s+Universe|Extract|'
                    r'Fail)\b')
TM = r'(?:[01][LR][A-G]|---){2}(?:_(?:[01][LR][A-G]|---){2}){6}'
LEMMA = re.compile(r'^Lemma (\w+): ~halts \(TM_from_str "(' + TM + r')"\) c0\.$')


def main():
    src_path, log_path = sys.argv[1], sys.argv[2]
    src = open(src_path).read()
    log = open(log_path).read()
    bad = []

    if FORBID.search(src.replace('Print Assumptions', '')):
        bad.append('forbidden token in source: %r' % FORBID.search(src.replace('Print Assumptions', '')).group(0))
    lines = src.split('\n')
    names = []
    for i, L in enumerate(lines):
        if L.startswith('Lemma') or L.startswith('Theorem') or L.startswith('Remark') or L.startswith('Fact') \
                or L.startswith('Corollary') or L.startswith('Proposition') or L.startswith('Example'):
            m = LEMMA.match(L)
            if not m:
                bad.append('line %d: statement not of the form Lemma X: ~halts (TM_from_str "...") c0.' % (i + 1))
                continue
            names.append(m.group(1))
            nxt = lines[i + 1] if i + 1 < len(lines) else ''
            pa = lines[i + 2] if i + 2 < len(lines) else ''
            if not (nxt.startswith('Proof.') and nxt.rstrip().endswith('Time Qed.')):
                bad.append('line %d: proof of %s is not a one-line Proof. ... Time Qed.' % (i + 2, m.group(1)))
            if pa.strip() != 'Print Assumptions %s.' % m.group(1):
                bad.append('line %d: missing Print Assumptions %s.' % (i + 3, m.group(1)))
    if len(set(names)) != len(names):
        bad.append('duplicate lemma names')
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
            if not ALLOWED.match(a):
                bad.append('axiom outside the allowlist: %s' % a)

    if bad:
        for b in sorted(set(bad)):
            print('PROBLEM', src_path, b)
        sys.exit(1)
    print('lemmas %d' % len(names))


if __name__ == '__main__':
    main()
