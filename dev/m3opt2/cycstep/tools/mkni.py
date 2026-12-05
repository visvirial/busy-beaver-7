#!/usr/bin/env python3
# mkni.py: copy b7/ to b7ni/ with #[inline(never)] on the byte-tape cycle-check functions (callgrind splits)
import re, shutil, os, sys
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
shutil.rmtree(f'{D}/b7ni', ignore_errors=True)
shutil.copytree(f'{D}/b7', f'{D}/b7ni', ignore=shutil.ignore_patterns('target'))
p = f'{D}/b7ni/src/bouncers.rs'; s = open(p).read()
for f in ['fn sym_run(', 'fn step(&mut self, buf: &mut Vec<u8>', 'fn is_special_case_of(&self, init_t', 'fn new(tm: &TM, tape: &[Segment']:
    i = s.index(f); j = s.rindex('\n', 0, i) + 1
    s = s[:j] + '    #[inline(never)]\n' + s[j:]
s = s.replace('#[inline]\nfn bt_run_slice', '#[inline(never)]\nfn bt_run_slice')
open(p, 'w').write(s)
