#!/bin/bash
cd $WORK/pubrepo-bitpack
export PATH=$HOME/.opam/bb/bin:$PATH BUSYCOQ=$WORK/busycoq_pin COQC=$WORK/bitpack_sw_host_c/coqc_timed COQDEP=$HOME/.opam/bb/bin/coqdep
date +%s > $WORK/bitpack_sw_host_c/run3.start
scripts/build.sh -j 2 --reuse-lib $(ls coq/proofs/b008/*.v coq/proofs/b016/*.v coq/proofs/b126/*.v)
echo "RC $?"
cp _build/summary.tsv $WORK/bitpack_sw_host_c/summary3.tsv
date +%s > $WORK/bitpack_sw_host_c/run3.end
