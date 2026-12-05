#!/bin/bash
# negative-test wrapper: runs baseline bouncer7, then corrupts the first certificate line (n1 + 1)
D=$(dirname "$(readlink -f "$0")")/..
"$D/bin/bouncer7" "$@" || exit $?
prev=""; for a in "$@"; do [ "$prev" = --certs ] && c=$a; prev=$a; done
[ -s "$c" ] && awk 'NR==1{$4=$4+1} {print}' "$c" > "$c.m" && mv "$c.m" "$c"
