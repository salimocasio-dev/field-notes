# 37. Stories, goal packs and word pictures made by a language model: design and price

Story `#799`, epic `#788`. Written Dec 3, 2026. No code, no API call and no spend in this story. Nothing on this page runs until Salim answers section 8.

Salim's words:

- "we need to implement an LLM for things like writing stories and for creating quick pictures to go with words using code." (Dec 3, 2026)
- The goal he typed in Palabras: "I want to be able to speak to my 1-year-old son around the house"

---

## 1. The short answer

| What the learner does | What comes back | Usual cost | Most it can cost |
| --- | --- | --- | --- |
| Taps "Write my story" | One new story at their level, from their words | **$0.040** | **$0.152** |
| Types a goal in Palabras | 12 to 20 words with meanings, one sentence each, and 2 short stories | **$0.070** | **$0.272** |
| Adds a word that has no picture | One picture the app draws from a recipe, made once and kept for everyone | **$0.046** | **$0.160** |
| Taps a word for its meaning | Offline dictionary in the app (`#701`) | $0 | $0 |
| Anything in the Town | No language model, ever ([page 28](28-town-epics.md)) | $0 | $0 |

- **Model:** Claude Sonnet 5.5 (`claude-sonnet-5-5`) for all three, with a blind test first so you pick by reading (section 4).
- **Key:** on the small server of `#72`, never in the app.
- **Ceiling:** $2.00 a day and $10.00 a month for everybody together. At the ceiling the button says so calmly and nothing more is spent.
- **The 53 course words that still wait for a picture cost $0 here.** A coding agent draws them in a normal content story, the way it drew the 65 we have (`#378`). The kid's poses they waited for are done (`#388`).

"Most it can cost" is a hard limit, not a guess. The server refuses a bigger request, caps the answer's length, and allows two tries.

## 2. What each one makes

### A story ("Write my story", Biblioteca)

Today the button picks from 40 fixed texts.

- **Goes in:** the language, the level, the words the learner knows, the words due for practice, and up to 3 new words to teach.
- **Comes out:** a title and the text. A1: 60 to 90 words. A2: 120 to 180. B1: 250 to 350.
- **The app checks it with the rule it already has** (`meetsReadingCoverage` in `reading.dart`, and the 3-word limit in `story_generator.dart`): at least 98% of the words known, at most 3 new words, each new word used at least twice.
- **It is text only.** Reading it aloud would be a separate price and a separate yes.

### A goal pack (Palabras)

Today a goal is saved and nothing happens with it.

- **Goes in:** the goal as typed, the language, the level, the words the learner knows.
- **Comes out:** 12 to 20 words or short phrases for that goal. Each has its meaning and one sentence. Then 2 short stories that use only known words and pack words.
- **Opening it** shows the words and the two stories. Adding the pack puts its words into Repaso, the same way an added word goes in (`#701`).

### A word picture

- **Goes in:** the word, its meaning, the list of shapes the app can draw, and a few finished examples.
- **Comes out:** a recipe, which is a list of up to 40 shapes (ball, box, turned shape, rod, ground tile) with sizes, places and colours from our palette. `coqui_pixel` draws it, in the same style as our word pictures.
- **A recipe is data, never program code.** The app does not run anything a model wrote. Unknown shapes, sizes out of range and empty pictures are refused.
- **A word a picture cannot show** ("gracias", "pero") comes back as "no picture" and is not asked again.
- **Made once.** The server keeps the recipe by language and word. The next learner with that word costs $0.
- **These pictures only decorate the word's own sheet.** They are never an answer in a Repaso game until a person has looked at them and moved them into `content/`. A wrong picture can then never mark a learner wrong.

## 3. How the prices are made

Sizes, in tokens (a token is about three quarters of an English word, and less in Spanish). The answer's size includes the model's own thinking, which is billed too.

| | Usual in | Usual out | Most in | Most out | Tries |
| --- | --- | --- | --- | --- | --- |
| Story | 5,000 | 3,000 | 8,000 | 6,000 | 2 |
| Goal pack | 5,000 | 6,000 | 8,000 | 12,000 | 2 |
| Word picture | 8,000 | 3,000 | 10,000 | 6,000 | 2 |

The "usual" sizes are estimates until the test in section 4 measures them. The "most" sizes are what the server enforces.

Example, a story on Sonnet 5.5 ($2 per million in, $10 per million out):

- Usual: 5,000 × $2 + 3,000 × $10, over 1,000,000 = $0.010 + $0.030 = **$0.040**.
- Most: (8,000 × $2 + 6,000 × $10) over 1,000,000 = $0.076 a try. Two tries = **$0.152**.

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

Prices read on Dec 3, 2026 on [Anthropic's page](https://platform.claude.com/docs/en/about-claude/pricing) and [Google's page](https://aistudio.google.com/docs/pricing). Standard price, because the learner is waiting. The half-price batch mode is for jobs nobody waits for.

## 4. Why Sonnet 5.5, and the test that can change it

A learner reads these stories with no person checking them first. The Spanish has to be natural and Puerto Rican, and simple without sounding broken. Fixed rules can check the word list. They cannot check whether it sounds right. So I start in the middle of the price range and not at the bottom.

The cheapest model costs a twentieth of it. If you cannot tell the stories apart, we should take the cheaper one.

**The test:** the same 5 story requests go to Haiku 5.5, Gemini 3.8 Flash, Sonnet 5.5 and Opus 5.5. That is 20 stories, one try each. You read them with the model names hidden and pick. Usual cost **$0.69**. Most it can cost **$1.31**.

The model is one setting on the server, so changing it later needs no new app.

## 5. Where the key lives

The app never holds a key. It asks our server, and the server asks the model. This is the same Cloudflare Worker, the same sign-in code and the same counters as the call server ([page 25](25-call-token-server.md), `#72`), with one more address.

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
- **The server fixes** the model, the size limits and the number of tries, and asks for an answer in a fixed JSON shape.
- **The key** is `ANTHROPIC_API_KEY`, in Worker Secrets. Not in Git, the app, Drive or the logs.
- **The address** comes in when the app is built (`--dart-define=COQUI_GENERATE_URL=...`). If it is missing, "Write my story" keeps today's 40 texts, and goals and pictures stay as they are.
- **Refusals** use page 25's codes (`401`, `429`, `503`), plus `422 generation_failed`.

**Hosting:** $0 a month to start, on the same plan as the call server. Waiting for the model does not use up the free plan's computing limit. If the call server moves to the $5 a month plan, this shares it.

**What leaves the phone:** language, level, word lists, and the goal if the learner typed one. No name, no account data, no saved game. A goal can be personal ("my 1-year-old son"), so the goal box says it is sent to write the pack, and the server does not keep it. Before anyone but Salim uses this, someone reads the provider's data rules and adds them to the privacy page.

## 6. Limits

| | Limit | At the limit |
| --- | --- | --- |
| Per person, per day | 3 stories, 1 goal pack, 5 pictures | "That's all for today. More tomorrow." |
| Everyone, per day | **$2.00** | "Not available right now. Try again tomorrow." |
| Everyone, per month | **$10.00** | the same line, until the 1st |

- One person using everything in one day usually costs $0.42, and $1.53 at most.
- Before each request the server sets aside the most it could cost, then puts back what was not used. Requests at the same moment cannot go past the ceiling together.
- A failed story does not use up one of the learner's three. Its money still counts toward the ceiling.

## 7. What is checked before a learner sees anything

Fixed rules, no second model:

1. The answer has the right shape and the right lengths.
2. The words pass the app's reading rule (section 2). If not, one more try with the failing words named.
3. No pet names, no *vosotros*, no English inside the Spanish text, and nothing religious.
4. For a picture: known shapes, inside the frame, not empty.

If the second try fails: "Couldn't write it this time. Try again later." The learner never sees a story that failed a check.

## 8. Salim's answers

- [ ] Yes to the test of section 4: 20 stories, up to **$1.31**.
- [ ] After I pick a model, yes to building it with these ceilings: **$2.00 a day, $10.00 a month**. Or my numbers: $____ a day, $____ a month.
- [ ] Yes to drawing the 53 waiting course words with a coding agent, **$0** in API cost.
- [ ] Changes: ______

The test needs a key with a spending limit set on the provider's own page, so a mistake of ours cannot pass it. You make the key, and it goes into Worker Secrets.

## 9. Build order after the yes

One story per lane, in this order.

1. `content`: the 53 waiting word pictures (`#377`). It needs none of the rest.
2. `tool`: the section 4 test. It prints the cost first and stops at $1.31.
3. `coqui_contracts`: an optional `ContentGenerator` on `Services`, and the recipe type.
4. The server address, next to the call server (`#72`).
5. `coqui_platform`: the client for it. `app`: wire it.
6. `feature_library`: "Write my story" uses it, with the checks of section 7.
7. `feature_words`: a goal opens a pack.
8. `coqui_pixel`: draw a recipe. Then the word's sheet shows the picture.
