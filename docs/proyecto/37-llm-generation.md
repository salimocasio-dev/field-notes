# 37. Stories, goal packs and word pictures made by a language model: design and price

Story `#799` (Dec 3, 2026), brought up to date by story `#1206` (Dec 8, 2026). Epic `#788`. No code, no API call and no spend in these stories. Nothing on this page runs until Salim answers section 10.

Salim's words:

- "we need to implement an LLM for things like writing stories and for creating quick pictures to go with words using code." (Dec 3, 2026)
- The goal he typed in Palabras: "I want to be able to speak to my 1-year-old son around the house"

---

## 1. The short answer

| What the learner does | What comes back | Usual cost | Most it can cost |
| --- | --- | --- | --- |
| Taps "Write my story" | One new story at their level, from their words | **$0.040** | **$0.152** |
| Types a goal in Palabras | 12 to 20 words with meanings, one sentence each, and 2 short stories | **$0.070** | **$0.272** |
| Opens a word that has no picture | One picture the app draws from a recipe, made once and kept for everyone | **$0.046** | **$0.160** |
| Taps a word for its meaning | Offline dictionary in the app ([page 38](38-offline-dictionary.md)) | $0 | $0 |
| Anything in the Town | No language model, ever ([page 28](28-town-epics.md)) | $0 | $0 |

- **Model:** Claude Sonnet 5.5 (`claude-sonnet-5-5`) for all three, with a blind test first so you pick by reading (section 4).
- **Key:** on a small server of ours, never in the app (section 5).
- **Ceiling:** $2.00 a day and $10.00 a month for everybody together. At the ceiling the button says so calmly and nothing more is spent.
- **The 53 course words that still wait for a picture cost $0 here.** A coding agent draws them in a normal content story, the way it drew the 65 we have (`#378`). `historia/libros/word_assets/index.json` still marks those 53 `"espera": "pose"`, and the kid's poses they waited for are done (`#388`).

"Most it can cost" is a hard limit, not a guess. The server refuses a bigger request, caps the answer's length, and allows two tries.

## 2. What each one makes

### A story ("Write my story", Biblioteca)

Today the button builds a story on the phone from fixed plots (`story_generator.dart`, `story_plots.json`), checked against the learner's words.

- **Goes in:** the language, the level, the words the learner knows, the words due for practice, and up to 3 new words to teach.
- **Comes out:** a title and the text. A1: 60 to 90 words. A2: 120 to 180. B1: 250 to 350.
- **The app checks it with the rule it already has** (`meetsReadingCoverage` in `reading.dart`, and the 3-word limit in `story_generator.dart`): at least 98% of the words known, at most 3 new words, each new word used at least twice.
- **It is text only.** Reading it aloud would be a separate price and a separate yes.
- **It is kept on the phone.** Reading it again costs nothing.

### A goal pack (Palabras)

Today the goal box is hidden (`#955`). Goals typed before that are kept in storage, untouched, for this.

- **Goes in:** the goal as typed, the language, the level, the words the learner knows.
- **Comes out:** 12 to 20 words or short phrases for that goal. Each has its meaning and one sentence. Then 2 short stories that use only known words and pack words.
- **Opening it** shows the words and the two stories. Adding the pack puts its words into Repaso, the same way an added word goes in (`#701`).
- **The goal box comes back** only in a build that has the server (section 5). Without it, the box stays hidden.

### A word picture

- **Goes in:** the word, its meaning, the list of shapes the app can draw, and a few finished examples.
- **Comes out:** a recipe, which is a list of up to 40 shapes (ball, box, turned shape, rod, ground tile) with sizes, places and colours from our palette. `coqui_pixel` draws it, in the same style as our word pictures.
- **A recipe is data, never program code.** The app does not run anything a model wrote. Unknown shapes, sizes out of range and empty pictures are refused.
- **A word a picture cannot show** ("gracias", "pero") comes back as "no picture" and is not asked again.
- **Made once.** The server keeps the recipe by language and word. The next learner with that word costs $0.
- **These pictures only decorate the word's own sheet.** They are never an answer in a Repaso game until a person has looked at them and moved them into the course's word pictures. A wrong picture can then never mark a learner wrong.

## 3. How the prices are made

Sizes, in tokens. A token is a piece of a word, and Spanish takes more tokens per word than English. The answer's size includes the model's own thinking, which is billed too.

| | Usual in | Usual out | Most in | Most out | Tries |
| --- | --- | --- | --- | --- | --- |
| Story | 5,000 | 3,000 | 8,000 | 6,000 | 2 |
| Goal pack | 5,000 | 6,000 | 8,000 | 12,000 | 2 |
| Word picture | 8,000 | 3,000 | 10,000 | 6,000 | 2 |

The "usual" sizes are estimates until the test in section 4 measures them. The "most" sizes are what the server enforces.

Example, a story on Sonnet 5.5 ($2 per million in, $10 per million out):

- Usual: (5,000 × $2 + 3,000 × $10) over 1,000,000 = $0.010 + $0.030 = **$0.040**.
- Most: (8,000 × $2 + 6,000 × $10) over 1,000,000 = $0.076 a try. Two tries = **$0.152**.

The others the same way:

- Goal pack, usual: (5,000 × $2 + 6,000 × $10) over 1,000,000 = **$0.070**. Most: (8,000 × $2 + 12,000 × $10) over 1,000,000 = $0.136 a try, two tries = **$0.272**.
- Word picture, usual: (8,000 × $2 + 3,000 × $10) over 1,000,000 = **$0.046**. Most: (10,000 × $2 + 6,000 × $10) over 1,000,000 = $0.080 a try, two tries = **$0.160**.

### The same jobs on other models

Each cell is usual / most.

| Model | Price per million, in / out | Story | Goal pack | Word picture |
| --- | --- | --- | --- | --- |
| Claude Haiku 5.5 `claude-haiku-5-5` | $0.10 / $0.50 | $0.002 / $0.008 | $0.004 / $0.014 | $0.002 / $0.008 |
| Gemini 3.8 Flash `gemini-3.8-flash`, until Dec 31, 2026 | $0.75 / $3.75 | $0.015 / $0.057 | $0.026 / $0.102 | $0.017 / $0.060 |
| Gemini 3.8 Flash, from Jan 1, 2027 | $1.50 / $7.50 | $0.030 / $0.114 | $0.053 / $0.204 | $0.035 / $0.120 |
| Gemini 4 Hydrogen `gemini-4-hydrogen` | $1.50 / $7.50 | $0.030 / $0.114 | $0.053 / $0.204 | $0.035 / $0.120 |
| **Claude Sonnet 5.5 `claude-sonnet-5-5`** | **$2 / $10** | **$0.040 / $0.152** | **$0.070 / $0.272** | **$0.046 / $0.160** |
| Claude Opus 5.5 `claude-opus-5-5` | $4 / $20 | $0.080 / $0.304 | $0.140 / $0.544 | $0.092 / $0.320 |

Prices read again on **Dec 8, 2026**, unchanged since Dec 3, on [Anthropic's price page](https://platform.claude.com/docs/en/about-claude/pricing) and [Google's price page](https://aistudio.google.com/docs/pricing). Standard price, because the learner is waiting. The half-price batch mode is for jobs nobody waits for. Haiku 5.5's price is for requests under 100,000 tokens, and ours are all far under that. Google's page says its output price includes thinking.

## 4. Why Sonnet 5.5, and the test that can change it

A learner reads these stories with no person checking them first. The Spanish has to be natural and Puerto Rican, and simple without sounding broken. Fixed rules can check the word list. They cannot check whether it sounds right. So I start in the middle of the price range and not at the bottom.

The cheapest model costs a twentieth of it. If you cannot tell the stories apart, we should take the cheaper one.

**The test:** the same 5 story requests go to Haiku 5.5, Gemini 3.8 Flash, Sonnet 5.5 and Opus 5.5. That is 20 stories, one try each. You read them with the model names hidden and pick. Usual cost **$0.69**. Most it can cost **$1.31**. From Jan 1, 2027, Gemini 3.8 Flash's price doubles, and the test then costs $0.76 usually and **$1.45** at most. It counts inside the first month's $10.00.

- If you pick Sonnet 5.5 or a cheaper model, it goes ahead under your yes of section 10, at that model's prices from the table.
- If you pick Opus 5.5, the prices go up, so I ask you again before building.

The model is one setting on the server, so changing it later needs no new app.

## 5. Where the key lives

The app never holds a key. It asks our server, and the server asks the model.

**The server.** A small Cloudflare Worker of its own, like the caption helper in `feature_video/tool/caption_worker/`, on Cloudflare's free plan ($0 a month). The call server of [page 25](25-call-token-server.md) (`#72`) is not built yet, so this one does not wait for it. It uses page 25's sign-in (a tester code now, the account sign-in later) and the same shape, so the two can become one server when `#72` is built.

`POST /v1/generate`, with the same `Authorization: Bearer <credential>` header as page 25.

| Field | Meaning |
| --- | --- |
| `kind` | `story`, `goalPack` or `wordPicture` |
| `language`, `level` | `es`, `a2` |
| `knownWords`, `dueWords`, `newWords` | lists of words. At most 1,000, 40 and 3 |
| `goal` | goal pack only. At most 200 characters |
| `word`, `meaning` | word picture only |
| `retryOf`, `problems` | the second try only: the first answer's id, and what failed, such as words that are not known |

- **The server writes the instructions to the model.** The app cannot send its own. The goal and the words are passed as data, and the server ignores any instruction inside them.
- **The server fixes** the model, the size limits and the number of tries, and asks for an answer in a fixed JSON shape. It stops waiting for the model after 60 seconds, which counts as a failed try.
- **The key** is a new Anthropic key used only by this server, named `ANTHROPIC_API_KEY` in Worker Secrets. It is not the key the pull request reviews use. Its monthly spending limit is set to $10.00 on Anthropic's own page, so a mistake of ours cannot pass the ceiling. Not in Git, the app, Drive or the logs.
- **The address** comes in when the app is built (`--dart-define=COQUI_GENERATE_URL=...`). If it is missing, "Write my story" keeps building stories on the phone, the goal box stays hidden, and words without a picture stay as they are.
- **Refusals** use page 25's codes (`401`, `429`, `503`), plus `422 generation_failed`.

**What leaves the phone:** language, level, word lists, and the goal if the learner typed one. No name, no account data, no saved game. A goal can be personal ("my 1-year-old son"), so the goal box says it is sent to write the pack, and the server does not keep it. Before anyone but Salim uses this, someone reads the provider's data rules and adds them to the privacy page.

## 6. What the learner sees

### While it is being made

- **A story.** The button changes to "Writing your story…" and cannot be tapped again. Under it: "This can take up to a minute." The button pulses softly, and stays still when the phone asks for less motion. The learner can close the sheet. The story still arrives and waits on the shelf as the newest one.
- **When the story arrives,** it opens in the reader. It is kept on the phone.
- **A goal pack.** The same, with "Making your pack…". When it arrives, the pack opens: its words, then its two stories, then "Add these words".
- **A word picture.** No waiting screen. The word's sheet shows the word without a picture, as today. If the picture arrives while the sheet is open, it fades in. Otherwise it is there next time.

### When it fails

The learner never sees an error code, a half story, or a story that failed a check (section 7). A story that fails always leaves the learner with something to read: the story the phone builds today, from the same words.

| What happened | What the learner sees |
| --- | --- |
| No internet, or the server cannot be reached | "Couldn't reach the story writer. Here's one from your words." Then the phone's story. |
| Both tries failed the checks, or the model took too long | "Couldn't write a new one this time. Here's one from your words." Then the phone's story. |
| The learner used up today's 3 stories | "That's all the new stories for today. More tomorrow. Here's one from your words." Then the phone's story. |
| Everyone's daily or monthly ceiling is reached | "New stories are resting until tomorrow. Here's one from your words." (until the 1st, for the monthly one). Then the phone's story. |
| A goal pack fails for any of these | "Couldn't make your pack right now. Your goal is saved. Try again later." |
| A word picture fails for any of these | Nothing. The word stays without a picture, as today. |

A failed story or pack does not use up one of the learner's own. Its money still counts toward the ceiling.

## 7. Limits

| | Limit | At the limit |
| --- | --- | --- |
| Per person, per day | 3 stories, 1 goal pack, 5 pictures | section 6 |
| Everyone, per day | **$2.00** | section 6 |
| Everyone, per month | **$10.00** | section 6, until the 1st |

- One person using everything in one day usually costs $0.42, and $1.53 at most.
- Before each request the server sets aside the most it could cost, then puts back what was not used. Requests at the same moment cannot go past the ceiling together.
- The key's own limit on Anthropic's page is a second lock at the same $10.00.

## 8. What is checked before a learner sees anything

Fixed rules, no second model:

1. The answer has the right shape and the right lengths.
2. The words pass the app's reading rule (section 2). If not, one more try with the failing words named.
3. No pet names, no *vosotros*, no English inside the Spanish text, and nothing religious.
4. For a picture: known shapes, inside the frame, not empty.

## 9. Build stories, for the board after your yes

One story per lane. Each is put on the board after your yes, with Salim's words, a "Done when" and its lane. In this order:

1. **`content`**: draw the 53 waiting word pictures (`espera: "pose"` in `historia/libros/word_assets/index.json`) the way `#378` drew 65. $0. Needs none of the rest.
2. **`tool`**: the blind test of section 4. It prints the cost first and stops at $1.45. It writes the 20 stories with the model names hidden. Runs once the key exists.
3. **`coqui_platform`**: the server of section 5, in `coqui_platform/tool/generate_worker/`, with the limits of section 7 and a test that runs it with a fake model.
4. **`coqui_contracts`** (owner-approved, does not merge itself): the word-picture recipe type, which refuses unknown shapes, sizes out of range and empty pictures.
5. **`coqui_wiring`**: an optional `Services.contentGenerator`, empty by default like `Services.videoShelf`, with its request and answer types.
6. **`coqui_platform`**: the app's client for the server, read from `COQUI_GENERATE_URL`.
7. **`app`**: the shell fills `Services.contentGenerator` only when the address is set.
8. **`feature_library`**: "Write my story" uses it, with the waiting and failures of section 6 and the checks of section 8.
9. **`feature_words`**: the goal box comes back when the generator is there, a goal opens a pack, and "Add these words" puts them into Repaso.
10. **`coqui_pixel`**: draw a recipe in our word-picture style.
11. **`feature_words`**: the word's sheet shows the drawn picture (section 6).

What only you do after the yes: make the Anthropic key with its $10.00 limit, and put the server on your Cloudflare account (free plan, $0), the same way as the caption helper.

## 10. Salim's yes or no

**Yes or no:** build stories, goal packs and word pictures on Claude Sonnet 5.5, at **$0.040 a story, $0.070 a goal pack and $0.046 a word picture** (never more than $0.152, $0.272 and $0.160), with a ceiling of **$10.00 a month** ($2.00 a day), starting with the blind test (at most $1.45, inside that $10.00)?

- **Yes:** the stories of section 9 go on the board.
- **No:** nothing is built and nothing is spent.
