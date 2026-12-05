COQC ?= $(HOME)/.opam/bb/bin/coqc
SRC = LibTactics Helper Eqb HashTable TM Compute Flip DirectedCompute Subtape Bouncers Pigeonhole Permute Enumerate Individual BB72 Individual72 BouncersVM BouncersVM72 BouncersVMT72
all: $(addsuffix .vo,$(SRC))
%.vo: %.v
	$(COQC) -Q . BusyCoq $<
include deps.mk
