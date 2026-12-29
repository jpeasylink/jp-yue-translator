#!/usr/bin/env python3
"""Build the App's offline dictionary (ios/JPYue/dict.sqlite) from JMdict + our Chinese meanings.

  curl -sSfLo /tmp/JMdict_e.gz http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz
  python3 -I ios/tools/build_dict.py /tmp/JMdict_e.gz

JMdict is CC BY-SA 4.0 (EDRDG): keep the 資料來源 page in the App, and rebuild with fresh data regularly.
dict-zh.tsv (ours, same licence): entry id, key of the English meaning, 香港, 台灣, 大陸 (the last two empty when the
same as 香港). A meaning whose English changed in a newer JMdict no longer matches its key and shows in English
until it is translated again (translate_dict.py lists those).
"""
import gzip, hashlib, os, re, sqlite3, sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
ZH = os.path.join(HERE, 'dict-zh.tsv')
OUT = os.path.join(HERE, '..', 'JPYue', 'dict.sqlite')
COMMON = {'news1', 'ichi1', 'spec1', 'spec2', 'gai1'}
HIDDEN = {'sK', 'sk'}   # search-only spellings: found, not shown


def load(path):
    raw = gzip.open(path, 'rt', encoding='utf8').read()
    date = re.search(r'JMdict created: ([\d-]+)', raw).group(1)
    raw = re.sub(r'<!DOCTYPE.*?\]>', '', raw, count=1, flags=re.S)
    raw = re.sub(r'&(?!(?:amp|lt|gt|quot|apos);)([^;\s]+);', r'\1', raw)
    out = []
    for e in ET.fromstring(raw):
        t = lambda x, p: [y.text for y in x.findall(p)]
        out.append(dict(
            id=int(e.findtext('ent_seq')),
            k=[(k.findtext('keb'), t(k, 'ke_pri'), t(k, 'ke_inf')) for k in e.findall('k_ele')],
            r=[(r.findtext('reb'), t(r, 're_pri'), t(r, 're_inf'), t(r, 're_restr')) for r in e.findall('r_ele')],
            s=[dict(pos=t(s, 'pos'), tag=t(s, 'misc') + t(s, 'field'), inf=t(s, 's_inf'),
                    only=t(s, 'stagk') + t(s, 'stagr'), g=[g.text for g in s.findall('gloss') if g.text])
               for s in e.findall('sense')]))
    return date, out


def pri(e): return {p for x in e['k'] + e['r'] for p in x[1]}
def is_common(e): return bool(pri(e) & COMMON)
def key(s): return hashlib.sha1('; '.join(s['g']).encode()).hexdigest()[:8]


def score(e):
    """smaller = more useful, for sorting results"""
    p = pri(e)
    nf = min([int(x[2:]) for x in p if x.startswith('nf')] or [20 if 'ichi1' in p else 50])
    return nf + (0 if 'ichi1' in p else 10) + (0 if p & COMMON else 100) + (0 if p else 50)


def hira(s): return ''.join(chr(ord(c) - 0x60) if 'ァ' <= c <= 'ヶ' else c for c in s)
def norm(s): return hira(s.lower()).replace('・', '').replace(' ', '')


def en_terms(g):
    g = re.sub(r'\([^)]*\)', '', g).strip().lower()
    g = re.sub(r'^(to be|to|a|an|the) ', '', g).strip(' .!?…')
    return [g] if 1 < len(g) <= 30 else []


def zh_terms(z):
    z = re.sub(r'（[^）]*）', '', z)
    return [t for t in (x.strip() for x in re.split(r'[；，、;,/]', z)) if 0 < len(t) <= 12]


def load_zh():
    if not os.path.exists(ZH): return {}
    out = {}
    for l in open(ZH, encoding='utf8'):
        f = l.rstrip('\n').split('\t')
        if len(f) == 5: out[int(f[0]), f[1]] = f[2:]
    return out


def main():
    date, es = load(sys.argv[1])
    out = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else OUT)
    zh = load_zh()
    if os.path.exists(out): os.remove(out)
    db = sqlite3.connect(out)
    # body: spellings, readings, then one line per meaning (US = \x1f between fields, \x1e between items)
    db.executescript('''PRAGMA page_size=4096; PRAGMA journal_mode=OFF;
      CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT);
      CREATE TABLE entry(id INTEGER PRIMARY KEY, score INTEGER, body TEXT);
      CREATE TABLE form(t TEXT, id INTEGER, PRIMARY KEY(t, id)) WITHOUT ROWID;
      CREATE TABLE gloss(t TEXT, id INTEGER, n INTEGER, PRIMARY KEY(t, id)) WITHOUT ROWID;''')
    used = common_senses = zh_common = 0
    for e in es:
        sc = score(e)
        ks = [k for k in e['k'] if not HIDDEN & set(k[2])]
        rs = [r for r in e['r'] if not HIDDEN & set(r[2])]
        head = '\x1e'.join(k[0] for k in ks), '\x1e'.join(r[0] for r in rs)
        lines, terms, pos = [], {}, []
        for n, s in enumerate(e['s']):
            pos = s['pos'] or pos
            z = zh.get((e['id'], key(s)), ['', '', ''])
            used += bool(z[0])
            if is_common(e): common_senses += 1; zh_common += bool(z[0])
            lines.append('\x1f'.join([' '.join(pos), ' '.join(s['tag']), '; '.join(s['inf']), '、'.join(s['only']),
                                      '; '.join(s['g']), *z]))
            # n: 2 per meaning, 1 more when it isn't the first word given for that meaning
            for ts in [[t for g in s['g'] for t in en_terms(g)]] + [zh_terms(v) for v in z]:
                for i, t in enumerate(ts): terms[t] = min(terms.get(t, 99), 2 * n + (i > 0))
        db.execute('INSERT INTO entry VALUES(?,?,?)', (e['id'], sc, '\n'.join(['\x1f'.join(head), *lines])))
        db.executemany('INSERT OR IGNORE INTO form VALUES(?,?)', [(norm(x[0]), e['id']) for x in e['k'] + e['r']])
        # looking up by meaning: rare words are found in Chinese only, in English they add noise
        db.executemany('INSERT INTO gloss VALUES(?,?,?)', [(t, e['id'], n) for t, n in terms.items() if sc < 150 or re.search('[\u4e00-\u9fff]', t)])
    db.executemany('INSERT INTO meta VALUES(?,?)', [('date', date), ('words', str(len(es))), ('zh', str(used))])
    db.commit(); db.execute('VACUUM'); db.close()
    print(f'{date}: {len(es)} words, {used} meanings in Chinese ({zh_common} of {common_senses} common ones), {os.path.getsize(out) / 1e6:.1f} MB')


if __name__ == '__main__': main()
