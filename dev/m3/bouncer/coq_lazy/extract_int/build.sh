#!/bin/bash
# build the int-nat extraction variant (run inside an 8G scope)
set -e
cd "$(dirname "$0")"; export PATH=$HOME/.opam/bb/bin:$PATH
coqc -Q ../../../coq/build BusyCoq Extraction72int.v
ocamlfind ocamlopt -O3 -package str,unix -linkpkg uint63.ml bext.mli bext.ml main.ml -o bverify_int 2>&1 || \
ocamlfind ocamlopt -package str,unix -linkpkg uint63.ml bext.mli bext.ml main.ml -o bverify_int
