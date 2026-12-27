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
# 進階專題 packs (build 53+): topic packs after N1, ~20 words a lesson, no level test
PACKS = [k for k in SKEL if k.startswith("P")]
for _p in PACKS: TARGET[_p] = 20
ORDER = ["N5", "N4", "N3", "N2", "N1"] + PACKS
def is_pack(lv): return lv.startswith("P")

errors, warnings = [], []
# same kana, different words (not spelling variants)
DIFFERENT = [{"おる", "折る"}, {"うんと", "うん"}, {"察する", "さっと"}]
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
    if _f.startswith("course-N") or _f.startswith("course-P"):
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

def check_order(where, q):
    """order: put the pieces of a Japanese sentence in order (build 40)"""
    parts = q.get("parts", [])
    if not 3 <= len(parts) <= 8: err(where, f"order item needs 3-8 parts: {parts}")
    if q.get("choices"): err(where, f"order item has choices: {q.get('q')}")
    if q.get("answer", 0) != 0: err(where, f"order item answer must be 0: {q.get('q')}")
    if q.get("audio"): err(where, f"order item has audio: {q.get('q')}")
    if len(set(plain(x) for x in parts)) != len(parts): err(where, f"order item has repeated pieces: {parts}")
    for x in parts:
        if not x.strip(): err(where, f"order item has an empty piece: {parts}")
        check_ja(where, x, "order part")
    check_ja(where, "".join(parts), "order sentence")
    if not str(q.get("audioYue") or "").strip(): err(where, f"order item without audioYue (meaning of the sentence): {parts}")
    elif BR.search(q["audioYue"]): err(where, f"audioYue has [brackets]: {q['audioYue']}")
    check_mixed(where, q.get("q", ""), "q")
    check_mixed(where, q.get("why", ""), "why")

def stem(w):
    """the part of a headword that stays when it is conjugated: 食べる→食べ, 行く→行, 高い→高, 静か→静か"""
    w = plain(w).lstrip("〜").replace("（", "(").split("(")[0].strip()
    for suf in ("する", "な", "に", "だ"):
        if w.endswith(suf) and len(w) > len(suf) + 1: w = w[: -len(suf)]
    if len(w) > 1 and w[-1] in "うくぐすつぬぶむるい": w = w[:-1]
    return w

def check_quiz_item(where, q, japanese_q):
    for k in ("q", "why"):
        if not str(q.get(k, "")).strip(): err(where, f"quiz {k} empty")
    ch = q.get("choices", [])
    if q.get("kind") == "order":
        check_order(where, q); return
    if q.get("parts"): err(where, f"only order items have parts: {q.get('q')}")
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

def check_word_fields(where, w):
    ww = w.get("w", "")
    check_ja(where, ww, f"word {ww}")
    check_yue(where, w.get("yue", ""), f"word {ww} yue")
    if not w.get("pos", "").strip(): err(where, f"word {ww} pos empty")
    ex = w.get("ex") or {}
    if not ex.get("ja", "").strip(): err(where, f"word {ww} has no example")
    check_ja(where, ex.get("ja", ""), f"word {ww} ex.ja")
    check_yue(where, ex.get("yue", ""), f"word {ww} ex.yue")

def extra_check(levels):
    """延伸生字 (build 41): same checks as lesson words; never a word taught anywhere else in the course (core words
    of every lesson count first, then the extras in course order); every extra word practised in extraQuiz."""
    seen = {}
    def keys(ww):
        r = reading(ww)
        return {r, re.sub("する$", "", r), re.sub("に$", "", r), re.sub("と$", "", r)} - {""}
    order = [(lv, sk) for lv in ORDER for sk in SKEL[lv]]
    data = {}
    for lv, sk in order:
        pth = os.path.join(DATA, f"course-{sk['id']}.json")
        if not os.path.exists(pth): continue
        try: data[sk["id"]] = json.load(open(pth, encoding="utf-8"))
        except Exception: continue
        for w in data[sk["id"]].get("vocab", []):
            p = plain(w.get("w", "")); seen.setdefault(p, sk["id"])
            for k in keys(w.get("w", "")): seen.setdefault("~" + k, []).append((sk["id"], p))
    counts = {}
    for lv, sk in order:
        c = data.get(sk["id"])
        if not c: continue
        where = sk["id"]
        ex, xq = c.get("extra", []), c.get("extraQuiz", [])
        counts[lv] = counts.get(lv, 0) + len(ex)
        report = lv in levels
        for w in ex:
            ww = w.get("w", ""); p = plain(ww)
            if report: check_word_fields(where, w)
            for k in keys(ww):
                for (w2, p2) in seen.get("~" + k, []):
                    if report and p2 != p and {p, p2} not in DIFFERENT and (not any(is_kanji(x) for x in p) or not any(is_kanji(x) for x in p2) or re.sub("する$|に$", "", p) == re.sub("する$|に$", "", p2)):
                        err(where, f"extra word {p} is {p2} again (taught in {w2})")
            # the same word in another spelling (改ざん／改竄, 照れくさい／照れ臭い, 勝気／勝ち気, 未曽有／未曾有): same
            # reading, and the kanji of one are all in the other
            kj = lambda t: set(c for c in t if is_kanji(c) or c in "曽曾") - set("々")
            for k in keys(ww):
                for (w2, p2) in seen.get("~" + k, []):
                    a1, a2 = kj(p.replace("曽", "曾")), kj(p2.replace("曽", "曾"))
                    if report and p2 != p and a1 and a2 and (a1 <= a2 or a2 <= a1) and {p, p2} not in DIFFERENT:
                        err(where, f"extra word {p} is {p2} in another spelling (taught in {w2})")
            if p in seen:
                # a pack may repeat an N-level word (warning where the pack word is checked)
                if report: (warn if seen[p].startswith("P") else err)(where, f"extra word {p} already taught in {seen[p]}")
            else: seen[p] = where + " (延伸)"
            for k in keys(ww): seen.setdefault("~" + k, []).append((where + " (延伸)", p))
        if not report: continue
        if ex and not xq: err(where, "extra words but no extraQuiz")
        if xq and not ex: err(where, "extraQuiz but no extra words")
        for q in xq: check_quiz_item(where + "+x", q, False)
        if any(q.get("kind") == "read" for q in xq): err(where, "extraQuiz cannot have read items")
        text = plain(" ".join(str(q.get(k) or "") for q in xq for k in ("q", "audio")) + " ".join(x for q in xq for x in q.get("choices", []) + q.get("parts", [])))
        for w in ex:
            if stem(w.get("w", "")) not in text: err(where, f"extra word {plain(w.get('w',''))} is not in any extraQuiz item")
    return counts

def lesson(lv, sk, seen):
    where = sk["id"]
    path = os.path.join(DATA, f"course-{sk['id']}.json")
    if not os.path.exists(path): err(where, "file missing"); return None
    try: c = json.load(open(path, encoding="utf-8"))
    except Exception as e: err(where, f"does not parse: {e}"); return None
    if not {"vocab", "grammar", "quiz"} <= set(c) <= {"vocab", "grammar", "quiz", "extra", "extraQuiz"}:
        err(where, f"top-level keys {sorted(c)}")
    vocab = c.get("vocab", [])
    if len(vocab) < TARGET[lv]: err(where, f"only {len(vocab)} words (target {TARGET[lv]})")
    for w in vocab:
        ww = w.get("w", "")
        check_word_fields(where, w)
        ex = w.get("ex") or {}
        p = plain(ww)
        # the same word in another spelling: kana vs kanji (のど / 喉[のど]), with or without する / に, お〜
        r = reading(ww)
        for key in {r, re.sub("する$", "", r), re.sub("に$", "", r)} - {""}:
            for (w2, p2) in seen.get("~" + key, []):
                if p2 != p and {p, p2} not in DIFFERENT and (not any(is_kanji(x) for x in p) or not any(is_kanji(x) for x in p2) or re.sub("する$|に$", "", p) == re.sub("する$|に$", "", p2)):
                    (warn if is_pack(lv) and w2.startswith("N") else err)(where, f"word {p} is {p2} again (taught in {w2})")
        for key in {r, re.sub("する$", "", r), re.sub("に$", "", r)} - {""}:
            seen.setdefault("~" + key, []).append((where, p))
        if p and p not in plain(ex.get("ja", "")) and not any(is_kanji(x) for x in p):
            warn(where, f"word {p} not seen in its example")
        if p in seen: (warn if is_pack(lv) and seen[p].startswith("N") else err)(where, f"word {p} already taught in {seen[p]}")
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
    # build 40: a bank of 30-40 practice items; 10 are drawn at random each time
    if not 30 <= len(qz) <= 40: err(where, f"quiz bank should have 30-40 items, has {len(qz)}")
    if "read" in kinds: err(where, "lessons have no passage: a reading question is kind mc with rq true")
    need = {"mc": 8, "fill": 6, "listen": 4, "order": 3}
    for k, n in need.items():
        if kinds.get(k, 0) < n: err(where, f"quiz bank needs at least {n} {k} items, has {kinds.get(k, 0)}")
    if sum(1 for q in qz if q.get("rq")) < 3: err(where, "quiz bank needs at least 3 reading questions (rq)")
    for q in qz: check_quiz_item(where, q, False)
    keys = [q.get("kind", "") + plain(q.get("q", "")) + plain(q.get("audio") or "") + "".join(q.get("parts", [])) for q in qz]
    for k, n in collections.Counter(keys).items():
        if n > 1: err(where, f"same question twice: {k[:40]}")
    for x in c.get("grammar", []):
        n = sum(1 for q in qz if q.get("g") == x.get("p"))
        if n < 3: err(where, f"grammar {x.get('p')} is practised by {n} items (tag them with \"g\"; need 3)")
    for q in qz:
        if q.get("g") is not None and q["g"] not in [x.get("p") for x in c.get("grammar", [])]:
            err(where, f"item g {q['g']!r} is not a grammar point of this lesson")
    text = plain(" ".join(str(q.get(k) or "") for q in qz for k in ("q", "audio")) + " ".join(x for q in qz for x in q.get("choices", []) + q.get("parts", [])))
    for w in c.get("vocab", []):
        if stem(w.get("w", "")) not in text: err(where, f"word {plain(w.get('w',''))} is not in any exercise (q, choices, audio or parts)")
    ans = collections.Counter(q.get("answer") for q in qz if q.get("kind") != "order")
    if ans and max(ans.values()) > max(4, 0.4 * sum(ans.values())): warn(where, f"answers bunched: {dict(ans)}")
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
    # build 40: a bank of 60-100; each test draws 4 reading questions on the passage and 16 others
    if not 60 <= len(items) <= 100: err(where, f"test bank should have 60-100 items, has {len(items)}")
    need = {"mc": 15, "fill": 15, "read": 6, "listen": 10}
    for k, n in need.items():
        if kinds.get(k, 0) < n: err(where, f"test bank needs at least {n} {k} items, has {kinds.get(k, 0)}")
    for q in items: check_quiz_item(where, q, False)

def span_check(lv):
    """In Cantonese text with Japanese inside, a reading sits over the whole kanji run before its [..]. If the run
    starts with Cantonese (蝕本係赤字[あかじ]), the reading would cover 蝕本係 too: the Japanese must be set apart (「赤字[あかじ]」).
    Caught when the run is not a pair the course uses in Japanese, but its end is."""
    RUN = re.compile(r"([\u3400-\u9fff々ヶ]+)\[([^\]]*)\]")
    known = set()
    files = [f for f in os.listdir(DATA) if f.endswith(".json")]
    def walk(v, acc):
        if isinstance(v, str): acc.append(v)
        elif isinstance(v, list): [walk(x, acc) for x in v]
        elif isinstance(v, dict): [walk(x, acc) for x in v.values()]
    mixed = []
    for f in files:
        d = json.load(open(os.path.join(DATA, f), encoding="utf-8"))
        acc = []
        for w in d.get("vocab", []): acc += [w.get("w", ""), str(w.get("ex", ""))]
        g = []
        walk(d.get("grammar", []), g)
        # only the Japanese lines of a grammar point teach pairs; its notes are Cantonese with Japanese inside
        def ja(v):
            if isinstance(v, list): [ja(x) for x in v]
            elif isinstance(v, dict):
                for k, x in v.items():
                    if k == "ja" and isinstance(x, str): acc.append(x)
                    else: ja(x)
        ja(d.get("grammar", []))
        # build 65: grammar notes are Cantonese with Japanese inside too (講嘢用御社[おんしゃ] put おんしゃ over 講嘢用御社)
        if f.startswith(f"course-{lv}-"): mixed += [(f, t) for t in g]
        walk(d.get("passage", ""), acc)
        for q in d.get("quiz", []) + d.get("items", []):
            acc.append(q.get("audio") or ""); acc += q.get("parts", [])
            if q.get("kind") == "fill": acc.append(q.get("q", ""))
            if f.startswith(f"course-{lv}-") or f == f"course-test-{lv}.json":
                mixed += [(f, q.get("q", "")), (f, q.get("why", ""))] + [(f, c) for c in q.get("choices", [])]
        for t in acc:
            for m in RUN.finditer(t): known.add(m.group(1) + "|" + m.group(2))
    for f, t in mixed:
        for m in RUN.finditer(t):
            run, r = m.group(1), m.group(2)
            if run + "|" + r in known: continue
            if any(run[k:] + "|" + r in known for k in range(1, len(run))):
                err(f.replace("course-", "").replace(".json", ""), f"reading 「{r}」 would sit over Cantonese too: {run}[{r}] — put the Japanese in 「」: {t[:50]}")

def main():
    levels = sys.argv[1:] or [lv for lv in SKEL if any(f.startswith(f"course-{lv}-") for f in os.listdir(DATA))]
    seen = {}
    counts = {}
    for lv in ORDER:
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
        if not is_pack(lv): test(lv)
        counts[lv] = (len(SKEL[lv]), nw, ng, nq)
        span_check(lv)
    xc = extra_check(levels)
    for w in warnings: print("warn ", w)
    for e in errors: print("ERROR", e)
    for lv, (l, w, g, q) in counts.items():
        print(f"{lv}: {l} lessons, {w} words + {xc.get(lv, 0)} 延伸 = {w + xc.get(lv, 0)}, {g} grammar points, {q} exercises")
    print(f"{len(errors)} errors, {len(warnings)} warnings")
    sys.exit(1 if errors else 0)

main()
