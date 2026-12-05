#!/usr/bin/env python3
# lines_by_fn.py LINES.txt SRC.rs [TOP]: aggregate self Ir of callgrind_annotate --auto annotations of SRC by enclosing fn,
# and list the hottest lines.
import sys, re, collections
txt = open(sys.argv[1]).read().split('\n'); src = open(sys.argv[2]).read().split('\n'); name = sys.argv[2].split('/')[-1]
top = int(sys.argv[3]) if len(sys.argv) > 3 else 25
fns = [(i, m.group(1)) for i, l in enumerate(src, 1) if (m := re.match(r'\s*(?:pub )?(?:unsafe )?fn (\w+)', l))]
def fn_of(n):
    r = '?'
    for i, f in fns:
        if i <= n: r = f
    return r
cost = collections.Counter(); lines = collections.Counter(); inside = False; ln = None; tot = 0
for l in txt:
    if l.startswith('-- Auto-annotated source:'): inside = l.strip().endswith(name); ln = None; continue
    if not inside: continue
    m = re.match(r'-- line (\d+) -+', l)
    if m: ln = int(m.group(1)); continue
    if ln is None: continue
    m = re.match(r'\s*([0-9,]+|\.) (\(\s*[0-9.]+%\))?\s*(.*)$', l)
    if not m or m.group(3).startswith('=>') or m.group(3).startswith('<counts'): continue
    if m.group(1) != '.':
        c = int(m.group(1).replace(',', '')); cost[fn_of(ln)] += c; lines[ln] += c; tot += c
    ln += 1
print('self Ir by enclosing fn:')
for f, c in cost.most_common(top): print(f'{c:16,d}  {f}')
print(f'{tot:16,d}  total annotated in {name}\nhottest lines:')
for n, c in lines.most_common(top): print(f'{c:16,d}  {n:5d} [{fn_of(n)}] {src[n-1].strip()[:90]}')
