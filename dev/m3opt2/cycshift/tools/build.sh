#!/bin/bash
# build.sh CRATE OUT [JOBS]: like ../base/tools/build.sh, without the global sccache wrapper (it hung on host_a); shows errors.
set -euo pipefail
B=$TMPWORK/m3opt2/base
TC=$TMPWORK/m3opt2/toolchain
C=$(readlink -f "$1"); O=$(readlink -m "$2"); J=${3:-1}
export PATH=$TC/bin:$PATH CARGO_HOME=$B/cargohome RUSTUP_TOOLCHAIN= CARGO_BUILD_RUSTC_WRAPPER= RUSTC_WRAPPER=
cd "$C"
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 \
  $TC/bin/cargo build --release --locked --offline -j "$J" > build.log 2>&1 || { grep -E -A12 "^error" build.log | head -60; exit 1; }
grep -E -A8 "^warning" build.log | grep -v -E "array-init|unused_dep" | head -30 || true
mkdir -p "$(dirname "$O")"; cp target/release/bouncer7 "$O"; sha256sum "$O"
