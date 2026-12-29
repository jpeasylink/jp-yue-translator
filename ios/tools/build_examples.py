#!/usr/bin/env python3
"""Example sentences for the App's dictionary (ios/JPYue/examples.sqlite) from Tatoeba, CC BY 2.0 FR (tatoeba.org).

  In one directory, unpacked, from https://downloads.tatoeba.org/exports/:
    jpn_indices.csv (jpn_indices.tar.bz2), and from per_language/: jpn/jpn_transcriptions.tsv,
    {jpn,cmn,yue,eng}_sentences_detailed.tsv, jpn-{cmn,yue,eng}_links.tsv
  python3 build_examples.py DIR list > in.tsv        # sentences with a Chinese translation but no word index
  segment JPYue/dict.sqlite < in.tsv > DIR/words.tsv  # see segment.swift
  python3 build_examples.py DIR                       # needs opencc-python-reimplemented
  Sentences without Chinese on Tatoeba: examples-zh.tsv, ours, made once by AI (translate_examples.py)

Each sentence keeps its Tatoeba number and author: the App shows both, with a link.
"""
import collections, os, re, sqlite3, sys
sys.path[:] = [p for p in sys.path if p not in ('', os.getcwd())]

HERE = os.path.dirname(os.path.abspath(__file__))
DICT = os.path.join(HERE, '..', 'JPYue', 'dict.sqlite')
OUT = os.path.join(HERE, '..', 'JPYue', 'examples.sqlite')
ZH = os.path.join(HERE, 'examples-zh.tsv')
PER_WORD = 3
BAD = re.compile(r'\b(fuck\w*|shit\w*|bitch\w*|cunt|dick|penis\w*|vagina\w*|rap(e|ed|ist)|sex\w*|porn\w*|orgasm\w*|masturbat\w*|prostitut\w*|whore|slut|nigg\w*|faggot|suicide|hang(ed)? (him|her|my)self|breasts?|boobs|naked|nude|hitler|nazis?|jews?|kill(ed)? (himself|herself|myself))\b', re.I)
BADJ = re.compile('セックス|レイプ|強姦|自殺|売春|ちんこ|ちんぽ|まんこ|おっぱい|オナニー|裸|勃起|ヒトラー|ナチ|土人|支那|気違い|きちがい')
D = sys.argv[1]


def rows(name):
    with open(os.path.join(D, name), encoding='utf8') as f:
        for l in f: yield l.rstrip('\n').split('\t')


def sentences(lang): return {int(r[0]): (r[2], '' if r[3] == '\\N' else r[3]) for r in rows(f'{lang}_sentences_detailed.tsv')}


def links(lang, have):
    m = collections.defaultdict(list)
    for r in rows(f'jpn-{lang}_links.tsv'):
        if int(r[1]) in have: m[int(r[0])].append(int(r[1]))
    return m


def bracket(t):
    """[友達|とも|だち] → 友達[ともだち]"""
    return re.sub(r'\[([^|\]]+)\|([^\]]*)\]', lambda m: m[1] + (f"[{r}]" if (r := m[2].replace('|', '')) else ''), t)


def plain(t): return re.sub(r'\[[^\]]*\]', '', t)


def readings(ja):
    """sentence with readings, and whether a person checked them"""
    out = {}
    for r in rows('jpn_transcriptions.tsv'):
        i = int(r[0])
        if i in ja and r[2] == 'Hrkt':
            b = bracket(r[4])
            # Tatoeba writes a wide ？ and so on: only take one that is the sentence itself
            if plain(b) == ja[i][0]: out[i] = b, bool(r[3])
    return out


def main():
    ja, cmn, yue, eng = (sentences(l) for l in ('jpn', 'cmn', 'yue', 'eng'))
    lc, ly, le = links('cmn', cmn), links('yue', yue), links('eng', eng)
    rb = readings(ja)
    index = {}
    for r in rows('jpn_indices.csv'):
        if len(r) > 2: index[int(r[0])] = r[2]
    if sys.argv[2:] == ['list']:
        for i in sorted((set(lc) | set(ly)) & set(rb) - set(index)): print(i, rb[i][0], sep='\t')
        return
    import opencc
    s2t, t2s = opencc.OpenCC('s2tw'), opencc.OpenCC('t2s')
    def trad(s): return s2t.convert(s) if t2s.convert(s) == s else s

    # dictionary: spelling → [(score, id, readings)], as in the App
    sys.path.insert(0, HERE)
    from build_dict import norm
    db = sqlite3.connect(f'file:{DICT}?mode=ro', uri=True)
    score, spell = {}, collections.defaultdict(list)
    for i, sc, body in db.execute('SELECT id, score, body FROM entry'):
        k, r = body.split('\n', 1)[0].split('\x1f')
        score[i] = sc
        rs = [norm(x) for x in r.split('\x1e')]
        for w in [norm(x) for x in k.split('\x1e') if x] + rs: spell[w].append((sc, i, rs))
    for v in spell.values(): v.sort(key=lambda x: x[:2])

    found = collections.defaultdict(dict)   # entry → sentence → checked by hand to be a good example
    for i, line in index.items():
        if i not in rb: continue
        for t in line.split(' '):
            m = re.match(r'([^(\[{~|]+)(?:\|\d+)?(?:\(([^)]*)\))?(?:\[\d+\])?(?:\{[^}]*\})?(~?)', t)
            if not m: continue
            c = spell.get(norm(m[1]), [])
            if m[2] and not m[2].startswith('#'): c = [x for x in c if norm(m[2]) in x[2]] or c
            if m[2] and m[2].startswith('#'): c = [x for x in c if x[1] == int(m[2][1:])]
            if c: found[c[0][1]][i] = found[c[0][1]].get(i, False) or bool(m[3])
    for r in rows('words.tsv'):
        for e in r[1].split(): found[int(e)].setdefault(int(r[0]), False)

    mine = {}
    if os.path.exists(ZH):
        for l in open(ZH, encoding='utf8'):
            i, *t = l.rstrip('\n').split('\t')
            mine[int(i)] = t

    def best(ids, have): return min(ids, key=lambda b: (not have[b][1], b)) if ids else None
    use, pairs = {}, []
    for e, ss in found.items():
        if score[e] >= 150: continue
        def cost(i):
            n = len(ja[i][0])
            return ((0 if i in ly or i in lc else 40) - 15 * ss[i] + (0 if rb[i][1] else 20) + (0 if ja[i][1] else 10)
                    + max(0, 8 - n) * 4 + max(0, n - 20) * 2, i)
        ok = [i for i in ss if (i in ly or i in lc or i in le) and len(ja[i][0]) <= 45 and not BADJ.search(ja[i][0])
              and not any(BAD.search(eng[b][0]) for b in le.get(i, []))]
        for n, i in enumerate(sorted(ok, key=cost)[:PER_WORD]):
            use[i] = 1
            pairs.append((e, n, i))
    if sys.argv[2:] == ['todo']:
        for i in sorted(use):
            if not (i in ly or i in lc): print(i, ja[i][0], eng[best(le[i], eng)][0], sep='\t')
        return
    if os.path.exists(OUT): os.remove(OUT)
    o = sqlite3.connect(OUT)
    o.executescript('''PRAGMA page_size=4096; PRAGMA journal_mode=OFF;
      CREATE TABLE ex(id INTEGER PRIMARY KEY, ja TEXT, yue TEXT, zh TEXT, tw TEXT, cn TEXT, en TEXT, by TEXT, ai INTEGER);
      CREATE TABLE word(entry INTEGER, n INTEGER, ex INTEGER, PRIMARY KEY(entry, n)) WITHOUT ROWID;''')
    for i in use:
        y, c, g = best(ly.get(i), yue), best(lc.get(i), cmn), best(le.get(i), eng)
        m = None if y or c else mine.get(i)
        o.execute('INSERT INTO ex VALUES(?,?,?,?,?,?,?,?,?)', (i, rb[i][0], yue[y][0] if y else '', *((trad(cmn[c][0]), '', '') if c else m or ('', '', '')),
                                                         eng[g][0] if g else '', ja[i][1], int(bool(m))))
    o.executemany('INSERT INTO word VALUES(?,?,?)', pairs)
    o.commit(); o.execute('VACUUM')
    zh = {i for i in use if i in ly or i in lc or i in mine}
    words = {e for e, _, _ in pairs}
    common = {e for e, s in score.items() if s < 100}
    print(f'{len(use)} sentences ({len(zh)} in Chinese) for {len(words)} words; common words: {len(words & common)} of {len(common)} have one, '
          f'{len({e for e, _, i in pairs if i in zh} & common)} have one in Chinese; {os.path.getsize(OUT) / 1e6:.1f} MB')
    todo = [i for i in use if i not in zh]
    print(f'not in Chinese: {len(todo)}, {sum(len(ja[i][0]) for i in todo)} Japanese characters, {sum(len(eng[best(le[i], eng)][0]) for i in todo)} English')


if __name__ == '__main__': main()
