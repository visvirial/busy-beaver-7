#!/usr/bin/env python3
"""akash.py: minimal Akash Console API client for the M3 benchmark (key from ~/.config/akash/api_key, never printed).
  akash.py balance
  akash.py create CPU MEM_GB DISK_GB MAXPRICE_UACT_PER_BLOCK [name]  -> prints dseq
  akash.py bids DSEQ            -> provider, price (uact/block and $/h), cpu info
  akash.py lease DSEQ PROVIDER  -> create the lease
  akash.py status DSEQ          -> lease state, forwarded ports (host:port for ssh)
  akash.py list                 -> active deployments
akash.py rawlease DSEQ        -> lease JSON (provider addresses)
  akash.py close DSEQ           -> close the deployment (stops billing)"""
import json, os, sys, urllib.request
API = "https://console-api.akash.network"
KEY = open(os.path.expanduser("~/.config/akash/api_key")).read().strip()
HERE = os.path.dirname(os.path.abspath(__file__))
def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, headers={"x-api-key": KEY, "content-type": "application/json", "user-agent": "curl/8.5.0"},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req, timeout=60) as r: return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"HTTP {e.code}: {e.read().decode()[:800]}")
BLOCKS_PER_H = 3600 / 6.1
def main(a):
    c = a[0]
    if c == "balance":
        u = call("GET", "/v1/user/me")["data"]["id"]
        for w in call("GET", f"/v1/wallets?userId={u}")["data"]:
            print("credit %.2f USD-equivalent (%s)" % (w["creditAmount"] / 1e6, w["denom"]))
    elif c == "create":
        cpu, mem, disk, mp = a[1:5]
        sdl = open(f"{HERE}/bench.sdl.tmpl").read().replace("@CPU@", cpu).replace("@MEM@", mem).replace("@DISK@", disk).replace("@MAXPRICE@", mp)
        d = call("POST", "/v1/deployments", {"data": {"sdl": sdl, "name": a[5] if len(a) > 5 else "m3bench"}})["data"]
        print(json.dumps({k: v for k, v in d.items() if k in ("dseq",)}))
    elif c == "bids":
        for b in call("GET", f"/v1/bids?dseq={a[1]}")["data"]:
            bb = b.get("bid", b); p = bb.get("price", {}); bid = bb.get("id", bb.get("bid_id", {}))
            amt = float(p.get("amount", 0))
            print("%-46s %s %8.2f %s/block = $%.3f/h  state=%s" % (bid.get("provider"), bid.get("gseq"), amt, p.get("denom"), amt * BLOCKS_PER_H / 1e6, bb.get("state")))
    elif c == "lease":
        bids = call("GET", f"/v1/bids?dseq={a[1]}")["data"]
        for b in bids:
            bb = b.get("bid", b); bid = bb.get("id", bb.get("bid_id", {}))
            if bid.get("provider") == a[2]:
                r = call("POST", "/v1/leases", {"leases": [{"dseq": a[1], "gseq": bid["gseq"], "oseq": bid["oseq"], "provider": a[2]}]})
                print(json.dumps(r)[:600]); return
        sys.exit("no such bid")
    elif c == "status":
        d = call("GET", f"/v1/deployments/{a[1]}")["data"]
        print(json.dumps(d.get("deployment", {}).get("state")), json.dumps(d.get("escrow_account", {}).get("state", {}))[:300])
        for l in d.get("leases", []):
            st = l.get("status") or {}
            print("lease", l.get("state"), json.dumps(st.get("forwarded_ports", {}))[:600], json.dumps(st.get("services", {}))[:400])
    elif c == "rawlease":  # lease JSON (provider addresses) for join.sh's blacklist check
        print(json.dumps(call("GET", f"/v1/deployments/{a[1]}")["data"].get("leases", [])))
    elif c == "list":
        for x in call("GET", "/v1/deployments?limit=50")["data"]["deployments"]:
            print(json.dumps(x)[:300])
    elif c == "close":
        print(json.dumps(call("DELETE", f"/v1/deployments/{a[1]}"))[:300])
    else:
        print(__doc__)
main(sys.argv[1:] or ["help"])
