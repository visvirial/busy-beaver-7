#!/bin/bash
# build.sh CRATE OUT: release build on host_a (nightly-2026-11-26 copy, vendored crates, 1 job, nice 19, scope)
set -uo pipefail
TC=$TMPWORK/m3opt2/toolchain
cd "$(dirname "$(readlink -f "$0")")/$1" || exit 1
PATH=$TC/bin:$PATH CARGO_HOME=$TMPWORK/m3opt2/base/cargohome RUSTUP_TOOLCHAIN= systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 $TC/bin/cargo build --release --locked --offline -j 1 > build.log 2>&1
rc=$?; grep -B3 -A14 "^error\|^warning: unused var\|^warning: unused im" build.log | head -60
[ $rc = 0 ] && mkdir -p ../bin && cp target/release/bouncer7 "../bin/$2" && sha256sum "../bin/$2"
exit $rc
