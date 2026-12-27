"""Build 65: in Cantonese or 國語 text with Japanese inside, a reading sits over the whole kanji run before [..].
If that run starts with Chinese (係相性[あいしょう]), the reading covers 係 too. Flags runs whose tail is a pair the course
uses in Japanese but the whole run is not. Covers every non-Japanese string in course-*.json and every 國語 string in
zh-course-*.json. Run from ios/: python3 tools/check_spans.py"""
import json,re,glob,os,sys
D='JPYue/CourseData'
RUN=re.compile(r"([\u3400-\u9fff々ヶ]+)\[([^\]]*)\]")
known=set()
def jw(v):
    if isinstance(v,dict):
        for k,x in v.items():
            if k in('ja','w','audio') and isinstance(x,str):
                for m in RUN.finditer(x): known.add(m.group(1)+'|'+m.group(2))
            else: jw(x)
    elif isinstance(v,list): [jw(x) for x in v]
for f in glob.glob(D+'/course-*.json'): jw(json.load(open(f)))
bad=[]
def other(v,f):
    if isinstance(v,dict):
        for k,x in v.items():
            if k in('ja','w','audio'): continue
            other(x,f)
    elif isinstance(v,list): [other(x,f) for x in v]
    elif isinstance(v,str): chk(v,f)
def chk(v,f):
    for m in RUN.finditer(v):
        run,r=m.group(1),m.group(2)
        if run+'|'+r in known: continue
        if any(run[i:]+'|'+r in known for i in range(1,len(run))): bad.append((os.path.basename(f),run,r,v))
for f in sorted(glob.glob(D+'/course-*.json')): other(json.load(open(f)),f)
for f in sorted(glob.glob(D+'/zh-course-*.json')):
    for k,v in json.load(open(f)).items(): chk(v,f)
for b in bad: print(b[0],b[1],b[2])
print(len(bad))
sys.exit(1 if bad else 0)
