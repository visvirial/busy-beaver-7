# Fact check of the Discord draft (2026-12-01 evening)

Targets:
- A = `$SYNC_ROOT/.../tools_bb7/discord_draft.md` (the current draft)
- B = the fixed text of `final/discord_post.md` written by the python part of `tools_bb7/m2/finalize_m2.sh`

Verdicts: **OK** / **WRONG** (correct value given alongside) / **RISK** (correct now, but may become false depending on the final data or the posting time) / **UNVERIFIABLE** (cannot be checked locally)

Evidence files newly created for this check (same directory):
- `factcheck_twins_sim.txt`: the 2 twin machines run with two simulators, hsim and hcanon
- `factcheck_qfeat547.tsv`: all 547 machines run with qfeat (a CPU port of the public `gpu_quick_sim.cu` + features)
- `factcheck_missrate.txt`: miss rates per iteration-count bin, from the 523 M2 halters and 1,200 GPU control machines

All computation was done on host_c (2 threads or fewer, `systemd-run --user --scope -p MemoryMax=8G -p MemorySwapMax=0`). The 5 public lists were re-downloaded into scratch, and the whole scratch was deleted after the check. The current list was rebuilt and its md5 `6e1eb8b1729e4274a9e985a377261814` matched (12,662,080 machines).

---

## 1. Draft A

| # | Claim (gist) | Verdict | Evidence |
|---|---|---|---|
| A1 | The target is the list of 12,662,080 machines of TMBR November 2026 | OK | The Holdouts table of the wiki snapshot `halters/data/wiki_raw_20261130/TMBR__November_2026.txt` says 12,662,080. The md5 of the rebuilt list also matches |
| A2 | 1.1M machines = 11 of 127 batches | OK | `prepare/manifest.txt`: 100,000 machines per batch, 127 batches in total. b000–b010 are 1,100,000 machines |
| A3 | 19,849 TC, 28 cyclers, about 1.8%, about 230k when extrapolated to the whole | OK | `coq/pubcache/src/b000–b010.tsv`: TC 19,849, CYCLER 28. 19,877/1.1M = 1.807%, ×12.66M = 228.8k |
| A4 | Periods up to about 4e8 steps | **WRONG** | The maximum period in b000–b010 is **821,571,158 (about 8.2e8)**. 223 machines exceed 4e8 |
| A5 | Pre-periods up to about 2^30 | OK | The maximum t0 is 1,073,702,172 (just under 2^30 = 1,073,741,824) |
| A6 | All certificates were re-checked by an independent CPU checker, 0 rejected | UNVERIFIABLE (indirectly OK) | The evidence (`out/verify/bNNN/cert_bad.txt`) is on host_a and was off-limits this time. However, the rerun uses only b000–b010, which have `verify/b*.DONE`, and under the rules of RUN.md DONE is not set unless cert_bad is 0. The local b060.DONE also has cert_bad 0 |
| A7 | busycoq's TC.v specialized to 7 states (BB72.v, Individual72.v, TC72.v, derived from the 6-state files) | OK | As in the pubrepo README and `coq/framework/`. BB72/Individual72 are modifications of BB62/Individual62 |
| A8 | The lemma form is `~halts (TM_from_str "...") c0`. Proofs use `decide_TC_spec` and `vm_cast_no_check` | OK | Same as "What is proven" in the pubrepo README |
| A9 | The only assumptions are PrimInt63/Uint63 primitives | OK (wording slightly inaccurate) | In the `Print Assumptions` of the 1,901 lemmas in the logs, only `PrimInt63.{int,add,sub,mul,lsr,land,eqb}` and `Uint63.eqb_refl`, `Uint63.eqb_correct` appear. The latter two are axioms, not primitives themselves, so the rewording below is recommended |
| A10 | 12,090 machines proven, 0 failures | **Outdated** | 12,090 is the value at 11/30 23:12 (`coq/hist.tsv`). Now (12/01 17:30) it is **75,410 / 101,666 machines (handed), failed 0** (71 retries eventually succeeded). Re-read with `coqstatus.sh` just before posting |
| A11 | Expected to finish 2026-12-08 to 12-10, about 5,400 core-h | **Outdated** | Because Vast hosts were added, the current ETA (main) is **2026-12-02 16:00 JST**. 2,851 core-h used so far. The pubrepo README's "around 2026-12-10" is also still outdated |
| A12 | The repository is public, MIT | OK | `gh api`: public, license MIT. LICENSE starts with "MIT License". busycoq's MIT license is included in LICENSES/ |
| A13 | The repository is updated automatically as proofs finish | OK | pubsync runs every 6 hours (latest commit ffeb144, 12-01) |
| A14 | [547] halters = sample 20 + M2 528 − 1 duplicate | OK | `halters/run_20261130_b11/halters.tsv`: 547 lines, no duplicates. source: M2 527, sample 19, both 1 |
| A15 | Halting steps 2.6e8–3.9e9 | **WRONG** | Actually **184,913,142–3,915,118,728 (1.8e8–3.9e9)**. 5 machines are below 2.6e8. 2.6e8 is the value at 107 machines |
| A16 | sigma up to about 71k | **WRONG** | The maximum is **296,696** (1RB0LE_1LC1RD_1LG0LD_1LA0RB_0RA1LF_0LC---_1RD1LE, 4.86e8 steps). Agrees between the 2 implementations hcanon and qfeat. 71,622 is the value at 107 machines |
| A17 | All machines were confirmed with an independent exact simulator | OK | run.log: HALT 547, 0 step mismatches with the claims. step_check ok for all 547. qfeat also halts 547/547 at the same steps |
| A18 | None appears in the 5 public halter lists or the TNF children lists (compared after normalization) | OK | The `in_halter_lists` column is `-` for all 547. `list_hits.tsv` contains only matches with the 3 holdout lists. The 10 lists compared: 873703 / halters_06.06 / 861325 / 37807 / 1599 / base_for_enum 12378 / ready_for_enum 301 / children 346584 / 66136 / novel 6758. For the small lists, normal forms (TNF, with mirror) are made with hcanon EARLY and compared. This time an exact match against gpu_simmed_halters_873703 was also recomputed: 0 hits |
| A19 | Compared "over all state relabelings and mirror images" | OK (with a note) | The comparison of the 547 machines is between normal forms, equivalent to 720 relabelings fixing A × 2 mirrors. Explicit comparison over all 1,440 and the positive controls 10/10 were done only for the first 107 machines (halters_check) |
| A20 | All machines are in 7x2_holdouts_17823260, undecided_06.06.2026, and the current list | OK | `in_holdout_lists` in the table is h17823260;u16949557;h15743264 for all 547. 547/547 are also in the current list (rebuilt, 12,662,080 machines). 0 in finlay's infinite 3,050,135 |
| A21 | Extrapolated, about [6k] machines halt within 2^30 | OK | 528/1.1M × 12.66M = 6,078. But this is a lower bound that does not include the rerun of OUT (exceeded SPANMAX) |
| A22 | GPU simulation to 1e12 (June) | OK (with a note) | The zip is dated 2026-06-16, the list 06.06. However, the largest step among the GPU halters is 1.88e11; no halter reached 1e12 |
| A23 | A CPU port of the public gpu_quick_sim.cu (@d5bec58) halts all machines at the correct step | OK | 107 machines in `halters/data/qsim_port.tsv`. Including the remaining 440, this time qfeat (same loop) confirmed 547/547, 0 step mismatches |
| A24 | Twin example: 1RB0RB_…_1RB0RG (missed) and 1RB---_…_1RB0RB (reported by GPU), both 799,586,922 steps | OK | With both hsim and hcanon, both HALT at 799,586,922. The former is in halters.tsv (M2:b000) and the current list, and not in the GPU list. The latter is in gpu_simmed_halters_873703 as `799586922` and not in the current list. Both have 386,306,207 iterations |
| A25 | 73 pairs | OK (mind the wording) | `identical_trace_pairs.tsv` has 73 data lines. The missed side is **23 machines** (of the first 107). Pairs matching only in step count: 173 pairs (34 machines) |
| A26 | "Many missed machines have a twin" | RISK | 23 of 107 machines (21%). Giving the number is safer than "Many" |
| A27 | The cause is not kernel logic, tape size, or overflow | OK (inference) | Since there are twins with identical traces, causes determined per TM are ruled out (gpumiss README 1.) |
| A28 | All machines finishing within about 1.8e8 iterations were caught | OK (threshold slightly lower) | The minimum iteration count among the 547 is **177,441,909 (1.77e8)**. At 107 machines it was 1.808e8. 0 misses below 1.75e8, and 478 of the 1,200 control machines are below 1.77e8. "about 1.8e8" is acceptable, but "about 1.75e8" is more accurate |
| A29 | Above that, 4–6% are missed | OK | Recomputed on the 523 M2 halters (`factcheck_missrate.txt`): 1.75e8–2e8 3.7%, 2e8–3e8 4.9%, 3e8–5e8 4.9%, 5e8–2e9 5.6%. Consistent with the values at 107 machines (4.8/4.3/6.3%). "about 4–6%" is OK as an estimate |
| A30 | "Does not depend on length either" | RISK (can be misread) | In terms of step count, the miss rate clearly rises (1e8–3e8: 0.17%, 3e8–6e8: 1.9%, 6e8–2^30: 4.4%). If it means flat in iteration count above the threshold it is correct, so rewording is recommended. No significant difference in span, sigma, blocks was confirmed on 107 machines |
| A31 | Does not depend on position in the file | OK (tested on 107 machines) | postest.out: density ratio per window 0.57–1.04, median nearest-neighbor distance 42 vs 43. Not re-tested on 547 machines |
| A32 | Halters up to 1e11–1e12 steps may remain at the same rate | OK (as a hypothesis) | Fine since it is stated as a hypothesis. As a supplement, the largest halter found by the GPU is 1.88e11 |

## 2. finalize template B (fixed text and conditions)

| # | Sentence | Verdict | Evidence and problems |
|---|---|---|---|
| B1 | "...cyclers with long pre-periods and periods over the whole current BB(7) holdout list ... up to 2^30 steps per machine. The scan has now finished." | OK | Written only after checking ALL_DONE and total 12662080, so no problem |
| B2 | "Every certificate ... none was rejected." | OK | Written after grepping `cert_bad 0` |
| B3 | Fixed text of the Coq paragraph (`~halts`, `decide_TC_spec`, `vm_cast_no_check`, assumptions) | OK | Same as A7–A9. For the wording of the assumptions, A9's rewording is recommended |
| B4 | "{proven} machines are proven so far, with 0 failures." | RISK (minor) | Writes 0 without looking at `failed`. The failed value from coqstatus should be inserted. The regex `proven (\d+)/(\d+)` matches the current output format |
| B5 | "(MIT). GitHub Actions re-checks every proof file." | RISK | verify processes the differences in order, so verifying all files takes time. The current ledger is 518/518 files (12-01 00:00 UTC), while the repository has 2,794 files. Should be "is re-checking" with a progress link |
| B6 | "{nh} machines in the list simply halt, at {min} to {max} steps" | RISK | nh includes 20 machines from a sample run to 2^32 (12 of them beyond 2^30). This looks inconsistent with the scan limit 2^30, so the source should be stated |
| B7 | "All of them were confirmed by an independent exact simulator. The table is at halters/halters.tsv in the repo." | **RISK (missing condition)** | discord_post.md is written with the same sentence even when nbad > 0 (only the copy to pubrepo branches on nbad==0). Also, the table appears in the repository only at the next pubsync (up to 6 hours later). Should branch on nbad and say "next sync" |
| B8 | "None of them appears / N of them do not appear in the public halter lists on Drive or on the wiki" | OK (with notes) | Branching on the `known` column (r[14]) is correct. Note 1: the wiki 1RZ search uses `sed 's/---/1RZ/'`, which replaces only the first `---`. For 7 of the 547 machines, the first `---` is an unused transition rather than the halting transition, so the 1RZ search is meaningless for them (searching in '---' notation was found ineffective by positive controls). In the final data, machines of this kind may grow to a few dozen. Note 2: Discord was not checked |
| B9 | "A CPU port of the public gpu_quick_sim.cu finds all of these halters at the correct step counts" | **RISK** | finalize does not verify this. Confirmed only up to 547 machines (this check). For the final ~6k machines, either run qfeat on all and confirm, or restrict to "all of the first 547" |
| B10 | "Above about 1.8e8 iterations, 4–6% are missing." | OK / RISK (minor) | 3.7–5.6% on 523 machines (threshold 1.77e8). If not recomputed on the final data, writing "estimated from the first 523 halters" is safer |
| B11 | "This looks like a per-machine time limit or a partly merged second pass." | **RISK (content disagrees with the analysis)** | As in the CORRECTION of halters_check, a uniform per-TM timeout alone cannot explain it (the miss rate is flat, and halters at 1.88e11 steps were found too). gpumiss's hypothesis is the combination of "a first-pass timeout and a second pass only partly merged". The rewording below is recommended |
| B12 | "If so, halters beyond 2^30 steps may also still be in the list." | **RISK (too weak)** | Halters beyond 2^30 are already in the table (12 from the sample, 1.2e9–3.9e9). "may" does not match the facts |
| B13 | "A sampled search up to 2^34 steps is running now." | **RISK (high)** | ext/STATUS.md (12-01 17:28) says files assigned 0/15. Not started yet. ext.py cuts off at 2026-12-02 06:20, and the 4090 is destroyed at 06:45. It may be running at finalize time, but it is false if the post is after the morning of 12-02. The target is a random sample of M2 UNKNOWN, at most 15×20,480 = 307,200 machines. The sentence should switch on whether `ext/EXT_DONE` exists |
| B14 | Percentage `{100*(tc+cy)/tot:.2f}%`, the values in FINAL.md | OK | The column indices (steps r[1], sigma r[2], step_check r[10], known r[14]) match the header of halters.tsv |

---

## 3. Recommended replacement sentences (English, ready to use)

### Draft A

- A4:
  > Periods range up to about 8e8 steps, and pre-periods up to about 2^30 steps.
- A9 (B3 too):
  > The only assumptions are the primitive 63-bit integer operations (`PrimInt63.*`) and the axioms `Uint63.eqb_refl` / `Uint63.eqb_correct`, the same as in busycoq's own TC proofs.
- A10 and A11 (re-read the numbers with `coqstatus.sh` just before posting):
  > So far 75,410 machines are proven, with 0 failures. The main run should finish around 2026-12-02 to 12-03.
- A15 and A16:
  > The same scan also finds machines that simply halt: [547] distinct halters so far, halting at 1.8e8–3.9e9 steps, with sigma up to about 297k.
- A25 and A26:
  > Among the first 107 missed machines, 23 have a "twin" that the GPU run did report: the twin halts at exactly the same step and has an identical kernel trace (73 such pairs).
- A28–A31:
  > Whether a machine was missed depends on the number of kernel iterations, not on its step count. Machines finishing within about 1.75e8 iterations were all caught. Above that, about 4–6% are missing (estimated from 523 halters of the scan); the rate is flat in the iteration count up to ~2e9, and the missed machines are not clustered by position in the input file.

### Template B

- B6 and B7 (branch on nbad):
  ```python
  f"- {nh:,} halters: every HALT row of the scan (at most 2^30 steps) plus 20 from an earlier random sample run to 2^32 steps; they halt at {min(st):.2e} to {max(st):.2e} steps, with sigma up to {max(sg):,}.\n"
  + ("- All of them were confirmed by an independent exact simulator. The table will be at halters/halters.tsv in the repo after the next sync.\n"
     if bad == 0 else f"- {nh - bad:,} of them were confirmed by an independent exact simulator ({bad} still under review).\n")
  ```
- B4:
  > `{proven} machines are proven so far, with {failed} failures.`
  (take `failed (\d+)` from the coqstatus output.)
- B5:
  > Proofs, certificates and tools: https://github.com/visvirial/busy-beaver-7 (MIT). A GitHub Actions workflow independently re-compiles every proof file; its progress is in verified/summary.md on the ci-verified branch.
- B9:
  > A CPU port of the public `gpu_quick_sim.cu` finds all of the first 547 halters at the correct step counts, so the kernel logic is not the cause.

  (If qfeat is run on all final machines and 0 mismatches are confirmed, this can go back to "all of these halters".)
- B10:
  > Whether a machine was missed depends on the number of kernel iterations, not on its step count. Below about 1.75e8 iterations none are missing; above it, about 4–6% are (estimated from the first 523 halters of the scan).
- B11 and B12:
  > This looks like a first pass with a per-machine time limit followed by a second pass whose results were only partly merged. Halters beyond 2^30 steps are also still in the list (12 of the halters above, from the random sample, halt between 2^30 and 3.9e9 steps), and probably beyond 4e9 steps as well.
- B13 (switch on whether `ext/EXT_DONE` exists):
  > (running) A search of a random sample of the still-undecided machines up to 2^34 steps is running now.
  > (done / stopped) A search of a random sample of {n_ext:,} still-undecided machines up to 2^34 steps found {h_ext} more halters.

## 4. Other notes

- "expected to finish around 2026-12-10" in the Status field of the pubrepo README is also outdated, for the same reason as A11.
- The per-step-band table in halters/README.txt is from the 107-machine stage; recomputed on 547 machines it is as follows.
  - The 1e8–3e8 row is **WRONG**: not "~63/119k (0.05%)" but M2 18 machines → estimated 207 machines, **0.17%** (missed / found).
  - 3e8–6e8 is 1.62k/83k (1.95%) and 6e8–2^30 is 4.25k/93k (4.6%), roughly consistent.
  - 2^30–2e9 and 2e9–4e9 are based on the 20 sample machines, so they do not change.
  - "~5.6k below 2^30 (0.044%)" should be updated to **~6.1k (0.048%)**.
  - "Steps 2.61e8 .. 3.92e9, sigma 45 .. 71,622" is also the value at 107 machines.
- The sigma from qfeat (the kernel port) differs from hcanon by a few on 304 machines. All steps match. This appears to be a difference in counting inside the kernel and does not affect the claims of the post. The maximum 296,696 agrees in both.
