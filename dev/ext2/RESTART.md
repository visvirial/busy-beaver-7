# M2-ext2 restart procedure (e.g. after host_c reboots)

One line that restarts the driver (collect, guard, destroy) and the sequential re-simulation of newly found halting machines:

    cd $TMPWORK/ext2 && setsid nohup systemd-run --user --scope -q -p MemoryMax=2G -p MemorySwapMax=0 nice -n 19 python3 ext2.py >> logs/ext2.out 2>&1 < /dev/null & cd $TMPWORK/ext2 && [ -e DONE ] || setsid nohup systemd-run --user --scope -q -p MemoryMax=14G -p MemorySwapMax=0 nice -n 19 bash presim_loop.sh >> logs/presim_loop.log 2>&1 < /dev/null &

Also restart the watcher (restarts ext2.py within 10 minutes if it dies): `cd $TMPWORK/ext2 && setsid nohup systemd-run --user --scope -q -p MemoryMax=200M nice -n 19 bash watch.sh >> logs/watch.log 2>&1 < /dev/null &`

- ext2.py resumes from state.json and reconnects to the running Vast instances (label m2ext2) and to gpulin on host_a. Chunks already fetched are in out/ and are not lost. A second instance is prevented by .ext2.lock.
- If DONE exists but post-processing has not finished (no POST_DONE): `cd $TMPWORK/ext2 && setsid nohup bash post_ext2.sh >> logs/post_ext2.out 2>&1 < /dev/null &`
- The vastai CLI reads ~/.config/vastai/vast_api_key, but the key is in ~/.config/vastai/api_key, so ext2.py passes it in the environment variable VAST_API_KEY (to use vastai by hand: `VAST_API_KEY=$(cat ~/.config/vastai/api_key) vastai show instances`).
- The host_a side runs independently of host_c ($SCRATCH/bb7m2/ext/host_a2, stop: `ssh host_a touch $SCRATCH/bb7m2/ext/host_a2/STOP`).
