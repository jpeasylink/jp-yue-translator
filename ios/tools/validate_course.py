#!/usr/bin/env python3
"""Checks the bundled course (ios/JPYue/CourseData) against the skeleton.

usage: validate_course.py [LEVEL ...]   (default: every level that has files)
exit 1 when there are errors; warnings are printed but do not fail.
"""
import json, os, re, sys, collections, unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "JPYue", "CourseData")
SKEL = json.load(open(os.path.join(HERE, "course_skeleton.json"), encoding="utf-8"))
TARGET = {"N5": 40, "N4": 45, "N3": 60, "N2": 60, "N1": 60}

errors, warnings = [], []
# same kana, different words (not spelling variants)
DIFFERENT = [{"おる", "折る"}]
def err(where, msg): errors.append(f"{where}: {msg}")
def warn(where, msg): warnings.append(f"{where}: {msg}")

def is_kanji(c):
    return c in "々ヶ" or "CJK UNIFIED IDEOGRAPH" in unicodedata.name(c, "") or "CJK COMPATIBILITY IDEOGRAPH" in unicodedata.name(c, "")
def is_hira(c): return "\u3041" <= c <= "\u309f" or c == "ー"
def is_kana(c): return is_hira(c) or "\u30a0" <= c <= "\u30ff"

BR = re.compile(r"[\[［]([^\]］]*)[\]］]")

def plain(s):
    return BR.sub("", s)

def reading(s):
    """学生[がくせい]です → がくせいです (the kana a word is read with)"""
    out = re.sub(r"[\u3400-\u9fff々ヶ]+[\[［]([^\]］]*)[\]］]", r"\1", s)
    return out

def check_ja(where, s, field):
    """every kanji has a reading right after its run; readings are hiragana; no stray brackets"""
    if not s.strip():
        err(where, f"{field} is empty"); return
    # walk: kanji runs must be followed directly by [reading]
    i, n = 0, len(s)
    while i < n:
        c = s[i]
        if c in "[［":
            j = i + 1
            while j < n and s[j] not in "]］": j += 1
            if j >= n: err(where, f"{field}: unclosed bracket in {s}"); return
            r = s[i + 1:j]
            if not r or not all(is_hira(x) for x in r):
                err(where, f"{field}: reading 「{r}」 is not hiragana in {s}")
            if i == 0 or not is_kanji(s[i - 1]):
                err(where, f"{field}: reading 「{r}」 does not follow kanji in {s}")
            i = j + 1; continue
        if c in "]］": err(where, f"{field}: stray ] in {s}"); return
        if is_kanji(c):
            j = i
            while j < n and is_kanji(s[j]): j += 1
            if j >= n or s[j] not in "[［":
                err(where, f"{field}: kanji 「{s[i:j]}」 has no reading in {s}")
            i = j; continue
        i += 1

def check_yue(where, s, field):
    if not s.strip(): err(where, f"{field} is empty")
    if BR.search(s): err(where, f"{field} has [brackets]: {s}")

# every word taught (kanji spelling), to spot a Japanese word left without readings in mixed text
JA_WORDS = set()
for _f in os.listdir(DATA):
    if _f.startswith("course-N"):
        try:
            for _w in json.load(open(os.path.join(DATA, _f), encoding="utf-8")).get("vocab", []):
                _p = plain(_w.get("w", "")).lstrip("〜")
                if any(is_kanji(x) for x in _p): JA_WORDS.add(_p)
        except Exception: pass

def check_mixed(where, s, field, whole_word=False):
    """Cantonese text that may hold Japanese: readings that are there must be well-formed, and Japanese must have them.
    A kanji run is Japanese when it touches kana, or sits inside 「…」 together with kana."""
    for m in BR.finditer(s):
        r = m.group(1)
        if not r or not all(is_hira(x) for x in r): err(where, f"{field}: reading 「{r}」 is not hiragana: {s}")
        if m.start() == 0 or not is_kanji(s[m.start() - 1]): err(where, f"{field}: reading 「{r}」 does not follow kanji: {s}")
    t = s
    quoted = [(a.start(), a.end()) for a in re.finditer(r"「[^」]*」", t)]
    for run in re.finditer(r"[\u3400-\u9fff々ヶ]+", t):
        a, b = run.start(), run.end()
        if b < len(t) and t[b] in "[［": continue
        touches = (a > 0 and is_kana(t[a - 1])) or (b < len(t) and is_kana(t[b]))
        inq = any(qa < a and b < qb and any(is_kana(x) for x in BR.sub("", t[qa:qb])) for qa, qb in quoted)
        if touches or inq:
            err(where, f"{field}: Japanese 「{run.group()}」 has no reading: {s}")
    if whole_word and not BR.search(s):
        w = s.strip().lstrip("〜")
        if w in JA_WORDS:
            warn(where, f"{field} 「{w}」 is a course word with no readings (fine only if it is Cantonese here)")

def check_quiz_item(where, q, japanese_q):
    for k in ("q", "why"):
        if not str(q.get(k, "")).strip(): err(where, f"quiz {k} empty")
    ch = q.get("choices", [])
    if len(ch) != 4: err(where, f"quiz needs 4 choices: {q.get('q')}")
    if len(set(c.strip() for c in ch)) != len(ch): err(where, f"quiz choices repeat: {ch}")
    if any(not c.strip() for c in ch): err(where, f"quiz choice empty: {ch}")
    if len(set(plain(c).strip() for c in ch)) != len(ch): err(where, f"quiz choices repeat without readings: {ch}")
    for c in ch: check_mixed(where, c, "choice", whole_word=True)
    check_mixed(where, q.get("why", ""), "why")
    a = q.get("answer")
    if not isinstance(a, int) or not 0 <= a < len(ch): err(where, f"quiz answer index bad: {q.get('q')}")
    if q.get("kind") == "listen":
        if not q.get("audio"): err(where, f"listen item without audio: {q.get('q')}")
        else: check_ja(where, q["audio"], "quiz audio")
        if not str(q.get("audioYue") or "").strip(): err(where, f"listen item without audioYue: {q.get('audio')}")
        elif BR.search(q["audioYue"]): err(where, f"audioYue has [brackets]: {q['audioYue']}")
    elif q.get("audio"): err(where, f"non-listen item has audio: {q.get('q')}")
    if q.get("kind") == "fill":
        if "＿＿" not in q.get("q", ""): err(where, f"fill item without ＿＿: {q.get('q')}")
        check_ja(where, q.get("q", ""), "fill q")
    else:
        check_mixed(where, q.get("q", ""), "q")
    if q.get("rq") and not BR.search(q.get("q", "") + "".join(ch)):
        err(where, f"reading question without any readings to reveal: {q.get('q')}")

def lesson(lv, sk, seen):
    where = sk["id"]
    path = os.path.join(DATA, f"course-{sk['id']}.json")
    if not os.path.exists(path): err(where, "file missing"); return None
    try: c = json.load(open(path, encoding="utf-8"))
    except Exception as e: err(where, f"does not parse: {e}"); return None
    if set(c) != {"vocab", "grammar", "quiz"}: err(where, f"top-level keys {sorted(c)}")
    vocab = c.get("vocab", [])
    if len(vocab) < TARGET[lv]: err(where, f"only {len(vocab)} words (target {TARGET[lv]})")
    for w in vocab:
        ww = w.get("w", "")
        check_ja(where, ww, f"word {ww}")
        check_yue(where, w.get("yue", ""), f"word {ww} yue")
        if not w.get("pos", "").strip(): err(where, f"word {ww} pos empty")
        ex = w.get("ex") or {}
        check_ja(where, ex.get("ja", ""), f"word {ww} ex.ja")
        check_yue(where, ex.get("yue", ""), f"word {ww} ex.yue")
        p = plain(ww)
        # the same word in another spelling: kana vs kanji (のど / 喉[のど]), with or without する / に, お〜
        r = reading(ww)
        for key in {r, re.sub("する$", "", r), re.sub("に$", "", r)} - {""}:
            for (w2, p2) in seen.get("~" + key, []):
                if p2 != p and {p, p2} not in DIFFERENT and (not any(is_kanji(x) for x in p) or not any(is_kanji(x) for x in p2) or re.sub("する$|に$", "", p) == re.sub("する$|に$", "", p2)):
                    err(where, f"word {p} is {p2} again (taught in {w2})")
        for key in {r, re.sub("する$", "", r), re.sub("に$", "", r)} - {""}:
            seen.setdefault("~" + key, []).append((where, p))
        if p and p not in plain(ex.get("ja", "")) and not any(is_kanji(x) for x in p):
            warn(where, f"word {p} not seen in its example")
        if p in seen: err(where, f"word {p} already taught in {seen[p]}")
        else: seen[p] = where
    g = c.get("grammar", [])
    if [x.get("p") for x in g] != sk["grammar"]:
        err(where, f"grammar points {[x.get('p') for x in g]} != skeleton {sk['grammar']}")
    for x in g:
        for k in ("meaning", "form", "yue", "mistake"):
            if not str(x.get(k, "")).strip(): err(where, f"grammar {x.get('p')} {k} empty")
        for k in ("meaning", "yue"):
            if BR.search(x.get(k, "")): err(where, f"grammar {x.get('p')} {k} has [brackets] (only form and mistake may)")
        for k in ("form", "mistake"):
            for m in BR.finditer(x.get(k, "")):
                if not all(is_hira(c) for c in m.group(1)): err(where, f"grammar {x.get('p')} {k} reading not hiragana")
        if len(x.get("ex", [])) < 3: err(where, f"grammar {x.get('p')} has {len(x.get('ex', []))} examples")
        for e in x.get("ex", []):
            check_ja(where, e.get("ja", ""), f"grammar {x.get('p')} ex")
            check_yue(where, e.get("yue", ""), f"grammar {x.get('p')} ex yue")
    qz = c.get("quiz", [])
    kinds = collections.Counter(q.get("kind") for q in qz)
    if len(qz) != 8 or kinds != {"mc": 3, "fill": 3, "listen": 2}:
        err(where, f"quiz should be 3 mc + 3 fill + 2 listen, got {dict(kinds)}")
    for q in qz: check_quiz_item(where, q, False)
    ans = collections.Counter(q.get("answer") for q in qz)
    if ans and max(ans.values()) > 4: warn(where, f"answers bunched: {dict(ans)}")
    return c

def test(lv):
    where = f"test-{lv}"
    path = os.path.join(DATA, f"course-test-{lv}.json")
    if not os.path.exists(path): err(where, "file missing"); return
    try: t = json.load(open(path, encoding="utf-8"))
    except Exception as e: err(where, f"does not parse: {e}"); return
    check_ja(where, t.get("passage", ""), "passage")
    items = t.get("items", [])
    kinds = collections.Counter(q.get("kind") for q in items)
    if len(items) != 20 or kinds != {"mc": 6, "fill": 6, "read": 4, "listen": 4}:
        err(where, f"test should be 6 mc + 6 fill + 4 read + 4 listen, got {dict(kinds)}")
    for q in items: check_quiz_item(where, q, False)

def main():
    levels = sys.argv[1:] or [lv for lv in SKEL if any(f.startswith(f"course-{lv}-") for f in os.listdir(DATA))]
    seen = {}
    counts = {}
    for lv in ["N5", "N4", "N3", "N2", "N1"]:
        if lv not in levels:
            # earlier levels still count for duplicates
            for sk in SKEL[lv]:
                p = os.path.join(DATA, f"course-{sk['id']}.json")
                if os.path.exists(p):
                    try:
                        for w in json.load(open(p, encoding="utf-8")).get("vocab", []):
                            seen.setdefault(plain(w.get("w", "")), sk["id"])
                            r = reading(w.get("w", ""))
                            for key in {r, re.sub("する$", "", r), re.sub("に$", "", r)} - {""}:
                                seen.setdefault("~" + key, []).append((sk["id"], plain(w.get("w", ""))))
                    except Exception: pass
            continue
        nw = ng = nq = 0
        for sk in SKEL[lv]:
            c = lesson(lv, sk, seen)
            if c: nw += len(c["vocab"]); ng += len(c["grammar"]); nq += len(c["quiz"])
        test(lv)
        counts[lv] = (len(SKEL[lv]), nw, ng, nq)
    for w in warnings: print("warn ", w)
    for e in errors: print("ERROR", e)
    for lv, (l, w, g, q) in counts.items(): print(f"{lv}: {l} lessons, {w} words, {g} grammar points, {q} exercises")
    print(f"{len(errors)} errors, {len(warnings)} warnings")
    sys.exit(1 if errors else 0)

main()
