# Writing the bundled 日文課程 lessons

The app (iOS, `JPYue/Course.swift`) ships a Japanese course for Hong Kong Cantonese speakers, JLPT N5 → N1.
The plan of every lesson (title, vocabulary theme, grammar points in order) is in `tools/course_skeleton.json`.
Each lesson is one file `JPYue/CourseData/course-<id>.json` (e.g. `course-N5-1.json`); each level's
end-of-level test is `JPYue/CourseData/course-test-<level>.json`.

You are an experienced Japanese teacher. Write everything yourself, from your own knowledge.
Do not copy any textbook or published course; do not fetch anything from the web.

## Language

- All meanings, explanations and translations: **colloquial Hong Kong Cantonese in Traditional Chinese**
  (係、唔、咗、嘅、喺、佢、啲、冇、嘢、乜嘢、點解、邊個). Not Mandarin (不/是/的/了/在/他 as Mandarin grammar), not Simplified.
- Japanese: natural, correct, at the lesson's level (earlier levels' words and grammar are fine in examples).

## Furigana (checked by the validator)

Every run of kanji in any Japanese field is followed immediately by its hiragana reading in square brackets:
`私[わたし]は学生[がくせい]です。`　`食[た]べます`　`毎朝[まいあさ]七時[しちじ]に起[お]きます。`

- Reading right after the kanji run, before any okurigana: `食[た]べる`, never `食べ[たべ]る`.
- Readings are hiragana only (also for 々: `時々[ときどき]`; for numbers written in kanji: `三[みっ]つ`).
- Kana and Latin letters/Arabic numerals get no brackets (`5時[じ]`, `ＣＤ`).
- A kanji run that needs to be split for correct readings may be split: `日本[にほん]語[ご]` or `日本語[にほんご]` both fine.
- Cantonese fields (`yue`, `meaning`, `form`, `why`, `mistake`, `pos`, `choices`) never have brackets.
- Japanese fields: `w`, `ex.ja`, grammar `ex[].ja`, `passage`, `audio`, and `q` of `fill` items.
  `q` of `mc`/`listen`/`read` items is usually Cantonese; put readings only on the Japanese words in it
  (`「学生[がくせい]」係咩意思？`).

## Lesson file schema (exactly these keys)

```json
{
  "vocab": [
    {"w": "学生[がくせい]", "pos": "名詞", "yue": "學生",
     "ex": {"ja": "私[わたし]は学生[がくせい]です。", "yue": "我係學生。"}}
  ],
  "grammar": [
    {"p": "AはBです", "meaning": "A係B", "form": "名詞＋は＋名詞＋です",
     "yue": "2–4 句廣東話解釋，有需要就同廣東話比較。",
     "mistake": "香港人常犯嘅錯誤同改正方法。",
     "ex": [{"ja": "…", "yue": "…"}, {"ja": "…", "yue": "…"}, {"ja": "…", "yue": "…"}]}
  ],
  "quiz": [
    {"kind": "mc", "q": "「学生[がくせい]」係咩意思？", "audio": null,
     "choices": ["老師", "學生", "醫生", "公司職員"], "answer": 1, "why": "学生＝學生。"}
  ]
}
```

### vocab
- Count: **N5 40, N4 45, N3 60, N2 60, N1 60** words per lesson (at least that; not more than +5).
- Words that fit the lesson's theme and level (JLPT-level usage; everyday, useful). Mix nouns, verbs,
  adjectives, adverbs, set phrases as suits the theme. Also include the words needed for the lesson's grammar.
- **No word may appear in two lessons** (whole course, all levels). Take only words that clearly belong to
  *your* lesson's theme; the same word in another spelling also counts as a repeat (のど / 喉, 散歩 / 散歩する,
  絶対 / 絶対に) — the validator checks readings too; leave general words to the lesson whose theme they fit best (see other lessons'
  themes in the skeleton). Higher levels: do not re-teach words a learner would have met at lower levels.
- `w`: dictionary form (verbs in 辭書形, i-adjectives with い, na-adjectives without な), with readings.
  Words normally written in kana stay in kana (`ここ`, `とても`, `パン`).
- `pos` in Cantonese: 名詞、動詞（五段）、動詞（一段）、動詞（不規則）、い形容詞、な形容詞、副詞、代名詞、
  連體詞、接續詞、感嘆詞、助數詞、疑問詞、表現 …
- `yue`: short Cantonese meaning (several meanings separated by 、).
- `ex`: one short natural example sentence **using the word**, with Cantonese translation.

### grammar
- One entry per grammar point of the lesson, **in skeleton order, `p` copied exactly** from the skeleton.
- `meaning` short Cantonese meaning; `form` 接續 (e.g. `動詞て形＋ください`); `yue` clear explanation
  (2–4 sentences, written fresh, compare with Cantonese where it helps); `mistake` a real common mistake
  Cantonese speakers make + the fix; `ex` **exactly 3** sentences, simple → natural everyday.

### quiz (exactly 8, about this lesson's words and grammar)
- 3 × `mc`: meaning of a word / pick the right word (Cantonese question, choices Cantonese or Japanese plain text).
- 3 × `fill`: a Japanese sentence (with readings) containing `＿＿` where the missing grammar part or word goes;
  choices are what goes in the gap (plain kana/kanji, no brackets).
- 2 × `listen`: `audio` = a short Japanese sentence (with readings) that the app reads aloud; `q` in Cantonese
  (e.g. 「佢講咩？」); choices Cantonese.
- `audio` is `null` except for `listen`. 4 distinct choices; `answer` 0-based index; **exactly one choice is
  correct** (distractors must be clearly wrong, not merely less natural). Spread the answer position (0–3).
- `why`: one Cantonese sentence explaining the answer.

## Level test schema (`course-test-<level>.json`)

```json
{"passage": "a short level-appropriate Japanese text with readings",
 "items": [ {"kind": "mc"|"fill"|"read"|"listen", "q": "", "audio": null, "choices": ["","","",""], "answer": 0, "why": ""} ]}
```
- Exactly 20 items: 6 mc (vocabulary), 6 fill (grammar), 4 read (questions in Cantonese about the passage),
  4 listen (audio = sentence or short exchange). Cover the whole level. Passage: N5/N4 4–6 sentences, N3+ 8–12.

## Check

`python3 tools/validate_course.py <LEVEL>` (from `ios/`) checks parsing, furigana, counts, duplicates across
lessons, grammar points vs skeleton and quiz shape. Fix every ERROR in your files. Errors from lessons that are
not yours (missing files of other writers, duplicates in other lessons) can be ignored.
Write the JSON with a real JSON encoder or carefully by hand; it must parse.

## Readings in exercises (build 38)

Learners must see readings on **all Japanese** in exercises, not only in example sentences:

- `choices`: a Japanese option carries readings like any Japanese text: `看護師[かんごし]`, `医者[いしゃ]`,
  `食[た]べます`. Cantonese options stay plain (`醫生`, `學生`). Decide by meaning: in 「「護士」日文係邊個？」 the
  options are Japanese; in 「「銀行[ぎんこう]」係咩意思？」 they are Cantonese.
- `q` and `why` (Cantonese with Japanese inside): every Japanese word gets its reading, Cantonese never does:
  `看護師[かんごし]＝護士；医者[いしゃ]係醫生。`. Japanese written in kanji only (医者, 日本) needs it too —
  the validator can't always tell, so judge each one.
- **Reading questions** (the item tests how a word is read — 「「学生」點讀？」 with kana options, or 「「がくせい」
  漢字點寫？」 with kanji options): still write all readings in the data, and add `"rq": true` to the item.
  The app hides every reading of that item until the learner answers, then shows them.
  (For "which kanji is がくせい", the kanji options carry readings too; they are hidden until answered.)

## Exercise banks (build 40)

The app no longer shows a fixed 8-question quiz. Each lesson's `quiz` is a **bank of 30–40 items**; a practice
session draws 10 at random (mistakes come up more often), shuffles question order **and option positions**, and
the learner can also do all of them or only the ones they got wrong. So:

- **Never rely on option position** ("以上皆是", "A同B都啱", "唔係上面任何一個" are forbidden), and every item must
  make sense on its own, in any order, without the item before it.
- **Exactly one correct answer**, and wrong options that are plausible for a learner (same word class, same
  conjugation form, similar meaning or similar reading) but clearly wrong to a teacher.
- Keep the existing items (fix them only if wrong) and add new ones. Aim for ~32 per lesson:

| kind | how many | what |
|---|---|---|
| `mc` | 10–12 | vocab: 「「X[よみ]」係咩意思？」 (Cantonese options) and 「「Cantonese」日文係邊個？」 (Japanese options with readings) |
| `mc` + `"rq": true` | 3–4 | reading: 「「学生」點讀？」 with 4 hiragana options (`q` still carries 学生[がくせい]; the app hides readings until answered), or 「「がくせい」漢字點寫？」 with kanji options carrying readings |
| `fill` | 7–9 | grammar/particles/conjugation in a Japanese sentence with ＿＿; tag with `"g": "<grammar p exactly as in the lesson>"` |
| `listen` | 4–6 | `audio` (Japanese with readings) + `audioYue` (its Cantonese) + q 「佢講咩？」/a question; Cantonese options |
| `order` | 3–5 | put a sentence in order, see below; tag `g` when it practises a grammar point |

- **Every vocab word of the lesson must appear in at least one item** (in `q`, `choices`, `audio` or `parts`;
  a conjugated form is fine). The validator checks this.
- **Every grammar point needs ≥3 items tagged `"g"`** (fill or order, or mc/listen that really test it).
- No two items may ask the same thing.

`order` item:
```json
{"kind": "order", "q": "排好呢句：「我聽日去東京。」", "parts": ["明日[あした]", "東京[とうきょう]", "へ", "行[い]きます"],
 "answer": 0, "choices": [], "audioYue": "我聽日去東京。", "g": "〜へ／に 行きます", "why": "時間＋地方＋へ＋行きます。"}
```
`parts` are in the **correct** order (the app shuffles them), 3–8 pieces, no two pieces the same, each piece with
readings; choose pieces so that **only one order** is natural Japanese (don't split where two orders both work,
e.g. two time/place phrases that can swap — merge them into one piece instead). `audioYue` = the Cantonese meaning.

**Level tests:** `items` is a bank of **60–100** (keep the 20 there): ≥15 mc, ≥15 fill, ≥10 listen (with audioYue),
≥6 `read` on the `passage` (a test draws 4 read + 16 others). You may lengthen the passage so it supports the extra
read questions (keep the existing read questions correct). Test items cover the whole level's vocab and grammar.

## 延伸生字 — extension words (build 41+)

To reach the real scope of each level, every lesson gets a second word list, `extra`, shown collapsed under the
lesson's own words, with its own practice bank `extraQuiz`. Both are new top-level keys in the lesson file:

```json
{"vocab": [...], "grammar": [...], "quiz": [...],
 "extra": [ {same shape as vocab: w, yue, pos, ex{ja,yue}} ],
 "extraQuiz": [ {same shape as quiz items} ]}
```

- **Words:** real words at **this level** (not easier: anything a learner of the earlier levels must already know
  is not an extension word here; not harder either), on or near the lesson's theme, the ones a learner at this level
  most needs (frequency first: everyday, news, work, study). Same quality rules as `vocab`: readings, natural
  Cantonese meaning, part of speech, one natural example sentence that uses the word, with readings and Cantonese.
- **No duplicates anywhere in the course** (any lesson's `vocab` or `extra`, any level, any spelling). Check with
  `python3 tools/list_words.py` (every word already in the course, with readings) before choosing, and the validator.
- **`extraQuiz`:** about one item per 3 extra words; **every extra word must appear in some item** (q, choices,
  audio or parts). Mostly `mc` (「X[よみ]」係咩意思？ with Cantonese options; 「Cantonese」日文係邊個？ with four extra
  words as options), some `fill` (the word in a sentence), some `listen` (audio + audioYue), a few `"rq": true`
  reading questions. No `read`. Same one-correct-answer and readings rules as the main quiz; no `g` needed.

## 國語版 — standard written Chinese (build 46+)

The course files stay in Cantonese. Each `CourseData/course-*.json` gets a map `CourseData/zh-course-*.json`
`{"<Cantonese string>": "<國語 string>"}` covering every string under the Chinese keys
(`yue pos meaning mistake form audioYue choices q why`). Lesson titles, themes and grammar labels (from
`Course.swift`, plus grammar `p` labels with a note in brackets) are in `CourseData/zh-titles.json`. Grammar
labels are review-card ids, so they are only swapped on screen.

When 「我嘅語言」 is 國語 the app swaps those strings while loading (`CourseZh.localize`); Japanese keys
(`w ja audio parts passage`) are never touched. 簡體 is made on the device, leaving Japanese runs (kana, readings in
[]) as written. The 「國語版整緊」 note goes away per level once every lesson and the test of that level have a map.

    python3 tools/zh_course.py todo course-N5-3       # strings still to translate, with context
    python3 tools/zh_course.py merge course-N5-3 part.json
    python3 tools/zh_course.py check N5 N4             # levels listed must be complete; 0 errors to ship
    python3 tools/zh_course.py stats

`check` flags Cantonese words in a 國語 string, Japanese runs that changed, a different number of lines, and
answer choices that became the same. If a course file changes later, `todo` lists the new strings and `check`
warns about map entries no longer used.

## 進階專題 packs (build 53+)

After N1 the course has topic packs for real-life use. Pack ids are `P1`, `P2`, …; lessons are `course-P1-1.json`
etc., planned in `tools/course_skeleton.json` like the levels. Same lesson schema and quality rules as above, with:

- Learners have finished N1 (or are close): the Japanese is natural, real-world (business, clinic, estate agent…),
  as a Japanese person would really say or write it. Cantonese explanations say *when* to use each expression,
  to whom, and what would sound rude or too stiff.
- `vocab`: **20–25** words/set phrases per lesson, the ones most needed for the lesson's situation. Set phrases
  (`表現`) are welcome (`お世話[せわ]になっております`). Prefer words not taught yet (`tools/list_words.py`); a key
  term already taught in N5–N1 may be repeated when the lesson can't do without it (the validator only warns), but
  never a word another pack lesson already has. No `extra` / `extraQuiz`.
- `grammar`: the lesson's 表現 points, `p` copied exactly from the skeleton, same fields (`meaning`, `form`, `yue`,
  `mistake`, 3+ `ex`). `form` may describe the situation/structure instead of a conjugation.
- `quiz`: bank of 30–36, same mix rules (≥8 mc, ≥6 fill, ≥4 listen with audioYue, ≥3 order, ≥3 rq, each 表現 ≥3
  items tagged `g`, every vocab word in some item). Good pack items: choose the right keigo for the situation, spot
  the expression that would be rude, complete an email or phone line.
- No level test for packs.
- Check: `python3 tools/validate_course.py P1` — 0 errors.
