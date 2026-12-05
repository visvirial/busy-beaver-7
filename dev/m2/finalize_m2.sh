#!/bin/bash
# finalize_m2.sh: after the M2 scan is completely done (host_a $B/ALL_DONE), collect the final numbers and prepare
# (but do not publish) the write-ups.
#   1. final counts from ALL_DONE (total, TC, CYCLER, HALT, UNKNOWN, OUT; cert_bad / halt_mismatch must be 0)
#   2. final halter table: halters/rerun_halters.sh on final_detect (exact re-simulation + public lists + wiki)
#   3. if every step_check is ok: copy the table to pubrepo/halters/halters.tsv and update the first paragraph of
#      pubrepo/halters/README.md (both are published by the next pubsync run, as planned in that README)
#   4. final/FINAL.md (summary), final/discord_post.md (English draft, NOT posted),
#      final/readme_m2_section.md (proposed README section, NOT applied)
# usage (host_c): bash tools_bb7/m2/finalize_m2.sh        (re-runnable; step 2 is skipped if final/halters_run/halters.tsv exists)
set -euo pipefail; export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd); B=$SCRATCH/bb7m2; F=$HERE/final; PUB=$HERE/../pubrepo
mkdir -p "$F"
ssh -n host_a "cat $B/ALL_DONE" > "$F/ALL_DONE.txt" || { echo "M2 not done yet (no ALL_DONE)"; exit 1; }
cat "$F/ALL_DONE.txt"
grep -q "^total 12662080 " "$F/ALL_DONE.txt" || { echo "unexpected total"; exit 1; }
grep -q "cert_bad 0 halt_mismatch 0" "$F/ALL_DONE.txt" || { echo "cert_bad / halt_mismatch not 0"; exit 1; }
if [ ! -s "$F/halters_run/halters.tsv" ]; then NJ=${NJ:-8} bash "$HERE/halters/rerun_halters.sh" "$F/halters_run"; fi
H=$F/halters_run/halters.tsv
nbad=$(awk -F'\t' 'NR>1 && $11!="ok"' "$H" | wc -l)
coq=$(timeout 300 bash "$HERE/coq/coqstatus.sh" 2>/dev/null | tail -1 || true)
echo "$coq" > "$F/coqstatus_at_finalize.txt"
if [ "$nbad" -eq 0 ]; then
  cp "$H" "$PUB/halters/halters.tsv"
  nh=$(($(wc -l < "$H") - 1))
  python3 -I - "$PUB/halters/README.md" "$nh" "$(date +%F)" <<'PY'
import sys, re
p, nh, d = sys.argv[1], int(sys.argv[2]), sys.argv[3]
s = open(p).read()
i = s.index('These are **not** Coq-checked.')
head = s[:s.index('\n') + 1]
para = (f"\nMachines of the BB(7) holdout list that halt: `halters.tsv`, {nh:,} machines: every `HALT` row of the finished\n"
        f"main scan (all 127 batches, at most 2^30 steps) plus 20 halters from a random sample of the list simulated before\n"
        f"the scan (table generated on {d}).\n\n")
open(p, 'w').write(head + para + s[i:])
PY
  echo "pubrepo halters updated: $nh machines (published by the next pubsync)"
else
  echo "step_check mismatches: $nbad -> pubrepo NOT updated"; fi
python3 -I - "$F" "$H" "$coq" <<'PY'
import sys, re, os
F, H, coq = sys.argv[1], sys.argv[2], sys.argv[3]
t = open(os.path.join(F, 'ALL_DONE.txt')).read().split()
c = {t[i]: int(t[i + 1]) for i in range(0, len(t) - 1, 2) if t[i + 1].isdigit()}
tot = c['total']; tc = c.get('TC', 0); cy = c.get('CYCLER', 0); ha = c.get('HALT', 0); un = c.get('UNKNOWN', 0); out = c.get('OUT', 0)
rows = [l.rstrip('\n').split('\t') for l in open(H)][1:]
nh = len(rows); st = [int(r[1]) for r in rows]; sg = [int(r[2]) for r in rows]
known = sum(1 for r in rows if r[14] == 'yes'); bad = sum(1 for r in rows if r[10] != 'ok')
m = re.search(r'proven (\d+)/(\d+)', coq); proven = f'{int(m.group(1)):,}' if m else '?'
mf = re.search(r'failed (\d+)', coq); failed = mf.group(1) if mf else '?'
n_over = sum(1 for x in st if x > 2**30)
ext_done = os.path.exists(os.path.join(os.path.dirname(F), 'ext', 'EXT_DONE'))
pct = lambda x: f'{100 * x / tot:.3f}%'
open(os.path.join(F, 'FINAL.md'), 'w').write(f"""# M2 final results

- All {tot:,} machines (BB(7) holdout list, gpulin v4, 2^30 steps, OUT rerun with SPANMAX 2^20)
- translated cycler (TC): {tc:,} ({pct(tc)})
- cycler: {cy:,} ({pct(cy)})
- Halting (HALT): {ha:,} ({pct(ha)})  → halter table: {nh:,} machines (including those from the sample), mismatches in exact re-simulation {bad}, already in the public list/wiki {known}
  - step {min(st):.3e} .. {max(st):.3e}, sigma max {max(sg):,}
- Undecided (UNKNOWN): {un:,} ({pct(un)}){f'; still OUT {out:,}' if out else ''}
- Certificate verification failures 0, halting step mismatches 0
- Coq (at finalize time): {coq}
""")
open(os.path.join(F, 'discord_post.md'), 'w').write(f"""# Draft for bbchallenge #bb7 (NOT POSTED — the user decides whether and when to post)

**Translated cyclers and short halters in the BB(7) holdouts: full scan done, Coq proofs in progress**

Hi all. I ran a GPU decider for translated cyclers and cyclers with long pre-periods and periods over the whole current BB(7) holdout list (the {tot:,}-machine list from TMBR November 2026), up to 2^30 steps per machine. The scan has now finished.

**Translated cyclers**
- {tc:,} translated cyclers and {cy:,} cyclers ({100 * (tc + cy) / tot:.2f}% of the list).
- Every certificate (t0, period, shift) was re-checked by an independent CPU checker, and none was rejected.
- Every machine is also being proven non-halting in **Rocq/Coq**. I instantiated busycoq's `TC.v` decider for 7 states (`BB72.v`, `Individual72.v`, `TC72.v`). Each lemma is `~halts (TM_from_str "...") c0`, proved by `decide_TC_spec` with `vm_cast_no_check`. The only assumptions are Coq's primitive 63-bit integers (PrimInt63) and their two standard specification axioms (Uint63.eqb_refl, Uint63.eqb_correct), the same as for busycoq's own TC proofs.
- {proven} machines are proven so far, with {failed} failures.
- Proofs, certificates and tools: https://github.com/visvirial/busy-beaver-7 (MIT). A GitHub Actions workflow independently re-compiles every proof file; its progress is in verified/summary.md on the ci-verified branch.

**Short halters that are still in the holdout list**
- {nh:,} machines in the list simply halt: every HALT row of the scan (at most 2^30 steps) plus 20 from an earlier random sample run to 2^32 steps. They halt at {min(st):.2e} to {max(st):.2e} steps, with sigma up to {max(sg):,}.
- {'All of them were confirmed by an independent exact simulator. The table will be at halters/halters.tsv in the repo after the next sync.' if bad == 0 else f'{nh - bad:,} of them were confirmed by an independent exact simulator ({bad} still under review).'}
- {'None of them appears' if known == 0 else f'{nh - known:,} of them do not appear'} in the public halter lists on Drive or on the wiki. I matched them in normalized form, over all state relabelings and the mirror image.

**Why the June 1e12 GPU simulation missed them (analysis, not confirmed)**
- A CPU port of the public `gpu_quick_sim.cu` finds all of the first 547 halters at the correct step counts, so the kernel logic is not the cause.
- Whether a machine was missed depends on the number of kernel iterations, not on its step count. Below about 1.75e8 iterations none are missing; above it, about 4–6% are (estimated from the first 523 halters of the scan).
- This looks like a first pass with a per-machine time limit followed by a second pass whose results were only partly merged. Halters beyond 2^30 steps are also still in the list ({n_over} of the halters above, from the random sample, halt between 2^30 and {max(st)/1e9:.1f}e9 steps), and probably beyond 4e9 steps as well.
- {'A search of a random sample of the still-undecided machines up to 2^34 steps has finished; see the follow-up below.' if ext_done else 'A search of a random sample of the still-undecided machines up to 2^34 steps is running now.'}

Happy to share the analysis scripts. The 7-state framework files are proposed upstream as ccz181078/busycoq#126. Feedback is welcome.
""")
open(os.path.join(F, 'readme_m2_section.md'), 'w').write(f"""## Scan results (M2, finished)

| result of the GPU scan (2^30 steps) | machines | share |
|---|---:|---:|
| translated cyclers (`TC`) | {tc:,} | {pct(tc)} |
| cyclers (`CYCLER`) | {cy:,} | {pct(cy)} |
| halting (`HALT`, see [halters/](halters/)) | {ha:,} | {pct(ha)} |
| undecided | {un + out:,} | {pct(un + out)} |
| total | {tot:,} | 100% |

Every `TC`/`CYCLER` certificate was re-checked by an independent CPU checker (0 rejected), and every `HALT` row by an
independent exact simulator (0 mismatches). The Coq proofs of the `TC`/`CYCLER` machines are tracked in the Status section.
""")
print(open(os.path.join(F, 'FINAL.md')).read())
PY
echo "wrote $F/FINAL.md, $F/discord_post.md (not posted), $F/readme_m2_section.md (not applied)"
