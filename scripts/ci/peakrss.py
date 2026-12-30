#!/usr/bin/env python3
"""peakrss.py OUT CMD [ARG ...]: run CMD and write the peak memory of its largest process (MB) to OUT.

The exit status is that of CMD (128 + n if signal n ended it), and its input and output are untouched, so scripts/build.sh
can put it in front of coqc. The number is information only: no check depends on it. /usr/bin/time does the same, but the
coqorg/coq image does not have it."""
import resource, subprocess, sys

rc = subprocess.call(sys.argv[2:])
try:
    with open(sys.argv[1], 'w') as f:                       # ru_maxrss is in KB on Linux
        f.write('%d\n' % round(resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss / 1024))
except OSError as e:
    print('peakrss.py: %s' % e, file=sys.stderr)
sys.exit(rc if rc >= 0 else 128 - rc)
