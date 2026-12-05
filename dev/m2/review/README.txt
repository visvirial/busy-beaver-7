M2 gpulin v4 independent review (2026-11-30). Verdict: sound (OK). One driver fix.
Read: gpulin.cu (v4) vs gpulin_m1.cu, linref3.c vs linref3_m1.c, run_m2.sh, certcheck.c.
 C slot: filter q,h,head word,position hash (hash invariant under word re-centring: weight HR^(k-off/64), off%64==0)
   then exact word compare of [L,R] masked to snapshot range [c_lo,c_hi] vs current [L,R] -> full-tape equality. OK.
 Grace: after 2^K snap_on=0, c_next=max(LINEND,step)+1, checks continue; pendR/pendL may still take an R/L snapshot
   after 2^K (same in linref3; harmless for soundness). OK. R/L masks, ext tracking (mr/Ml folded at records), count
   window loop bounds (k stays in 0..KW-1), get64 bounds all OK. Ring: chunk segments cannot overlap (<= NCHUNKS
   resident, popped only when every result status >= 0); discarded queue fetches clamped by host. OK.
Tests (host_a, logs/): adv.log configs.txt (rnd 60k 2..7 states, counters, wide sweeps, weird/BADTM lines, padtest,
 mut20k; LINBUDGET 1/3/1000/.., SPANMAX 128..65536, K 64..4096, -E below/above budget), adv2.log (sample20k, champ),
 adv3.log (ext758 with grace 2^25..2^26 and -E, champ grace): GPU default == GPU stress (tiny slots/launch budgets,
 small ring, -o chunks) == linref3 byte-identical on all 21 configs; certcheck BAD 0 (all TC/CYCLER), hsim HALT bad 0.
 Mutation test (mut/, mut.log): 13 seeded bugs; every unsound mutant of the R/L/C compare is caught by certcheck and
 diff; with the hash filter removed (h_Hz) the output is identical, i.e. the exact compare alone is correct and the
 hash filter is lossless; C-compare mutants then caught (h_Ca/Cb/Cd).
 compute-sanitizer memcheck / initcheck / racecheck / synccheck on 2332 mixed machines: 0 errors (only no-free leaks),
 output identical to linref3.
 Driver (drv_test.sh, drv.log): SIGKILL of gpulin -> retry -> byte-identical; kill driver+gpulin, restart ->
 identical; second driver refused by flock (lock fd is inherited by gpulin, so also held while an orphan gpulin runs).
FIX run_m2.sh (old copy run_m2.orig.sh): it counted every chunk_*.tsv, so a stray file (other CHUNK/run) could
 make the count reach NCH with a chunk missing; the missing chunk was then never recomputed and its line check was
 skipped by a bash error (the order cmp still failed, so no silent loss, but no recovery). Now counts/verifies/
 concatenates exactly chunk 0..NCH-1, missing file = BAD, strays warned. Retested: missing chunk recomputed,
 identical to direct run. md5 run_m2.sh b205c58aa780a4be61e10dc02364337d (host_a ~/bb7m1/gpulin updated).
Minor notes (not fixed): input lines > 511 chars are split by fgets in gpulin/linref3 but counted once by grep in
 run_m2.sh (verification then fails loudly); gpulin -o needs an existing directory (run_m2 creates it).
