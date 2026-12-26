#!/usr/bin/env python3
"""Every word already in the course (lesson words and 延伸生字), one per line: word<TAB>reading<TAB>where.
usage: python3 tools/list_words.py > /path/words.tsv"""
import json, os, re, sys
DATA = os.path.join(os.path.dirname(__file__), "..", "JPYue", "CourseData")
BR = re.compile(r"\[([^\]]*)\]")
def plain(s): return BR.sub("", s)
def reading(s): return re.sub(r"[\u3400-\u9fff々ヶ]+\[([^\]]*)\]", r"\1", s)
for f in sorted(os.listdir(DATA)):
    if not (f.startswith("course-N") or f.startswith("course-P")): continue
    d = json.load(open(os.path.join(DATA, f), encoding="utf-8"))
    for k in ("vocab", "extra"):
        for w in d.get(k, []):
            print(f"{plain(w.get('w',''))}\t{reading(w.get('w',''))}\t{f[7:-5]}{'(延伸)' if k == 'extra' else ''}")
