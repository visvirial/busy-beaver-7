# rrba-rs

Rust port of `RRBA72.decide_loop2` and of its driver `tools/rrba/main.ml`, used to decide RRBA stages B, C and D
(certs/README.md). It has the command line, input, output rows and CPU-limit semantics of `rrba72`, so it runs
unchanged under `tools/rrba/run_shard.sh` in place of `bin/rrba72`. How it was validated against `rrba72` and the
OCaml extraction is described in docs/method.md ("Runner of stages B-D").

It is not trusted: every `NONHALT` it reports becomes a Coq lemma checked by `RRBA72` in this repository, and a
wrong rejection only leaves a machine open.

## Build

```sh
tools/rrba-rs/build.sh         # profile-guided build of the run (toolchain nightly-2026-07-20)
tools/rrba-rs/build.sh plain   # cargo build --release, any stable toolchain, no PGO
```

The default build uses the recorded profile `pgo/merged.profdata` and reproduces the binary of the run byte for byte
(sha256 `18042119a1af88e69f045c14329dad5c354a844c0b6cb9d38b0e183c3c91e53f`; checked by rebuilding from a fresh copy of
this directory). No crates are downloaded: the program has no dependencies.

## Files

- `src/`: `main.rs` (driver, as `main.ml`), `decide.rs` (`decide_loop2`), `run0_lit.rs` / `run0_fast.rs` (phase A,
  literal and fast version), `loops.rs` (phases B and C), `check.rs` (phase D), `solve.rs` (phase E), `rule0.rs` /
  `rule2.rs` / `interp.rs` (rule and segment algebra), `tm.rs` (`TM_from_str`), `common.rs` (primitive integer and
  `N` semantics); `sampler.rs` only with the `sampler` feature (profiling aid, not used by the run). Each file names
  the lines of `RRBA.v` it transcribes.
- `pgo/merged.profdata`: the profile of the run (training: 600 `RL` and 400 cascade machines of the stage-A input).
- `.cargo/config.toml`: static linking (`+crt-static`).
