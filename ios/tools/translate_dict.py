#!/usr/bin/env python3
"""Translate JMdict's meanings into Chinese, once, with Claude's half-price batches → dict-zh.tsv.

  python3 ios/tools/translate_dict.py /tmp/JMdict_e.gz --todo                     how much is left, no cost
  python3 ios/tools/translate_dict.py /tmp/JMdict_e.gz --limit 200                try 200 words, prints the real cost
  python3 ios/tools/translate_dict.py /tmp/JMdict_e.gz --max-usd 14               the rest; stops before going over
  … --all --model claude-sonnet-5-6                                               the less common words too (build 75)
  python3 ios/tools/translate_dict.py /tmp/JMdict_e.gz --collect msgbatch_…       pick up a batch after an interruption

Needs `pip install anthropic`, and a key in ANTHROPIC_API_KEY or in the Mac's Keychain (service jpyue-dict).
Not the App server's key: that one has the users' daily budget. Only meanings without a translation are sent, so
running it again after a new JMdict costs little. Then run build_dict.py.
"""
import argparse, os, random, re, subprocess, sys, time
import build_dict as B

PRICE = {'claude-opus-5-6': (2, 10), 'claude-sonnet-5-6': (1, 5)}   # batch US$ per million tokens in, out
CHUNK = 100
SYSTEM = '''You translate the English meanings of a Japanese dictionary (JMdict) into Chinese for learners in Hong Kong, Taiwan and mainland China.

Each input line: entry.meaning | Japanese word | reading | part of speech and usage tags | English meaning (synonyms separated by ;)

For every input line write exactly one output line, in the same order, nothing else:
entry.meaning=HK
or, only when Taiwan or the mainland uses a different word:
entry.meaning=HK|TW|CN
The App converts traditional to simplified by itself, so leave a field empty when it would be the HK wording in other characters. Most lines need HK only.
12.1=學校                         (not 12.1=學校||学校)
12.2=的士|計程車|出租车
12.3=步行街|行人徒步區|           (the mainland says 步行街 too)

HK: Traditional characters, standard written Chinese with Hong Kong vocabulary (的士, 質素, 雪櫃) and the everyday forms 群 裏 着, never colloquial Cantonese (no 嘅 唔 係 咗).
TW: Traditional characters, Taiwan vocabulary (計程車, 品質, 冰箱). CN: Simplified characters, mainland vocabulary (出租车, 质量, 冰箱).

- Translate what the Japanese word means in that numbered meaning; the English tells you which meaning, and is often ambiguous on its own (e.g. 辛い "hot" is 辣, not 熱).
- Give one to four short dictionary-style equivalents separated by ；. Do not pad with near-duplicates. Match the part of speech.
- Beware of false friends: 手紙 is 信, 勉強 is 學習, 大丈夫 is 沒問題.
- Keep notes that matter in full-width brackets, e.g. （用於否定句）. Particles, counters and grammar words get a short explanation of their use.
- Do not use | or = or line breaks inside a translation, and do not leave Japanese kana in it unless the explanation needs it.'''


def client():
    import anthropic
    if not os.environ.get('ANTHROPIC_API_KEY'):
        r = subprocess.run(['security', 'find-generic-password', '-s', 'jpyue-dict', '-w'], capture_output=True, text=True)
        if r.returncode: sys.exit('No key: see the top of this file')
        return anthropic.Anthropic(api_key=r.stdout.strip())
    return anthropic.Anthropic()


def todo(es, every=False):
    """common words (or every word), the most useful first, each with its meanings that have no Chinese yet"""
    zh = B.load_zh()
    out = []
    for e in sorted((e for e in es if every or B.is_common(e)), key=B.score):
        lines, pos = [], []
        word, reading = (e['k'] or e['r'])[0][0], e['r'][0][0]
        for n, s in enumerate(e['s'], 1):
            pos = s['pos'] or pos
            if (e['id'], B.key(s)) in zh: continue
            en = '; '.join(s['g']) + (f" [{'; '.join(s['inf'])}]" if s['inf'] else '')
            lines.append((f"{e['id']}.{n}", B.key(s), f"{e['id']}.{n} | {word} | {reading} | {' '.join(pos + s['tag'])} | {en}".replace('\n', ' ')))
        if lines: out.append(lines)
    return out


def problem(v):
    """why a translation can't be used, or None"""
    f = v.split('|')
    if len(f) not in (1, 3) or not f[0].strip(): return 'shape'
    if '=' in v: return 'two on one line'
    if len(v) > 400: return 'too long'
    if not re.search(r'[\u4e00-\u9fff]', f[0]) and not re.search(r'[A-Za-z0-9]', f[0]): return 'no Chinese'
    if re.search(r'[嘅唔咗嗰哋冇喺啲嘢]', v): return 'Cantonese'


def collect(c, batch_id, keys, model):
    while (b := c.messages.batches.retrieve(batch_id)).processing_status != 'ended':
        print('waiting', b.request_counts.processing, 'left', flush=True)
        time.sleep(30)
    good, bad, usd = {}, {}, 0.0
    for r in c.messages.batches.results(batch_id):
        if r.result.type != 'succeeded':
            print('failed request', r.custom_id, r.result.type); continue
        m = r.result.message
        u = m.usage
        usd += (u.input_tokens * PRICE[model][0] + u.output_tokens * PRICE[model][1]) / 1e6
        if m.stop_reason != 'end_turn': print('stopped early', r.custom_id, m.stop_reason)
        for l in ''.join(x.text for x in m.content if x.type == 'text').splitlines():
            k, eq, v = l.strip().partition('=')
            if not eq or k not in keys: continue
            if v.count('|') == 1: v += '|'   # the mainland's left out: the same as Hong Kong's
            why = problem(v.strip())
            if why: bad[k] = f'{why}: {v}'
            else: good[k] = [x.strip().replace('羣', '群') for x in v.split('|')]
    with open(B.ZH, 'a', encoding='utf8') as f:
        for k, v in good.items():
            v = v + ['', ''] if len(v) == 1 else [v[0], *('' if x == v[0] else x for x in v[1:])]
            f.write('\t'.join([k.split('.')[0], keys[k], *v]) + '\n')
    print(f'{len(good)} meanings saved, {len(bad)} unusable, cost US${usd:.3f}')
    for k, v in list(bad.items())[:20]: print('  ', k, v)
    return len(good), usd


def main():
    a = argparse.ArgumentParser()
    a.add_argument('jmdict'); a.add_argument('--todo', action='store_true'); a.add_argument('--collect')
    a.add_argument('--all', action='store_true', help='not only the common words')
    a.add_argument('--limit', type=int, help='words, picked at random'); a.add_argument('--max-usd', type=float)
    a.add_argument('--model', default='claude-opus-5-6', choices=PRICE)
    a.add_argument('--usd-per-meaning', type=float, help='measured on a trial run; needed with --max-usd')
    o = a.parse_args()
    work = todo(B.load(o.jmdict)[1], o.all)
    n = sum(map(len, work))
    print(f'{len(work)} words, {n} meanings to translate')
    if o.todo: return
    keys = {k: h for w in work for k, h, _ in w}
    c = client()
    if o.collect: return collect(c, o.collect, keys, o.model)
    if o.limit: work = random.Random(7).sample(work, min(o.limit, len(work)))
    elif not (o.max_usd and o.usd_per_meaning): sys.exit('A full run needs --max-usd and --usd-per-meaning from a trial run')
    lines = [l for w in work for _, _, l in w]
    if o.max_usd and o.usd_per_meaning and len(lines) * o.usd_per_meaning > o.max_usd:
        sys.exit(f'would cost about US${len(lines) * o.usd_per_meaning:.2f}, over the limit')
    reqs = [dict(custom_id=f'c{i // CHUNK}', params=dict(model=o.model, max_tokens=16000, output_config={'effort': 'low'},
                 system=SYSTEM, messages=[{'role': 'user', 'content': '\n'.join(lines[i:i + CHUNK])}])) for i in range(0, len(lines), CHUNK)]
    b = c.messages.batches.create(requests=reqs)
    print('batch', b.id, len(reqs), 'requests', flush=True)
    good, usd = collect(c, b.id, keys, o.model)
    if good: print(f'US${usd / good:.6f} per meaning; all {n} would be about US${usd / good * n:.2f}')


if __name__ == '__main__': main()
