Independent review of gpulin (M1), 2026-11-30.  Sources in this dir; results/ (gzip) and logs/.
Inputs (gen_adv.py SEED 20261130): haltext 2112 (mut20k halting mutants, halt replaced by random transitions),
champ 1100 (BB3/BB4/BB5 champions, halt -> jump into fresh random states: 47M-step pre-period for BB5),
tcmut 8200 (one-transition mutants of the 410 sample TCs), longpre 56 (two sample halters at ~3.1e8 with the
halt replaced by each of 28 transitions), plus syn20k and mut5k (first 5000 of mut20k).
configs.txt: C1 2^25/2^24/65536/1024/4096, C2 champ 2^27/2^27/131072/4096/8192, C3 champ SPANMAX 12288 (late OUT),
C4 tiny SPANMAX 192 K 64 KC 128, C5 longpre 6e8/2^29/2^20, C6 SPANMAX 64.
Each config: gpulin A (20480 slots, default launch) and B (997 slots, 100003 steps/launch, block 32) vs linref3.
Results (logs/check.log): all 12 configs, A and B byte-identical to linref3. 23791 distinct TC/CYCLER
certificates: certcheck OK 23791, BAD 0. 7191 HALT claims: independent hsim.c gives the same step (0 bad).
Mutation test (logs/mutrun.log, mut/*.cu): deliberately broken variants mA (right check skips leftmost cell),
mC (ignores state), mD (no left-excursion fold), mE (left mirror of mA): hundreds to thousands of BAD
certificates each; mF (no clearing on re-centre): 258 diff lines, 2 BAD; mB (no window containment in C):
no effect on these sets. So the test sets + certcheck are sensitive to off-by-one errors.
compute-sanitizer (san.txt = 400 tcmut + 400 syn20k, 64 slots, 50000 steps/launch): memcheck 0, racecheck 0;
initcheck 54 reads of never-written snapshot words (RTB/LTB, under a mask) -> fixed by one cudaMemset at
allocation; after the fix initcheck 0 and outputs still byte-identical.
bb7ref comparison (results/*.bref.gz): gpulin misses 22 cyclers and 2 TCs that bb7sim finds in champ (C2):
cyclers whose tape reaches more than KC/2 cells from the snapshot head (found with KC 32768), and TCs whose
first record after 2^26 + p exceeds LINBUDGET (found with LINBUDGET 2^28). Completeness only, not soundness.
Fixes applied to ../gpulin: gpulin.cu (memset of snapshot buffers), certcheck.c (reject p<=0 and t0<0,
missing rows / non-state targets halt). Originals: gpulin_orig.cu, certcheck_orig.c.
