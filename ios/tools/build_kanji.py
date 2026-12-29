#!/usr/bin/env python3
"""Kanji and pitch accent for the App's dictionary (ios/JPYue/kanji.sqlite).

  python3 -I build_kanji.py kanjidic2.xml.gz KANJIVG_DIR accents.txt

KANJIDIC2 (readings; EDRDG, CC BY-SA 4.0): http://www.edrdg.org/kanjidic/kanjidic2.xml.gz
KanjiVG (stroke order; Ulrich Apel, CC BY-SA 3.0): kanjivg-*-main.zip from github.com/KanjiVG/kanjivg, unpacked: its kanji folder
Kanjium (pitch accent; Uros O., CC BY-SA 4.0): data/source_files/raw/accents.txt from github.com/mifunetoshiro/kanjium
"""
import collections, gzip, os, re, sqlite3, sys
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
DICT = os.path.join(HERE, '..', 'JPYue', 'dict.sqlite')
OUT = os.path.join(HERE, '..', 'JPYue', 'kanji.sqlite')


def hira(s): return ''.join(chr(ord(c) - 0x60) if 'ァ' <= c <= 'ヶ' else c for c in s)


def main():
    kd, vg, acc = sys.argv[1:4]
    db = sqlite3.connect(f'file:{DICT}?mode=ro', uri=True)
    entries, used = {}, set()
    for i, body in db.execute('SELECT id, body FROM entry'):
        k, r = (x.split('\x1e') if x else [] for x in body.split('\n', 1)[0].split('\x1f'))
        entries[i] = k, r
        used.update(c for w in k for c in w)

    if os.path.exists(OUT): os.remove(OUT)
    o = sqlite3.connect(OUT)
    o.executescript('''PRAGMA page_size=4096; PRAGMA journal_mode=OFF;
      CREATE TABLE kanji(c TEXT PRIMARY KEY, ony TEXT, kun TEXT, strokes INTEGER, grade INTEGER, en TEXT, paths TEXT);
      CREATE TABLE accent(entry INTEGER, r TEXT, a TEXT, PRIMARY KEY(entry, r)) WITHOUT ROWID;''')
    drawn = wrong = n = 0
    for c in ET.parse(gzip.open(kd)).getroot().iter('character'):
        ch = c.findtext('literal')
        if ch not in used: continue
        rs = lambda t: ' '.join(dict.fromkeys(r.text for r in c.iter('reading') if r.get('r_type') == t))
        en = '; '.join(m.text for m in c.iter('meaning') if not m.get('m_lang'))
        count, grade = int(c.findtext('misc/stroke_count')), int(c.findtext('misc/grade') or 0)
        f, paths = os.path.join(vg, f'{ord(ch):05x}.svg'), []
        if os.path.exists(f): paths = re.findall(r'<path id="kvg:[^"]*-s\d+"[^>]* d="([^"]+)"', open(f, encoding='utf8').read())
        # the two sources count a few characters differently: the drawing decides what is shown
        if paths: drawn += 1; wrong += len(paths) != count
        o.execute('INSERT INTO kanji VALUES(?,?,?,?,?,?,?)', (ch, rs('ja_on'), rs('ja_kun'), len(paths) or count, grade, en, '\n'.join(paths)))
        n += 1
    pitch = collections.defaultdict(dict)
    for l in open(acc, encoding='utf8'):
        w, r, a = l.rstrip('\n').split('\t')
        a = list(dict.fromkeys(re.findall(r'\d+', a)))
        if a: pitch[w][hira(r or w)] = ','.join(a)
    have = 0
    for i, (k, r) in entries.items():
        found = {}
        for y in r:
            for w in k or [y]:
                a = pitch.get(w, {}).get(hira(y))
                if a: found[y] = a; break
        have += bool(found)
        o.executemany('INSERT INTO accent VALUES(?,?,?)', [(i, y, a) for y, a in found.items()])
    o.commit(); o.execute('VACUUM')
    print(f'{n} kanji, {drawn} with stroke order ({wrong} drawn with another count than KANJIDIC); pitch accent for {have} words; {os.path.getsize(OUT) / 1e6:.1f} MB')


if __name__ == '__main__': main()
