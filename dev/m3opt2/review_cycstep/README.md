# m3opt2/review_cycstep: adversarial review of track cycstep

Reviewed: `../cycstep/cycstep.patch` (sha256 43121021...) and `bin/bouncer7.cycstep` (sha256 b0c1a4db...).
References: `bin/bouncer7.prod` (production 60f8fd4d, c2ecaa87...) and `bin/bouncer7.cur` (a742cf7c, 43ec997a...).
All compute ran on host_a (nice 19, scopes with MemoryMax=16G and MemorySwapMax=0, at most 4 threads). Mirror on host_a:
`$TMPWORK/m3opt2/review_cycstep`; binaries are on host_a only.

**Verdict: ACCEPT.** No difference was found anywhere.

## Source checks
- `git archive a742cf7c` + the patch gives exactly `cycstep/final/` (`src/`). A rebuild from it
  (`bin/bouncer7.rebuilt`, host_a) passes `check2 quick` (`runs/check2-quick-rebuilt`).
- I read the diff against `SymbolicTM`/`check_cycle`. No semantic difference was found in:
  - limit accounting: macro steps only while steps + 500 <= limit; the slice budget fails exactly where `take_step`
    would; halts and out-of-range steps are checked before the budget, as in `Configuration::step`;
  - the edge/Check timing in macro exits;
  - min/max head tracking (out-of-range final positions only matter on Err paths);
  - align and special-case scans (8-byte compare and ext indexing);
  - in-place repeater slots;
  - the fallback cases (more than 254 repeaters or an empty repeater). In production the largest split has 35
    repeaters (S3) and 29 (S4).

## Equivalence runs (all PASS)
- `tools/vsprod.sh`: fresh production machines that are not in any base corpus (`tools/sample.py`, seed fixed) were run
  with production settings. Every non-timing column was compared with the production `dec.tsv` rows and every cert line
  with the production `dec.certs` (`runs/vsprod1.log`).
  - Sets: r3_uni 400, r3_dheavy 300 (DECIDED, production time 3-40 s), r3_uheavy 150 (split_ok >= 300),
    r3_nsplit 77 (most repeaters/shifts), r3_recmem 40, r4_mix 100 (S4).
  - Total: 1067 machines and 458 certificates.
- `BOUNCER7_CHECKENUM=1` (each cycle check on the byte path is compared with the reference) on r3_nsplit, r3_recmem,
  r4_mix, r3_uni and r3_dh30: no assert, and the outputs equal production (`runs/checkenum.log`, `runs/checkenum2.log`).
- `tools/bound.sh` runs each DECIDED machine (cycle_base_steps B) alone at `--cycle-limit` B-1, B, B+1, B+499 and at two
  random L < B, comparing cycstep with a742cf7c. Result: 161 runs on 27 r3_dheavy machines, all equal
  (`runs/bound-r3_dheavy/result.txt`). At B-1, either a later candidate decides or the machine is UNDECIDED; at B it
  decides with the same cert. I stopped the run early to stay within the thread budget.
- `tools/grid.sh`: cycle factor 0.1 on 8 S3 nsplit, 8 S3 uni and 8 S4 machines: PASS (`runs/grid.log`). The rest of
  the grid was stopped (the reference takes about 20 min per point).

## Speed (`tools/ab.sh`: interleaved, 1 thread, order alternates; user+sys time; median of B/A over 3 repeats)
| set | a742cf7c s | cycstep s | B/A |
|---|---:|---:|---:|
| t3_dh (60 fresh heavy DECIDED S3) | 349.4 | 60.4 | 0.173 |
| t3_uh (40 fresh heavy UNDECIDED S3) | 187.3 | 32.7 | 0.174 |
| bench2 cycS4 | 20.9 | 8.0 | 0.382 |
| bench2 uniS3 | 23.1 | 21.9 | 0.956 |
| bench2 uniS4 | 34.2 | 32.1 | 0.940 |
| production-weighted (bench2 weights, cycS3 -> 0.173) | | | 0.533 |

Callgrind on 3 fresh DECIDED S3 machines (`sets/t3_ic.in`): 17.29 G -> 4.81 G instructions (0.279), with identical
outputs.
