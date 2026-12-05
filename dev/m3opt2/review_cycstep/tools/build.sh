#!/bin/bash
# build.sh CRATE_DIR OUT_BIN [JOBS] [PROFILE]: build bouncer7 crate with nightly-2026-11-26 (copied to ../toolchain),
# vendored crates, on host_a; nice 19 in a memory-capped scope. PROFILE=release (default) or a cargo profile name.
set -euo pipefail
B=$TMPWORK/m3opt2/review_cycstep
TC=$TMPWORK/m3opt2/toolchain
C=$(readlink -f "$1"); O=$(readlink -m "$2"); J=${3:-1}; P=${4:-release}
export PATH=$TC/bin:$PATH CARGO_HOME=$B/cargohome RUSTUP_TOOLCHAIN=
cd "$C"
systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 \
  $TC/bin/cargo build --profile "$P" --locked --offline -j "$J" 2>&1 | tail -3
d=$P; [ "$P" = dev ] && d=debug
mkdir -p "$(dirname "$O")"; cp target/$d/bouncer7 "$O"; sha256sum "$O"
