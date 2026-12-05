#!/bin/bash
# Run bouncer7 (L settings) one machine at a time. Arguments: input list, output tsv
B=$WORK/tools_bb7/m3/bouncer/port/bouncer7/target/release/bouncer7
while read tm; do echo $tm > /dev/shm/c_$$.txt
 systemd-run --user --scope -q -p MemoryMax=4G -p MemorySwapMax=0 $B --time-limit 1000000000 --space-limit 1048576 --max-record-mb 2048 --threads 1 --certs /dev/shm/c_$$.certs /dev/shm/c_$$.txt /dev/shm/c_$$.tsv 2>/dev/null
 tail -1 /dev/shm/c_$$.tsv >> $2; cat /dev/shm/c_$$.certs >> $2.certs
done < $1; rm -f /dev/shm/c_$$.*
