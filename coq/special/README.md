# Dedicated proofs

Machines that no decider or accelerated checker reaches, each with its own Coq proof. The files are named after the line
of the machine in the list of 100,000 open machines in which it was found.

| file | machine | halts after | idea |
|---|---|---|---|
| `H72839.v` | `1RB1LE_1LC1LB_0RD1RC_1LA1RD_---1LF_0RG0LA_1LA1RG` | 6,917,634,606,628,237,781 steps | rule for a block of repeated words, blocks of ones that grow by 4/3 |
| `H60345.v` | `1RB1LA_1RC0LB_0RD1LC_1RE1RD_1LE1RF_---0RG_1LG1RA` | 15,893,909,777,592,948 steps | substitution rule on words (`SubstHalt72.v`) |
| `H81447.v` | `1RB1RA_0RC1RB_1LC1RD_1RE1LD_1RF0LE_0RA0RG_---0RE` | about 8.6 \* 10^31 steps | substitution rule on words (`SubstHalt72.v`) |
| `H5687.v` | `1RB---_1LC1RE_1RG0LD_1RA1LE_1LF0RF_1RG0LB_0RD0RC` | about 5.8 \* 10^344 steps | seven windows and three rules with binary exponents |

ctpoyo found these four halters, their step counts and the rules (bbchallenge Discord, #bb7, 2026-12-26; the analysis of
`H72839` was made with GPT-6.3 Astra). The Coq proofs were written here. Coq proves only that the machines halt; the
exact step counts are in `certs/special/index.tsv` and were confirmed by a separate program, not by Coq.

`H60345.v`, `H81447.v` and `H5687.v` use `coq/framework/SubstHalt72.v`: finite windows are checked by computation, the
rules follow by induction, and a verified simulator with binary exponents runs the machine to its halt.

**What is checked.** A dedicated file is not trusted to state the claim. `scripts/gen_special.py` renders a separate claim
file per machine from `certs/special/index.tsv`; it requires the dedicated file without importing it, states
`halts (TM_from_str "...") c0` with the framework's definitions and prints the assumptions. `scripts/check_log.py`
accepts only this form, and no axiom.
