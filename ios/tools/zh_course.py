#!/usr/bin/env python3
"""國語 (standard written Chinese) version of the bundled course (build 46+).

The course JSON stays as it is (Cantonese). Each file gets a translation map next to it:
  JPYue/CourseData/zh-course-N5-3.json   {"<Cantonese string>": "<國語 string>", ...}
The app (Me.lang == .zh) swaps every string under a Chinese key (CHINESE_KEYS) for its map entry, so Japanese
text (w, ja, audio, parts, passage) is never touched. Lesson titles, themes and grammar labels from Course.swift
go in JPYue/CourseData/zh-titles.json.

  zh_course.py todo FILE...            strings still missing from each file's map, with context (JSON on stdout)
  zh_course.py merge FILE PART.json    add translations {"src": "zh"} to FILE's map (only keys FILE uses)
  zh_course.py check [LEVEL...]        validate the maps (errors exit 1); LEVELs listed must be complete
  zh_course.py titles                  titles/themes/grammar labels still missing from zh-titles.json
  zh_course.py stats                   per level: strings, translated
"""
import json, os, re, sys, glob

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, '..', 'JPYue', 'CourseData')
SWIFT = os.path.join(HERE, '..', 'JPYue', 'Course.swift')

# grammar labels (p, and g in quizzes) are ids of review cards: they go in zh-titles.json and are swapped on screen only
CHINESE_KEYS = {'yue', 'pos', 'meaning', 'mistake', 'form', 'audioYue', 'choices', 'q', 'why'}
HAN = re.compile(r'[\u4e00-\u9fff]')

# Cantonese-only words / characters that must not be in a 國語 string
CANTO = re.compile(
    r'(?<![關联聯維関])係|唔|嘅|咗|佢|啲|嚟|冇|喺|嘢|睇|揀|撳|畀|哋|乜|咩|嗰|嘥|瞓|攞|搵|諗|嬲|冚|啱|噉|嘞|喇|囉|咋|嘛呢|'
    r'呢[度個啲份隻次排間處種樣]|邊[度個間位隻]|點解|而家|鍾意|屋企|返工|返學|食飯|飲嘢|行街|傾偈|緊要|唔該|多謝晒|晒|'
    r'俾|仲有|仲係|仲未|咁|噃|喎|㗎|吖|啩|靚|揸|搞掂|唞|踎|攰|凍|著數|執|蝦|架車|部車|'
    r'香港人(?:常|成日|好多時|多數|通常|容易|會|最)')
# a few that are also fine in written Chinese in some words
CANTO_OK = re.compile(r'凍結|冷凍|凍傷|凍死|果凍|解凍|凍僵|執行|執照|執著|執政|固執|爭執|執筆|執意|偏執|執勤|執法|蝦子|龍蝦|蝦仁|小蝦|草蝦|魚蝦|蝦')

# Japanese inside a Chinese string: kanji with a reading in [], and runs of kana (must survive translation unchanged)
JA_TOKEN = re.compile(r'(?:[\u4e00-\u9fff々ヶ]*\[[ぁ-ゖー]+\])+[ぁ-ゖァ-ヺー]*|[ぁ-ゖァ-ヺー〜～]{2,}')


def files():
    return sorted(f for f in glob.glob(os.path.join(DATA, 'course-*.json')))


def name(f):
    return os.path.basename(f)[:-5]


def level(f):
    return re.search(r'[NP]\d', os.path.basename(f)).group(0)


def zpath(f):
    return os.path.join(DATA, 'zh-' + name(f) + '.json')


def load_map(f):
    p = zpath(f)
    return json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}


def save_map(f, m):
    with open(zpath(f), 'w', encoding='utf-8') as o:
        json.dump(m, o, ensure_ascii=False, indent=0, sort_keys=True)
        o.write('\n')


def wanted(key, s):
    return key in CHINESE_KEYS and isinstance(s, str) and HAN.search(s) is not None


def strings(f):
    """[(string, key, context)] in file order, unique by string"""
    out, seen = [], set()

    def add(s, key, ctx):
        if wanted(key, s) and s not in seen:
            seen.add(s); out.append((s, key, ctx))

    def word(w, kind):
        add(w.get('pos'), 'pos', 'part of speech of ' + w.get('w', ''))
        add(w.get('yue'), 'yue', f'meaning of the Japanese {kind} {w.get("w", "")}')
        ex = w.get('ex') or {}
        add(ex.get('yue'), 'yue', 'translation of the Japanese sentence: ' + ex.get('ja', ''))

    def quiz(q):
        ctx = q.get('q', '')
        add(q.get('q'), 'q', 'quiz question' + (f' (audio: {q["audio"]})' if q.get('audio') else ''))
        for c in q.get('choices') or []:
            add(c, 'choices', 'an answer choice of: ' + ctx + ' | all choices: ' + ' / '.join(q.get('choices') or []))
        add(q.get('why'), 'why', 'explanation after answering: ' + ctx)
        add(q.get('audioYue'), 'audioYue', 'translation of the Japanese audio: ' + (q.get('audio') or ''))

    d = json.load(open(f, encoding='utf-8'))
    for w in d.get('vocab', []): word(w, 'word')
    for g in d.get('grammar', []):
        p = g.get('p', '')
        for k in ('meaning', 'form', 'yue', 'mistake'):
            add(g.get(k), k, f'grammar {p}: {k}')
        for e in g.get('ex') or []:
            add(e.get('yue'), 'yue', 'translation of the Japanese sentence: ' + e.get('ja', ''))
    for q in d.get('quiz', []): quiz(q)
    for w in d.get('extra', []): word(w, 'word')
    for q in d.get('extraQuiz', []): quiz(q)
    for q in d.get('items', []): quiz(q)
    return out


def cmd_todo(fs):
    res = []
    for f in fs:
        m = load_map(f)
        res.append({'file': name(f), 'todo': [{'s': s, 'key': k, 'ctx': c} for s, k, c in strings(f) if s not in m]})
    json.dump(res, sys.stdout, ensure_ascii=False, indent=1)


def cmd_merge(f, part):
    m = load_map(f)
    p = json.load(open(part, encoding='utf-8'))
    use = {s for s, _, _ in strings(f)}
    n = 0
    for k, v in p.items():
        if k in use and isinstance(v, str) and v.strip():
            m[k] = v; n += 1
    save_map(f, m)
    print(name(f), 'merged', n, 'now', len(m), '/', len(use))


def problems(src, zh, key):
    out = []
    # Japanese words (関係[かんけい], 係[かかり]…) are not Cantonese
    t = CANTO_OK.sub('', JA_TOKEN.sub(' ', zh))
    hit = CANTO.findall(t)
    if hit: out.append('Cantonese ' + '、'.join(sorted(set(hit))))
    for tok in JA_TOKEN.findall(src):
        # Chinese right before a word with a reading is taken in by the pattern: keep one kanji before the first [
        core = re.sub(r'^[\u4e00-\u9fff々ヶ]+(?=[\u4e00-\u9fff々ヶ]\[)', '', tok)
        if core not in zh: out.append('Japanese changed: ' + tok)
    if src.count('\n') != zh.count('\n'): out.append('line count')
    return out


def cmd_check(require):
    errors, total = 0, 0
    for f in files():
        lv = level(f)
        m = load_map(f)
        if not m and lv not in require: continue
        ss = strings(f)
        use = {s for s, _, _ in ss}
        missing = [s for s in use if s not in m]
        if missing and (lv in require or m):
            print(f'{name(f)}: {len(missing)} strings not translated, e.g. {missing[0][:40]}'); errors += 1
        stale = [k for k in m if k not in use]
        if stale: print(f'{name(f)}: {len(stale)} map entries no longer used (warning)')
        for s, k, _ in ss:
            if s in m:
                total += 1
                for p in problems(s, m[s], k):
                    print(f'{name(f)} [{k}] {s[:50]} => {m[s][:50]}: {p}'); errors += 1
        # choices still distinct, and quiz answers still point at one choice
        d = json.load(open(f, encoding='utf-8'))
        for q in d.get('quiz', []) + d.get('extraQuiz', []) + d.get('items', []):
            ch = [m.get(c, c) for c in q.get('choices') or []]
            if len(set(ch)) != len(ch):
                print(f'{name(f)}: choices the same in 國語: {q.get("q", "")[:40]} {ch}'); errors += 1
    t = load_titles()
    for s in title_strings():
        if s in t:
            for p in problems(s, t[s], 'title'): print(f'titles {s} => {t[s]}: {p}'); errors += 1
        elif require:
            print(f'titles: {s} not translated'); errors += 1
    print(f'{total} strings checked, {errors} errors')
    return errors


def title_strings():
    src = open(SWIFT, encoding='utf-8').read()
    out = []
    for row in re.findall(r'^\s*"([^"]+\|[^"]+\|[^"]+)",\s*$', src, re.M):
        title, theme, gram = row.split('|')
        for s in [title, theme] + gram.split(';'):
            if HAN.search(s) and s not in out: out.append(s)
    for f in files():
        for g in json.load(open(f, encoding='utf-8')).get('grammar', []):
            s = g.get('p', '')
            if HAN.search(s) and re.search(r'[（(]', s) and s not in out: out.append(s)
    return out


def load_titles():
    p = os.path.join(DATA, 'zh-titles.json')
    return json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}


def cmd_stats():
    by = {}
    for f in files():
        use = {s for s, _, _ in strings(f)}
        m = load_map(f)
        a = by.setdefault(level(f), [0, 0])
        a[0] += len(use); a[1] += len([s for s in use if s in m])
    for lv in sorted(by): print(lv, by[lv][1], '/', by[lv][0])
    t = load_titles(); ts = title_strings()
    print('titles', len([s for s in ts if s in t]), '/', len(ts))


if __name__ == '__main__':
    a = sys.argv[1:]
    if not a: print(__doc__); sys.exit(0)
    if a[0] == 'todo': cmd_todo([os.path.join(DATA, x if x.endswith('.json') else x + '.json') for x in a[1:]])
    elif a[0] == 'merge': cmd_merge(os.path.join(DATA, a[1] if a[1].endswith('.json') else a[1] + '.json'), a[2])
    elif a[0] == 'check': sys.exit(1 if cmd_check(set(a[1:])) else 0)
    elif a[0] == 'titles':
        t = load_titles(); json.dump([s for s in title_strings() if s not in t], sys.stdout, ensure_ascii=False, indent=0)
    elif a[0] == 'stats': cmd_stats()
