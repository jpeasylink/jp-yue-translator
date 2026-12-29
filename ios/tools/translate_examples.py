#!/usr/bin/env python3
"""Translate the example sentences that have no Chinese on Tatoeba, once, with Claude's half-price batches → examples-zh.tsv.

  python3 build_examples.py DIR todo > todo.tsv                        number, Japanese, English
  python3 translate_examples.py todo.tsv --limit 300                   a trial, prints the real cost
  python3 translate_examples.py todo.tsv --max-usd 14 --usd-each N     the rest; doesn't start if it would go over
  python3 translate_examples.py todo.tsv --collect msgbatch_…          pick up a batch after an interruption

Key and setup: see translate_dict.py. Sentences already in examples-zh.tsv are not sent again. Then run build_examples.py.
"""
import argparse, os, random, sys, time
from translate_dict import PRICE, client, problem

ZH = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'examples-zh.tsv')
MODEL, CHUNK = 'claude-opus-5-6', 100
SYSTEM = '''You translate Japanese example sentences of a dictionary into Chinese for learners in Hong Kong, Taiwan and mainland China.

Each input line: number | Japanese sentence | an English translation by a volunteer

For every input line write exactly one output line, in the same order, nothing else:
number=HK
or, only when Taiwan or the mainland uses a different word:
number=HK|TW|CN
The App converts traditional to simplified by itself, so leave a field empty when it would be the HK wording in other characters. Most lines need HK only.
12=他每天坐巴士上學。|他每天搭公車上學。|他每天坐公交车上学。

HK: Traditional characters, standard written Chinese with Hong Kong vocabulary and the everyday forms 群 裏 着, never colloquial Cantonese (no 嘅 唔 係 咗).
TW: Traditional characters, Taiwan vocabulary. CN: Simplified characters, mainland vocabulary.

- Translate the Japanese. The English only helps with what is ambiguous; it is sometimes loose or wrong, and then the Japanese decides.
- Natural Chinese that stays close to the Japanese, so a learner can match the words. Keep its level of politeness, tense and who does what.
- Write foreign names the usual Chinese way (トム 湯姆, メアリー 瑪麗); keep Japanese names in kanji.
- Use Chinese punctuation. Do not use | or = or line breaks inside a translation, add no notes, and leave no kana in it unless the sentence is about the kana.'''


def rows(path): return [l.rstrip('\n').split('\t') for l in open(path, encoding='utf8')] if os.path.exists(path) else []


def collect(c, batch, want):
    while (b := c.messages.batches.retrieve(batch)).processing_status != 'ended':
        print('waiting', b.request_counts.processing, 'left', flush=True)
        time.sleep(30)
    good, bad, usd = {}, {}, 0.0
    for r in c.messages.batches.results(batch):
        if r.result.type != 'succeeded': print('failed request', r.custom_id, r.result.type); continue
        m = r.result.message
        usd += (m.usage.input_tokens * PRICE[MODEL][0] + m.usage.output_tokens * PRICE[MODEL][1]) / 1e6
        if m.stop_reason != 'end_turn': print('stopped early', r.custom_id, m.stop_reason)
        for l in ''.join(x.text for x in m.content if x.type == 'text').splitlines():
            k, eq, v = l.strip().partition('=')
            if not eq or k not in want: continue
            if v.count('|') == 1: v += '|'   # the mainland's left out: the same as Hong Kong's
            why = problem(v.strip())
            if why: bad[k] = f'{why}: {v}'
            else: good[k] = [x.strip().replace('羣', '群') for x in v.split('|')]
    with open(ZH, 'a', encoding='utf8') as f:
        for k, v in good.items():
            v = v + ['', ''] if len(v) == 1 else [v[0], *('' if x == v[0] else x for x in v[1:])]
            f.write('\t'.join([k, *v]) + '\n')
    print(f'{len(good)} sentences saved, {len(bad)} unusable, cost US${usd:.3f}')
    for k, v in list(bad.items())[:20]: print('  ', k, v)
    return len(good), usd


def main():
    a = argparse.ArgumentParser()
    a.add_argument('todo'); a.add_argument('--collect'); a.add_argument('--limit', type=int)
    a.add_argument('--max-usd', type=float); a.add_argument('--usd-each', type=float)
    o = a.parse_args()
    done = {r[0] for r in rows(ZH)}
    work = [r for r in rows(o.todo) if r[0] not in done]
    print(len(work), 'sentences to translate')
    c, want = client(), {r[0] for r in work}
    if o.collect: return collect(c, o.collect, want)
    if o.limit: work = random.Random(7).sample(work, min(o.limit, len(work)))
    elif not (o.max_usd and o.usd_each): sys.exit('A full run needs --max-usd and --usd-each from a trial run')
    elif len(work) * o.usd_each > o.max_usd: sys.exit(f'would cost about US${len(work) * o.usd_each:.2f}, over the limit')
    lines = [' | '.join(r).replace('=', '＝') for r in work]
    b = c.messages.batches.create(requests=[
        dict(custom_id=f'c{i // CHUNK}', params=dict(model=MODEL, max_tokens=16000, output_config={'effort': 'low'}, system=SYSTEM,
             messages=[{'role': 'user', 'content': '\n'.join(lines[i:i + CHUNK])}])) for i in range(0, len(lines), CHUNK)])
    print('batch', b.id, flush=True)
    good, usd = collect(c, b.id, want)
    if good: print(f'US${usd / good:.6f} each')


if __name__ == '__main__': main()
