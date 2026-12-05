# Deterministic shuffle key: prints "<md5(seed:line)[:16]>\t<line>" for each stdin line.
import sys, hashlib
seed = sys.argv[1].encode()
out = sys.stdout.write
for line in sys.stdin:
    s = line.rstrip('\n')
    out(hashlib.md5(seed + b':' + s.encode()).hexdigest()[:16] + '\t' + s + '\n')
