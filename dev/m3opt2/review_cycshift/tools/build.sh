#!/bin/bash
# build.sh CRATE OUT [JOBS] [ovf]: release build of a crate copy (offline, vendored, toolchain nightly-2026-11-26 copy),
#   no sccache wrapper; with 'ovf' also overflow checks + debug assertions (separate target dir).
set -euo pipefail
B=$TMPWORK/m3opt2/base
TC=$TMPWORK/m3opt2/toolchain
C=$(readlink -f "$1"); O=$(readlink -m "$2"); J=${3:-1}; MODE=${4:-}
export PATH=$TC/bin:$PATH CARGO_HOME=$B/cargohome RUSTUP_TOOLCHAIN= CARGO_BUILD_RUSTC_WRAPPER= RUSTC_WRAPPER=
TD=target
if [ "$MODE" = ovf ]; then export CARGO_PROFILE_RELEASE_OVERFLOW_CHECKS=true CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS=true; TD=target-ovf; fi
cd "$C"
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 \
  $TC/bin/cargo build --release --locked --offline -j "$J" --target-dir $TD > build$MODE.log 2>&1 || { grep -E -A12 "^error" build$MODE.log | head -60; exit 1; }
mkdir -p "$(dirname "$O")"; cp $TD/release/bouncer7 "$O"; sha256sum "$O"
