#!/usr/bin/env bash
# build.sh [--static] [OUTDIR]: build bpf, certsim, pfparams and bouncer7 into OUTDIR (default tools/bouncers/bin) and print
# their sha256. Flags are those of the binaries used in the bouncer run (see README.md in this directory).
#   bpf      gcc -O3 -march=x86-64-v3 -pthread   (needs a CPU with AVX2/BMI2 at run time)
#   certsim  gcc -O2
#   pfparams gcc -O2 (prefix parameters m k nl nr of the BouncersPF checker; not used in the bouncer run)
#   bouncer7 cargo build --release --locked with the toolchain pinned in bouncer7/rust-toolchain.toml
#            (nightly-2026-07-20; with rustup, `cargo` picks it up automatically)
# --static also builds bpf.static and certsim.static (same sources and flags plus -static), the copies used on hosts
# with an older glibc. bouncer7 is never linked statically.
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
STATIC=0
[ "${1:-}" = --static ] && { STATIC=1; shift; }
O=${1:-$H/bin}
mkdir -p "$O"
CC=gcc   # the run used GCC 15.3; other compilers give other binaries (same output)
"$CC" -O3 -march=x86-64-v3 -pthread -o "$O/bpf" "$H/bpf.c"
"$CC" -O2 -o "$O/certsim" "$H/certsim.c"
"$CC" -O2 -o "$O/pfparams" "$H/pfparams.c"
if [ $STATIC = 1 ]; then
  "$CC" -O3 -march=x86-64-v3 -pthread -static -o "$O/bpf.static" "$H/bpf.c"
  "$CC" -O2 -static -o "$O/certsim.static" "$H/certsim.c"
fi
(cd "$H/bouncer7" && cargo build --release --locked)
cp "$H/bouncer7/target/release/bouncer7" "$O/bouncer7"
(cd "$O" && sha256sum bpf certsim pfparams bouncer7 $( [ $STATIC = 1 ] && echo bpf.static certsim.static ))
