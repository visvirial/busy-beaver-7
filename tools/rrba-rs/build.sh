#!/usr/bin/env bash
# build.sh [plain]: build rrba-rs (static glibc binary, generic x86-64).
#   default: the profile-guided build used for RRBA stages B-D. Needs the toolchain nightly-2026-07-20
#            (`rustup toolchain install nightly-2026-07-20`) and uses the recorded profile pgo/merged.profdata, so the
#            result is byte-identical to the binary of the run (sha256 18042119a1af88e69f045c14329dad5c354a844c0b6cb9d38b0e183c3c91e53f).
#   plain:   `cargo build --release` with any recent stable toolchain; same code without PGO (about 25-30% slower).
# Output: target/x86_64-unknown-linux-gnu/release/rrba-rs (default) or target/release/rrba-rs (plain).
# To use it with tools/rrba/run_shard.sh, copy it as <dir>/rrba72 and set BIN=<dir>.
set -euo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = plain ]; then cargo build --release; exit; fi
T=x86_64-unknown-linux-gnu
RUSTFLAGS="-C target-feature=+crt-static -Cprofile-use=$PWD/pgo/merged.profdata" \
  cargo +nightly-2026-07-20 build --release --target $T --target-dir target
sha256sum target/$T/release/rrba-rs
