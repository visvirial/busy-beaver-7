#!/usr/bin/env python3
"""Filter `vastai search offers --raw` JSON on stdin: drop machines listed in $WORK/vast_blacklist.tsv.
usage: vastai search offers '<query>' --raw | python3 $WORK/vast_filter_offers.py > offers.json"""
import json, sys, os
bl = set()
for l in open(os.path.expanduser('$WORK/vast_blacklist.tsv')):
    if l.strip() and not l.startswith('#'): bl.add(int(l.split('\t')[0]))
offers = json.load(sys.stdin)
keep = [o for o in offers if int(o.get('machine_id', -1)) not in bl]
sys.stderr.write('vast_filter_offers: %d offers, %d dropped (blacklist)\n' % (len(offers), len(offers) - len(keep)))
json.dump(keep, sys.stdout)
