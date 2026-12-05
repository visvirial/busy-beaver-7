VS := $(wildcard *.v)
all: $(VS:.v=.vo)
%.vo: %.v
	$HOME/.opam/bb/bin/coqc -q -noglob -Q . BusyCoq $< > $@.log 2>&1 || { cat $@.log; exit 1; }
include .deps
