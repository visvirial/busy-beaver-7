# BB(7) services on host_c (systemd user units, since 2026-12-01)

Unit files are in ~/.config/systemd/user/. Linger=yes, so they start at boot without a login.

| unit | what it runs | log |
|---|---|---|
| bb7-coqfeed | m2/coq/coqfeed.sh (Coq feeder for host_a/host_b/vast1/vast2) | m2/coq/feed.log, feed.out |
| bb7-pubsync | m2/coq/pubsync.sh (public repo sync every 6 h; CPUs 0-1) | m2/coq/pubsync.log |
| bb7-vastguard | m2/coq/vast_guard.sh (Vast CPU hosts: hard stop and spend cap) | m2/coq/vast_hosts/guard.log |
| bb7-gpuwatchdog | m2/vast/watchdog.sh -> driver.py (Vast 4090s, M2) | m2/vast/logs/driver.log |
| bb7-ext | m2/ext/ext.py (long halting search on the handed-off 4090s) | m2/ext/logs/ext.log |
| bb7-gpu-hardstop.timer | destroys the 3 Vast 4090s at 2026-12-02 06:45 (Persistent: runs at boot if missed) | m2/vast/logs/hardstop_timer.log |

- Restart=on-abnormal: a unit is restarted after a crash or kill signal, but not after a normal exit.
  A normal exit includes finishing the work or a deliberate error exit.
- Status: `systemctl --user status 'bb7-*'`
- Stop: `systemctl --user stop bb7-<name>`. The scripts' own STOP files still work.
- When a job is finished, `systemctl --user disable bb7-<name>` so it does not start again at boot.
- Paths are relative to $WORK/tools_bb7.
| bb7-sync-results.timer | $WORK/sync_results.sh every 6 h (00:30, 06:30, ...): copy results/sources of m2, m3 to $SYNC | sync_results.log / .changes |
| bb7-renice | $WORK/renice/renice_jobs.sh: keeps run-*.scope, bb7-* and Claude CLI descendants at nice 19 / idle I/O | - |

## bb7-host_c-slots-restore.timer (added 2026-12-02)
- Full use of host_c was allowed for 12/02–12/04. host_c was added to M3 (hosts.conf, 22 S3 slots, base $WORK/m3host_c).
- At 2026-12-04 21:00 this timer writes 8 to m3host_c/slots.s3 and slots.s4 (back to the normal 8-thread limit). Running jobs finish; hostd re-reads the slot files every loop.

## bb7-ext-host_c.service + bb7-ext-host_c-stop.timer (added 2026-12-02)
- Use of the host_c GPU was allowed for the same period. gpulin (built on host_c from host_a's gpulin.cu md5 755907c0, nvcc 12.4 -O3 sm_86; 80/80 known halters reproduced) runs the M2-ext 2^34 search on $WORK/ext_host_c/sample.txt (409,600 residual machines, seed bb7extr, disjoint from the host_a and Vast samples under LC_ALL=C).
- The 384 duplicate machines between the host_a and Vast samples were most likely caused by comm without LC_ALL=C in host_a_ext.sh.
- Stop timer: 2026-12-04 21:00 touches ext_host_c/STOP. Post-processing: copy ext_host_c/chunks/chunk_*.tsv to tools_bb7/m2/ext/out/host_c/ and rerun post_ext.sh.
