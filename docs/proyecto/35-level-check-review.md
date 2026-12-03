# 35. Level check: the four rules we added, for Salim's yes

Story `#799`, epic `#687`. Written Dec 3, 2026. No code, no recording and no spend in this story. `#696` (opening the new level check in the app) waits for the answers here.

The level check copies SIELE Global's format ([page 33](33-cefr-test-formats.md)). Four rules in it are not SIELE's. Claude added them, and you have not confirmed them. This page says what each one does to a learner, what is already built, and what I recommend. Section 7 is the part to answer.

Your words that decide some of this (Dec 3, 2026): after a level check "we should know the users level, words, and how strong they are. so they drop into the game at that level and start to play."

| # | Rule | Built on `main`? | Recommendation |
| --- | --- | --- | --- |
| 1 | One skill at a time, on any day | Yes | Keep |
| 2 | A skill stops when it gets too hard ("early stopping") | Yes | Keep |
| 3 | You start one stage above your weakest skill | Yes | Keep, up to the highest stage the Town has |
| 3b | Words you already know start as known | No. The result screen promises it and nothing happens | Build it. Your Dec 3 words ask for it |
| 4 | A retake never lowers a level | Yes | Keep, and wait 7 days between tries |

---

## 1. One skill at a time

**What happens:** reading, listening, writing and speaking are four separate sittings. You can do reading today and speaking on Friday. Nothing shows right or wrong until a skill is finished.

**Why:** all four together take about three hours (60 + 55 + 50 + 20 minutes). Few people will do that on a phone in one go.

**What changes if you say no:** the learner must finish all four in one sitting.

**Recommendation: keep.**

## 2. A skill stops when it gets too hard

**What happens:** tasks go from easy (A1) to hard (C1). If you get fewer than half of a task right, that skill ends there. The harder tasks you never saw score nothing.

**Example, reading (38 questions):** you get 5 of 5 at A1, 5 of 5 at A2, then 3 of 8 at B1. The test stops. 13 right is 86 points, which is **A2**.

**Does stopping cost you a level?** To reach B1 you would need 5 more right answers from the 20 hardest questions. Guessing blindly gets about 5 or 6 of those on average. So without the stop, pure guessing could lift an A2 reader to B1. The stop makes the result more honest, and a beginner is done in minutes.

**One detail to know:** reading and listening stop below **half** right. Speaking stops below **40%**. Writing never stops early (it has two tasks). Speaking is looser because the phone sometimes mishears a right answer, and stopping too early costs the learner a level, while one more task costs a few minutes.

**What changes if you say no:** every learner, even a first-day beginner, sits through every task up to C1.

**Recommendation: keep, with 40% for speaking.**

## 3. Where you start

**What happens:** each skill gets its own level. You start in the stage **after** your weakest skill.

| Reading | Listening | Writing | Speaking | You start in |
| --- | --- | --- | --- | --- |
| below A1 | A1 | A1 | below A1 | **A1** (kid with Mamá) |
| A1 | A1 | A1 | A1 | **A2** (own apartment) |
| B1 | A2 | A1 | A1 | **A2** |
| B1 | B1 | A2 | A2 | B1 by the rule, **A2 today** (see below) |

**Why one above, and not the weakest level itself?** Reaching A1 means you can already do A1. Starting you in A1 again would replay the stage you just passed. It also matches the stage exam: passing the A1 exam opens A2.

**A gap I found:** the rule can place someone in B1 or higher, and the Town has only A1 and A2 today. The start has to stop at the highest stage that exists. The result screen still shows the true level of each skill.

**A second gap:** the "Start in A2" button on the result screen opens the old map. It has to open the Town at that stage.

**Recommendation: keep "one above the weakest", stop at the highest stage the Town has, and open the Town.**

### 3b. Words you already know start as known

**What happens today:** the result screen says "Words you already understand in reading start as known in that skill." Nothing is saved, so the promise is false.

**What I recommend building:**

- **Every word of the stages below your start is marked known.** Start in A2, and the 492 A1 words and phrases are known. You do not meet them as new, and calls and speaking turns may use them right away.
- **A stronger skill gets more.** Listening A2 with speaking A1 means the A2 words are known by ear, and still new to say. Writing has no word record in the app, so a writing level marks no words.
- **Known is not trusted forever.** Each word comes back once for a check. A wrong answer puts it back into normal practice. A word still counts as fully learned only after you say it out loud and the app hears it.
- **Spread the checks over 14 to 60 days.** The engine's default is 14 to 21 days. For 492 words that is about 62 checks a day. Over 14 to 60 days it is about 10 a day, one Repaso session.

**What changes if you say no:** remove the sentence from the result screen. An A2 learner then meets "hola" as a new word.

**Recommendation: build it.**

## 4. A retake never lowers a level

**What happens:** the app keeps your best result for each skill. A bad day cannot take a level away. If words were forgotten, their normal checks find that.

**A gap I found:** there is one version of the test today. Retaking it the same day tests whether you remember the answers.

**Recommendation: keep "never lowers", and wait 7 days before retaking the same skill.** That is the same wait the stage exam uses (`#689`). It sits in one constant, so it can change any time. Writing a second version later would be the better fix.

---

## 5. Price: the 31 recordings

Both tests need sound before anyone can take them. 0 of 31 clips are recorded.

| | Clips | Characters | Length (estimate in the script files) |
| --- | --- | --- | --- |
| Level check | 14 | 13,653 | 997 s (16.6 min) |
| A1 stage exam | 17 | 3,152 | 382 s (6.4 min) |
| **Total** | **31** | **16,805** | **1,379 s (23 min)** |

Voice maker: Google `gemini-3.8-flash-tts`, the same one the Town uses ([page 31](31-town-cast-voices.md)), in batch mode.

| | Until Dec 31, 2026 | From Jan 1, 2027 |
| --- | --- | --- |
| Level check, 14 clips | $0.115 | $0.229 |
| A1 stage exam, 17 clips | $0.045 | $0.089 |
| All 31 clips, one take each | $0.159 | $0.318 |
| **All 31 clips with 25% for retakes (the most it may cost)** | **$0.20** | **$0.40** |

How the number is made, so anyone can check it:

- Google's prices, read on Dec 3, 2026 on its [price page](https://aistudio.google.com/docs/pricing): batch text in $0.25 per million tokens, batch audio out $4.50 per million tokens. Both double on Jan 1, 2027. Audio is 25 tokens a second.
- Audio: 1,379 s × 25 = 34,475 tokens. 34,475 × $4.50 / 1,000,000 = $0.155.
- Text: 107 spoken lines, each sent on its own with about 100 tokens of acting notes, plus the script at 1 token per 3 characters: about 16,300 tokens = $0.004.
- The lengths are the script files' own estimates. The recording tool must print the cost before it runs and stop at the ceiling.

**Voices:** Google's ready-made voices, at no extra charge. The examiner, the radio hosts and the people in the recordings are not Town characters, so they need no custom voice. Lines are recorded one by one because Google allows two voices at most in one request, and one clip has eight speakers.

**Order:** record the sound test and the first conversation, you listen for the Puerto Rican accent, then the rest. Nothing records before `#796` (the recording tool) and your yes below.

## 6. What gets built after your yes

Stories to file, one per lane. None of this is in `#799`.

| Lane | What |
| --- | --- |
| `coqui_contracts`, then `coqui_progress` | Mark words known for one skill (today only listening can be marked), and the 7-day wait per skill |
| `feature_check` | Mark the words when the result is saved, with the 14 to 60 day spread; stop the start at the highest stage the Town has; show the 7-day wait |
| `app` | "Start in A2" opens the Town at that stage (part of `#696`) |
| `tool`, then `content` | Add the 31 clips to the recording tool, print the cost, record |

`#798` (pictures, and a guard against reading the question back as the answer) has to land before anyone's level counts.

## 7. Salim's answers

- [ ] Yes to all of it, as recommended (rules 1, 2, 3, 3b and 4).
- [ ] Yes, except: ______
- [ ] Yes, record the 31 clips, up to **$0.20** if it runs by Dec 31, 2026, or up to **$0.40** after that.

Nothing is wired or recorded until these are answered.
