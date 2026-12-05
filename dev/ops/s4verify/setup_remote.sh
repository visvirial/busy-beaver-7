#!/bin/bash
# setup_remote.sh: rebuild the verification tree on an Akash host from GitHub + delta.tar; print the tree hash
set -e
rm -rf /root/bbverify; mkdir -p /root/bbverify && cd /root/bbverify
git clone -q https://github.com/visvirial/busy-beaver-7 repo && git -C repo checkout -q a742cf7c
rm -rf repo/busycoq && git clone -q https://github.com/ccz181078/busycoq repo/busycoq && git -C repo/busycoq checkout -q d7ff927
tar xf /root/delta.tar -C repo && mv repo/run_host.sh repo/coqc-rss repo/list_*.txt . && rm /root/delta.tar
cd /root/bbverify && find repo -type f ! -path '*/.git/*' ! -name .git -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum
