#!/bin/bash
# status.sh [--full] [--mode s3|s4]  -- watcher hook. Last line: "STATUS: RUNNING|DONE|FAILED|STOPPED|IDLE ...".
#   Exit code: 0 RUNNING, 10 DONE, 20 FAILED, 30 IDLE/STOPPED.   RUNDIR = $M3RUN (default: this directory)
H=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" = --full ]; then shift; exec python3 "$H/m3.py" --rundir "${M3RUN:-$H}" status --exit-code "$@"; fi
exec python3 "$H/m3.py" --rundir "${M3RUN:-$H}" status --brief --exit-code "$@"
