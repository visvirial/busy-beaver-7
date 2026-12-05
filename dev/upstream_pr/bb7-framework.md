# Title

Add 7-state instances BB72, Individual72 and TC72

# Base

`BB6` (at `011f8d6`), head branch `bb7-framework`, 1 commit.

# Body

This PR adds three files that instantiate the existing generic development for 7-state, 2-symbol machines, in the same way `BB62.v`, `Individual62.v` and `TC62.v` do for 6 states:

- `verify/BB72.v`: the `Ctx` module `BB72` with states `A`..`G`.
- `verify/Individual72.v`: `Module Individual72 := Individual BB72`, plus the same notations, tactics and `TM_from_str` / `TM_to_str` as `Individual62.v`.
- `verify/TC72.v`: `Module TC72 := TC BB72`, the translated-cycler decider of `TC.v` for 7 states.

Apart from one line added to `verify/Makefile`, no existing file is changed.

## Why

[visvirial/busy-beaver-7](https://github.com/visvirial/busy-beaver-7) proves that BB(7) holdout machines found to be cyclers or translated cyclers do not halt, with lemmas of the form

```coq
Lemma nonhalt: ~halts (TM_from_str "1RB0RA_1LC1RB_1LF1LD_1LE0LC_1RB1LG_1RA1LC_0LC---") c0.
Proof. apply (decide_TC_spec _ [([8389481%N],O)]). vm_cast_no_check (eq_refl true). Qed.
```

Today that repository has to carry its own copy of these 7-state files. With this PR, the proofs can be stated against busycoq itself.

## How the files were derived

Each file is a copy of its 6-state counterpart with the 7th state `G` added. `diff BB62.v BB72.v` and the other two pairs show only these changes:

- `BB72.v`: header comment (6 -> 7 states); `Inductive state` gets `| G`; module name `BB62` -> `BB72`; `q_eqb` gets `G,G`; `q_hash G = hv7` (already defined in `HashTable.v`); `all_qs` gets `G`.
- `Individual72.v`: `BB62`/`Individual62` -> `BB72`/`Individual72`; the `{{G}}>` and `<{{G}}` notations; `"G"` in `Q_from_char` and `Q_to_str`; a 7th group in `TM_from_str` and `TM_to_str`.
- `TC72.v`: `Individual62`/`BB62`/`TC62` -> `Individual72`/`BB72`/`TC72`.

Nothing else differs. The files depend only on files already in `BB6`.

The three files are added to `ALLVFILES` in `verify/Makefile`, right after the 6-state line, so `make` builds them (checked with `make -f Makefile.coq TC72.vo`).

## Testing

Rocq/Coq 8.20.1, `coqc -Q . BusyCoq`. I compiled only the new files and their dependencies (LibTactics, Helper, Eqb, HashTable, TM, Compute, Pigeonhole, Flip, Permute, Enumerate, Individual, TC), one file at a time. Each new file takes under 1 s (`BB72.v` 0.5 s, `Individual72.v` 0.9 s, `TC72.v` 0.4 s). Each has the same number of warnings as its 6-state counterpart.

In a separate scratch file (not part of this PR), these lemmas compile:

- `TM_to_str (TM_from_str s) = s` by `vm_compute` for one 7-state machine.
- Two translated cyclers: `1RB0RA_1LC1RB_1LF1LD_1LE0LC_1RB1LG_1RA1LC_0LC---` and `1RB---_1LC0LB_1RD0LB_1RG0LE_1RB1RF_0RC1RA_0RE0RF`. `Qed` takes 2.9 s and 2.8 s.
- One cycler: `1RB0RE_1RC0RG_1RD1LF_1RE---_1LF1RE_0RA0LG_1LA0LF`. `Qed` takes 5.1 s.

The scratch file takes 12 s in total, with a peak RSS of 0.44 GB. In busy-beaver-7, the same three files have been used to check tens of thousands of such lemmas.

## Print Assumptions

None of the new files contains `Admitted`, `admit`, `Axiom`, `Parameter` or `Conjecture`. For each of the three example lemmas, `Print Assumptions` lists only primitive integer declarations and their specification axioms:

```
PrimInt63.sub, PrimInt63.mul, PrimInt63.lsr, PrimInt63.land, PrimInt63.int,
PrimInt63.eqb, PrimInt63.add, Uint63.eqb_refl, Uint63.eqb_correct
```

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01WFyHvs3X8YnCcmNGiqPsw6
