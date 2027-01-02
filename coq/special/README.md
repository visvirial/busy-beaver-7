# Dedicated proofs

Machines that no decider or accelerated checker reaches, each with its own Coq proof. The files are named after the line
of the machine in the list of open machines in which it was found (100,000 machines for the first four, all open
holdouts for `H7271031.v`).

| file | machine | halts after | idea |
|---|---|---|---|
| `H72839.v` | `1RB1LE_1LC1LB_0RD1RC_1LA1RD_---1LF_0RG0LA_1LA1RG` | 6,917,634,606,628,237,781 steps | rule for a block of repeated words, blocks of ones that grow by 4/3 |
| `H60345.v` | `1RB1LA_1RC0LB_0RD1LC_1RE1RD_1LE1RF_---0RG_1LG1RA` | 15,893,909,777,592,948 steps | substitution rule on words (`SubstHalt72.v`) |
| `H81447.v` | `1RB1RA_0RC1RB_1LC1RD_1RE1LD_1RF0LE_0RA0RG_---0RE` | about 8.6 \* 10^31 steps | substitution rule on words (`SubstHalt72.v`) |
| `H5687.v` | `1RB---_1LC1RE_1RG0LD_1RA1LE_1LF0RF_1RG0LB_0RD0RC` | about 5.8 \* 10^344 steps | seven windows and three rules with binary exponents |
| `H7271031.v` | `1RB1RA_1RC1LB_1LD0LF_1LG0LE_---1LF_1LD0RC_0RA0LC` | about 10^957878 steps (an estimate) | iterates of a map on numbers, computed in base 3 |

ctpoyo found the first four halters, their step counts and the rules (bbchallenge Discord, #bb7, 2026-12-26; the analysis of
`H72839` was made with GPT-6.3 Astra). The Coq proofs were written here. Coq proves only that the machines halt; the
exact step counts are in `certs/special/index.tsv` and were confirmed by a separate program, not by Coq.

`H60345.v`, `H81447.v` and `H5687.v` use `coq/framework/SubstHalt72.v`: finite windows are checked by computation, the
rules follow by induction, and a verified simulator with binary exponents runs the machine to its halt.

**`H7271031.v`.** calr3 found this halter and its rules, and proved first, in Lean 4, that it halts
([calr3/busy-beaver-research](https://github.com/calr3/busy-beaver-research), bb7-holdout-halts, 2027-01-02; MIT License, see
`LICENSES/calr3-busy-beaver-research-MIT.txt`). The Coq proof was written here. With `f(3j) = 4j+6`, `f(3j+1) = 4j+7`,
`f(3j+2) = 4j+6`, the machine turns a block of `n` ones into a block of `f^(n/3)(6)` ones (`n/3` rounded down) until
`n mod 3 = 2`, where it halts. `n` takes the values 0, 6, 22, 138, 11,500,158 and `f^3833386(6)`, a number of about 1.6 million bits
that is 2 modulo 3.

Only this last residue needs a long computation. It uses `f^k(3^k a + b) = 4^k a + f^k(b)` (from calr3's proof) on numbers in
base 3, where the split into `a` and `b` only cuts a list of digits, and Karatsuba multiplication. Since `f^k(x) mod 3^j` depends
only on `x mod 3^(k+j)`, the digits that can no longer matter are dropped on the way. The theorem in `H7271031.v` has the
computation as a premise, and the claim file carries it out (about 50 minutes, 1.2 GB of RAM).

**What is checked.** A dedicated file is not trusted to state the claim. `scripts/gen_special.py` renders a separate claim
file per machine from `certs/special/index.tsv`; it requires the dedicated file without importing it, states
`halts (TM_from_str "...") c0` with the framework's definitions and prints the assumptions. `scripts/check_log.py`
accepts only this form, and no axiom. If the row says `compute`, the theorem may have one premise `<computation> = true`, which
the claim file proves by running the computation in Coq.
