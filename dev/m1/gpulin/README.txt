gpulin: CUDA batch decider for translated cyclers (TC) and cyclers, mixed batch of <=7-state 2-symbol TMs
(M1 of tools_bb7/plan.md, 2026-11-30). host_a: ~/bb7m1/gpulin/ (sources + binaries kept for M2).

Build (host_a):  /usr/local/cuda/bin/nvcc -O3 -arch=sm_86 -o gpulin gpulin.cu ;  gcc -O2 -o linref3 linref3.c
                gcc -O2 -o certcheck certcheck.c ; gcc -O2 -o bb7ref bb7ref.c
Run:  ./gpulin TMFILE MAXSTEPS LINBUDGET SPANMAX K KC [SLOTS=12288] [STEPS_PER_LAUNCH=2^24] [BLOCK=64] [HASH=1] > out.tsv
      e.g. ./gpulin tms.txt 300000000 268435456 1048576 4096 32768 20480 > out.tsv
      memory = SLOTS * (3*(SPANMAX/8+64) + 2*K/8 + KC/8) bytes  (2^20 / 20480 slots = 8.1 GB; 2^19 / 32768 = 6.5 GB)
Output (tab separated, input order, identical format for linref3):
  tm status steps t0 p d q a b L R hash src
  status  TC | CYCLER | HALT | OUT (visited span R-L+1 > SPANMAX) | UNKNOWN (MAXSTEPS reached)
  t0,p,d  Lin certificate: configuration at step t0 recurs at t0+p shifted by d (d=0: cycler); q = state at t0
  a,b     head range during the period relative to the head at t0 (cycler: L-h, R-h); L,R final visited range
  hash    FNV-1a 64 of the final tape cells L..R ('0'/'1'), for bit-exact comparison (HASH=0 -> 0)
  src     slot that fired: C cycler, R/L right/left time slot, r/l right/left count slot
Certificates:  ./tocert.sh out.tsv > certs.txt ; ./certcheck < certs.txt   (or ../../sample/verify_lin.py)

Detector (linref3.c header has the exact definition; gpulin.cu reproduces it bit for bit):
  every check is bb7sim.c's Lin criterion: same state, and tape_then[x] == tape_now[x+d] on everything the
  machine can read (head range since the snapshot, plus the blank side beyond a record head), so the period
  repeats forever. Only the moments of the checks differ from bb7sim (which checks at every same-state step):
  C   snapshot of KC cells at the head at steps 1,2,4,..,2^k < LINBUDGET; checked when state AND head position
      repeat and [L,R] lies inside the stored cells (filters: head word + incremental tape hash, mod 2^64).
  R/L full-tape snapshot at the first right/left record after each 2^k; checked at later records (same state).
  r/l K cells at the head at record number 1,2,4,..,2^j; checked at later records. Catches fast TCs and
      "escapes into blank tape" right away (bb7sim needs the next 2^k and its span explodes: 57.8M cells for
      one of the 253).
  Checks stop at the first 2^k >= LINBUDGET (as bb7sim); simulation continues to MAXSTEPS for HALT.
GPU layout: 1 thread = 1 slot, slots take machines from an atomic queue (no idle threads in mixed batches);
  tape bit-packed, head word + both neighbours in registers (no load stall on word crossings), re-centring
  by whole words; snapshots are word copies; record checks start with a register filter on the 64 head cells.

Validation (all byte-identical gpulin vs linref3: status, steps, t0, p, d, q, a, b, L, R, final tape hash):
  ext758      3e8 steps, lin 2^28, SPANMAX 2^20, K 4096, KC 32768: 758/758 identical.
              258 TC + 1 CYCLER; all 253 bb7sim (bb7ref) detections found, every one with the same speed d/p
              (t0/p may differ: earlier detection); 6 new TCs that bb7sim missed; 34 OUT (bb7sim UNKNOWN).
              The 7th new TC (span 1,088,183) needs SPANMAX 2^21.
  rand3000    3000 random sample20k machines not in ext758, same parameters: identical; 8 TC
              (bb7sim: 6, all found). These lie in the sqrt/log classes.
  sample20k   all 20000, 2^24 steps: identical; 50 TC.
  mut20k      20000 one/two-transition mutants of holdouts, 2^26 steps, SPANMAX 65536, K 1024, KC 4096:
              identical (829 CYCLER, 4383 HALT, 16 OUT, 11636 TC, 3136 UNKNOWN); also 4e6 steps / SPANMAX 2048.
  syn20k      random 2..7-state tables + BB2..BB5 champions + simple (translated) cyclers (18710 valid lines),
              small windows (SPANMAX 1024/1088/4096, K 128/256) to exercise OUT and re-centring: identical.
  bb7ref.c (= bb7sim semantics + span limit) reproduces sample/ext758.tsv exactly (status, t0, p, d, steps).
  Certificates: certcheck (independent C re-simulation) OK for every TC/CYCLER: ext 259, rand3000 8,
  sample20k 50, mut20k 12465, syn20k 14047, 0 BAD; verify_lin.py (Python) OK 259 + 58, 0 bad.
  Negative test: perturbed certificates (p-1, d+1) all rejected.
Speed (RTX 3080, final binary): 20000 sample machines x 2^24 steps: 4.99e10 steps/s (SLOTS 20000);
  steady state 100k machines x 2^23: 4.76e10 (SPANMAX 2^20, 20480 slots), 5.28e10 (2^19, 32768 slots).
  Pure simulation without detector 5.4e10. A single machine is slow on GPU (~2-3e6 steps/s/thread):
  use batches of >= 20k machines; small batches are latency bound (758 machines: 1.9e9 steps/s).
  Full list at 2^28: 12.66M * 2^28 / 4.8e10 = ~20 h; machines that OUT at 2^20 can be rerun at 2^21+.

Files: gpulin.cu, linref3.c (CPU reference), bb7ref.c (bb7sim + span limit), certcheck.c, tocert.sh,
  cmp.sh (linref3 15 jobs vs gpulin, byte compare), par.sh / refq_host_b.sh (host_b helpers), gensyn.py,
  syn20k.txt / mut20k.txt / rand3000.txt (test inputs), results/*.tsv, logs/.
  results/ext758_v3_unl.tsv, ext758_v3b_unl.tsv, r3k_v3_unl.tsv: unlimited-span runs of an earlier linref3
  whose cycler slot compared only the head range (same detections); ext758_ref_unl.tsv, r3k_bb7ref_unl.tsv:
  bb7ref ground truth. old/: first version (bb7sim time-Brent at every same-state step on the GPU, 2.8e10
  steps/s, 4x slower on small batches), kept for reference.

Review (2026-11-30, ../review/README.txt): soundness confirmed on adversarial sets (byte-identical to linref3 for
several slot/launch settings, 23791 certificates OK, 7191 halts confirmed independently). Fixes: snapshot buffers
are cleared once at allocation (initcheck clean); certcheck now rejects p<=0 (the old version accepted "t0 0 0").
Completeness caveats: the C slot only covers cyclers whose tape stays within KC/2 cells of the snapshot head, and
detection can come up to one record gap later than bb7sim, so near LINBUDGET a bb7sim TC can be missed. gpulin is
not a superset of bb7sim in general (champ test: 24 misses). For M2: run certcheck on every TC/CYCLER, and keep
batches well under 10 GB (the Res array is 88 bytes per machine: 12.66M in one run adds 1.1 GB).
