#!/bin/bash
# vstat.sh: status of the Coq vast instances (label m2coq) without printing any key
vastai show instances --raw 2>/dev/null | python3 -c '
import json,sys
for i in json.load(sys.stdin):
  if i.get("label")=="m2coq":
    print(i["id"], i.get("actual_status"), (i.get("status_msg") or "")[:80].replace("\n"," "), i.get("ssh_host"), i.get("ssh_port"), i.get("public_ipaddr"), (i.get("ports") or {}).get("22/tcp"), round(i.get("dph_total"),4), i.get("cpu_cores_effective"), i.get("cpu_ram"), i.get("gpu_name"), i.get("num_gpus"), i.get("start_date"))'
