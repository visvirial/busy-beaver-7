#!/bin/bash
# Install Coq 8.20.1 (OCaml 4.14.2) under /root/.opam in an ubuntu:24.04 container. Log: /root/coq_setup.log
set -e
exec > /root/coq_setup.log 2>&1
date
export DEBIAN_FRONTEND=noninteractive OPAMYES=1 OPAMROOTISOK=1
apt-get install -y -q opam build-essential m4 pkg-config libgmp-dev git unzip bubblewrap time >/dev/null
opam init --bare --disable-sandboxing -n
opam switch create bb ocaml-base-compiler.4.14.2 -j "$(( $(cut -d' ' -f1 /sys/fs/cgroup/cpu.max) / 100000 ))"
opam install -y -j 16 --switch bb coq.8.20.1
/root/.opam/bb/bin/coqc --version
date
echo SETUP_DONE
