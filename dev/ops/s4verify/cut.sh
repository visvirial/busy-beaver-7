#!/bin/bash
# cut.sh K DIR : once K proof files have started in DIR (build.sh logs), stop build.sh's xargs from starting more.
# Running coqc processes finish normally; their rows still reach summary.tsv. Writes DIR/CUT.
K=$1; D=$2
while true; do
  n=$(find $D/repo/_build/logs/bouncers -name '*.log' 2>/dev/null | wc -l)
  if [ "$n" -ge "$K" ]; then
    for p in $(pgrep -x xargs); do
      case "$(readlink /proc/$p/cwd)" in *bbverify*) grep -qa 'one "$1"' /proc/$p/cmdline && kill $p && echo "$(date -u +%FT%TZ) cut at $n (K=$K), xargs $p stopped" >> $D/CUT;; esac
    done
    exit 0
  fi
  [ -e $D/DONE ] && exit 0
  sleep 3
done
