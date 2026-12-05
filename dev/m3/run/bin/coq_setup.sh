#!/bin/bash
# coq_setup.sh -- install Coq 8.20.1 (OCaml 4.14.2) under /root/.opam (switch bb) in an ubuntu:24.04 root container
# (copy of $WORK/akash/coq_setup.sh, 2026-12-04: apt-get update first; -j from cgroup cpu.max or nproc, max 32).
# coqc: /root/.opam/bb/bin/coqc. Log: /root/coq_setup.log (last line SETUP_DONE). Run: setsid nohup bash coq_setup.sh &
set -e
exec > /root/coq_setup.log 2>&1
date
export DEBIAN_FRONTEND=noninteractive OPAMYES=1 OPAMROOTISOK=1
read q p < /sys/fs/cgroup/cpu.max 2>/dev/null || q=max
if [ "${q:-max}" = max ]; then J=$(nproc); else J=$(( q / p )); fi
[ "$J" -gt 32 ] && J=32; [ "$J" -lt 1 ] && J=1
apt-get update -q >/dev/null
apt-get install -y -q opam build-essential m4 pkg-config libgmp-dev git unzip bubblewrap time rsync python3 >/dev/null
opam init --bare --disable-sandboxing -n
opam switch create bb ocaml-base-compiler.4.14.2 -j "$J"
opam install -y -j "$J" --switch bb coq.8.20.1
/root/.opam/bb/bin/coqc --version
date
echo SETUP_DONE
