#!/bin/bash
# par.sh PROG TMFILE OUT ARGS... : run PROG ARGS on TMFILE split into 16 parts
prog=$1; f=$2; out=$3; shift 3; t=$(mktemp -d -p .)
split -n l/16 -d $f $t/p_
for p in $t/p_??; do ./$prog "$@" < $p > $p.out & done; wait
cat $t/p_??.out > $out; rm -r $t
