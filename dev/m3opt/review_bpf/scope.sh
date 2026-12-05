#!/bin/bash
# run a command at nice 19 in a memory-capped user scope
exec systemd-run --user --scope -q -p MemoryMax=8G -p MemorySwapMax=0 nice -n 19 "$@"
