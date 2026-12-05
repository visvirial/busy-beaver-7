# wiki_search.py QUERYFILE: MediaWiki full-text search (wiki.bbchallenge.org api.php, exact phrase) for each TM; prints tm, totalhits, titles
import json,sys,urllib.request,urllib.parse,time
for line in open(sys.argv[1]):
    tm=line.split()[0]
    u="https://wiki.bbchallenge.org/w/api.php?action=query&list=search&srwhat=text&format=json&srlimit=10&srsearch="+urllib.parse.quote('"'+tm+'"')
    d=json.load(urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"bb-research-client"})))
    hits=[h["title"] for h in d.get("query",{}).get("search",[])]
    print(tm, d.get("query",{}).get("searchinfo",{}).get("totalhits"), "|".join(hits), sep="\t", flush=True)
    time.sleep(0.5)
