import re,html,sys,urllib.request
def ls(fid,depth=0):
    s=urllib.request.urlopen("https://drive.google.com/embeddedfolderview?id="+fid).read().decode()
    for m in re.finditer(r"<div class=\"flip-entry\" id=\"entry-([^\"]+)\".*?<div class=\"flip-entry-title\">(.*?)</div>(.*?)</a>",s,re.S):
        rest=re.sub(r"<[^>]+>"," ",m.group(3)); rest=" ".join(html.unescape(rest).split())
        isf="folders/"+m.group(1) in s
        print("  "*depth+m.group(1), "|", html.unescape(m.group(2)), "|", rest, "| FOLDER" if isf else "")
        if isf and depth<2: ls(m.group(1),depth+1)
ls(sys.argv[1])
