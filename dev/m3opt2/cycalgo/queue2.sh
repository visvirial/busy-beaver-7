#!/bin/bash
# queue2.sh: overflow-checks/debug-assertions build of b7ca -> bin/bouncer7.ca4ovf, then check2 full + r1 check full with it
set -uo pipefail
C=$TMPWORK/m3opt2/cycalgo; B=$TMPWORK/m3opt2/base; TC=$TMPWORK/m3opt2/toolchain
rm -rf $C/b7ovf; cp -r $C/b7ca $C/b7ovf; rm -rf $C/b7ovf/target
cd $C/b7ovf && PATH=$TC/bin:$PATH CARGO_HOME=$B/cargohome RUSTUP_TOOLCHAIN= CARGO_PROFILE_RELEASE_OVERFLOW_CHECKS=true CARGO_PROFILE_RELEASE_DEBUG_ASSERTIONS=true \
  systemd-run --user --scope -q -p MemoryMax=16G -p MemorySwapMax=0 nice -n 19 $TC/bin/cargo build --release --locked --offline -j 1 > build.log 2>&1 || { echo build failed; exit 1; }
cp target/release/bouncer7 $C/bin/bouncer7.ca4ovf; echo "overflow panic sites: $(objdump -d $C/bin/bouncer7.ca4ovf | grep -c 'panic_const_add_overflow\|panic_const_sub_overflow\|panic_const_mul_overflow')"
cd $B
echo "== $(date +%T) check2 full ovf"; OUT=$C/runs/check2-full-ca4ovf ./check2.sh $C/bin/bouncer7.ca4ovf full 2>&1 | tail -3
echo "== $(date +%T) r1 check full ovf"; TH=1 OUT=$C/runs/check-full-ca4ovf r1harness/check.sh - $C/bin/bouncer7.ca4ovf full 2>&1 | tail -6
echo "== $(date +%T) done"
