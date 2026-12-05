#!/bin/bash
# ce.sh: bouncer7.cycshift with BOUNCER7_CHECKENUM=1 (per-shift-rule cross-check vs step_ref + reference check_cycle)
exec env BOUNCER7_CHECKENUM=1 $TMPWORK/m3opt2/cycshift/bin/bouncer7.cycshift "$@"
