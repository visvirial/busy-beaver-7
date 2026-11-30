#!/usr/bin/env bash
# check_private.sh [ROOT]: fail if the tracked files (outside the busycoq submodule) contain an absolute home or
# mount path, a private host name (*.lan, *.local, *.home, *.internal, *.localdomain) or a private IPv4 address.
# The patterns are generic on purpose; the maintainer's export (scripts/export_results.sh --forbid) adds its own.
set -euo pipefail
ROOT=${1:-$(cd "$(dirname "$0")/../.." && pwd)}
cd "$ROOT"
PATS=(
  '(/home|/Users|/mnt|/media|/scratch)/[A-Za-z0-9_.-]+'
  '[A-Za-z]:\\Users\\'
  '\b[A-Za-z0-9-]+\.(lan|local|home|internal|localdomain)\b'
  '\b(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\.[0-9]{1,3}\b'
)
n=$(git ls-files | wc -l) && [ "$n" -gt 0 ] || { echo "check_private: no tracked files (not a git checkout?)"; exit 2; }
bad=0
for p in "${PATS[@]}"; do
  rc=0; hits=$(git grep -nIE -e "$p" -- . ':!busycoq' ':!scripts/ci/check_private.sh') || rc=$?
  case $rc in
    0) echo "check_private: pattern $p matches:"; echo "$hits" | head -20; bad=1 ;;
    1) ;;
    *) echo "check_private: git grep failed (exit $rc)"; exit 2 ;;
  esac
done
[ $bad = 0 ] && echo "check_private: OK ($n tracked files)"
exit $bad
