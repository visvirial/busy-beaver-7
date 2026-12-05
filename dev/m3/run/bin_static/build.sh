#!/bin/bash
# build.sh -- static builds of bpf and certsim for container hosts (2026-12-04).
#   Why: host_c's dynamic bpf/certsim (gcc 15.3, glibc 2.44 headers) need GLIBC_2.38 (__isoc23_strtol/__isoc23_sscanf);
#   coqorg/coq:8.20.1 is Debian 12 (glibc 2.36) -> "version GLIBC_2.38 not found". Same source and flags as the pinned
#   dynamic binaries (bpf: gcc -O3 -march=x86-64-v3 -pthread reproduces sha256 0a7f9767..., certsim: gcc -O2 reproduces
#   143faa6b...), plus -static. The build is bit-reproducible on host_c; m3.py pins the sha256 (SHA_STATIC).
#   bpf needs BMI2 (x86-64-v3); m3bench.sh checks the flag on the host.
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); M3=$(cd "$H/../.." && pwd)
gcc -O3 -march=x86-64-v3 -pthread -static -o "$H/bpf" "$M3/gpu/proto/bpf.c"
gcc -O2 -static -o "$H/certsim" "$M3/bouncer/measure/sim/certsim.c"
sha256sum "$H/bpf" "$H/certsim"
