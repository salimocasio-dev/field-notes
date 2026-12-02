# The fort check: A1's final check (design)

> [!WARNING]
> **Replaced by [`33-cefr-test-formats.md`](33-cefr-test-formats.md).** The fort check is deprecated and replaced by the CEFR stage exam to enter the next stage of life. In addition, the DELE A1 speaking (4 tasks / 15+15 min), listening (20 min and tasks 2–4), reading task 2, and writing word-count details below are out of date. The remainder of this page is preserved only as historical record.

Written Nov 30 2026 for story `#42`. This page replaces the 40-picture first design that was on page 13. No code, no recording and no spend in this story. Build stories are scoped from this page (section 10).

## 1. Salim's words

> "assessment should be as close to a real A1 assessment as we can get it"

He approved a real four-skill CEFR / DELE A1 check: listening (dialogues), reading (short texts, signs, messages), writing (a short form and a 2 to 3 sentence reply) and speaking (a guided conversation and a description, for example with Danny).

## 2. The real exam we copy: DELE A1 (2020 format)

The DELE A1 is Instituto Cervantes' official A1 exam. It has four papers ("pruebas") in two groups.

| Paper | Time | Tasks | Items | Points |
| --- | --- | --- | --- | --- |
| Comprensión de lectura (reading) | 45 min | 4 | 25 | 25 |
| Comprensión auditiva (listening) | 20 min | 4 | 25 | 25 |
| Expresión e interacción escritas (writing) | 25 min | 2 | - | 25 |
| Expresión e interacción orales (speaking) | 15 min, plus 15 min to prepare | 4 | - | 25 |

- Group 1 is reading plus writing (50 points). Group 2 is listening plus speaking (50 points).
- A pass ("apto") needs 30 of 50 in each group, in the same sitting. A strong group never makes up for a weak one.
- Reading tasks: an email or message with 5 three-option questions; short texts (notices, signs, messages) with 6 items; 6 items matching people to short ads; 8 items on a longer notice. The tasks have 5, 6, 6 and 8 items.
- Listening tasks: 5 short dialogues, each with a question answered by picking a picture; 5 short messages or announcements; 8 items on a conversation; 7 items on short announcements. Each recording is heard twice. The tasks have 5, 5, 8 and 7 items.
- Writing tasks: task 1 is filling in a form with personal information; task 2 is a very short text (a postcard, email, message or short letter) that answers a prompt.
- Speaking tasks: 1, a personal presentation (1 to 2 min); 2, a short talk on a topic chosen from two (2 to 3 min); 3, a conversation with the examiner about tasks 1 and 2 (3 to 4 min); 4, short dialogues from picture cards, asking for and giving things (2 to 3 min). Tasks 1 and 2 are prepared beforehand.
- Every task starts with a worked example ("Ejemplo 0") that is not scored.

**Sources and what is not yet confirmed.** The official guide (`DELE_A1_v2020_Guia-de-examen.pdf`, examenes.cervantes.es) and the 2020 specifications could not be downloaded on Nov 30 2026: the Cervantes hosts redirected or dropped the connection. The table and lists above come from the Instituto Cervantes Frankfurt and Berlin centre pages (format pages), dele.org (Ideal Education Group), a third-party summary (global-exam.com) for the item split per task, and our own knowledge of the 2020 format. These points disagree between sources and must be checked against the official guide before item writing starts (story 10.1):
- Listening time: 20 min (Frankfurt, dele.org) or 25 min (Berlin, specifications snippet).
- Speaking: the Frankfurt and Berlin pages list three tasks (10 min, 10 min preparation); their note on the schools version says "Se elimina la tarea 4 de la prueba de Expresión e interacción orales del DELE A1", which means the adult exam has a fourth task. This page uses four tasks and 15 + 15 min.
- Options per multiple-choice item: three or four.
- Writing task 2's word count: this page uses 20 to 30 words.

They change the point split, the clocks and every item, so story 10.1 settles them first: no item is written (10.2) and no marking is built (10.5) until it is merged. If the guide says otherwise, the build follows the guide and this page is corrected in 10.1.

## 3. What the fort check is

- The last stop on the map, at the fort. It opens after story 119 (El fuerte's last story), as before.
- Four papers, with the real exam's names, times, tasks, item counts, points, groups and pass rule. One check is one sitting of four papers.
- It is a check, not a lesson or a game. No stake, no stars, no "right" or "wrong" while it runs, no hints. The coquí does not play.
- Each paper is taken in one go, with the real time on a visible clock. When the clock ends the paper ends, and what is answered counts. The clock keeps running if the app is closed or the phone locks, as time runs in a real exam room. Times (the paper clock, the 7-day window, the retake wait) count from a stored start time; setting the phone's clock back gives no extra time. On return the paper resumes at the same item. A listening recording cut off mid-play plays that play again from its start, once.
- The four papers are taken in any order, all within 7 days of starting the first. The result shows only when all four are done. A sitting that runs past 7 days is void and starts again with the other form.
- Each task opens with its "Ejemplo 0", worked and not scored, as on the real exam.
- The items are Spanish, with the simple Spanish instructions the real exam uses ("Lea el texto y conteste a las preguntas"). Each paper starts with one English screen, in the app's own words, that says how it works: the time, the tasks, how many times audio plays, that nothing is marked until the end. Nothing in an item is translated while the paper runs.

## 4. The content

- Every text, recording and prompt is new: not a story line and not a Repaso sentence. The real exam checks that a learner can use the language on things he has not seen.
- The words come from the course: the ten places' words (page 02) plus the small A1 words any text needs (articles, prepositions, common verbs, numbers, days, times). No other word appears. The checker for this is part of story 10.2.
- The situations are the exam's A1 situations set in the course's town: a message from abuela, a notice at La parada, an ad at Las tiendas, an announcement at the fort, a form at the library. The voices are the course's characters.
- Pictures (reading task 2, listening task 1, the speaking cards) are drawn with the Pixel Plays engine from the course's own set and sprite art, as the scenes' picture pairs are. Never a story screenshot.
- Two forms, A and B, built to the same plan. A first sitting uses A, the next B, then A again with its items and options in a new order.
- Recordings: the listening paper (about 6 to 7 min of unique audio, so that two plays, the pauses, the examples and reading the options fit the 20 min clock) and the examiner's lines in the speaking paper (section 8). About 7,000 characters a form, 14,000 for both, on the existing Azure route. That is inside the free 500,000 characters a month, but per the money rule the content story states the exact character count and waits for Salim's yes before anything is pushed under `historia/cuentos/` or recorded.

## 5. Reading (Lectura): 45 min, 25 items, 25 points

| Task | What he reads | Items | How he answers |
| --- | --- | --- | --- |
| 1 | An email or message from a character, 100 to 150 words | 5 | Three options, touch one |
| 2 | Six short texts: notices, signs, short messages | 6 | One question each, three options (pictures allowed) |
| 3 | Ten short ads; six people, each with a need | 6 | Match each person to one ad (four ads are extra) |
| 4 | One longer notice or text (a program, a menu, a timetable) | 8 | Eight statements to complete, three options each |

One point an item. Nothing is typed.

## 6. Listening (Escucha): 20 min, 25 items, 25 points

| Task | What he hears | Items | How he answers |
| --- | --- | --- | --- |
| 1 | Five short dialogues | 5 | A question each, three pictures, touch one |
| 2 | Five short messages: a voicemail, an announcement at the stop or the shops | 5 | Three options each |
| 3 | One conversation between two characters | 8 | Match eight items (who does what, what goes where) to the options |
| 4 | Seven short announcements or messages | 7 | Complete a short statement, three options each |

- Each recording plays twice, with the real exam's pause between plays. He cannot replay or pause it. The question and options show before the first play.
- One point an item. Nothing is typed.

## 7. Writing (Escritura): 25 min, 2 tasks, 25 points

He types. The keyboard row above the phone's keyboard gives á é í ó ú ü ñ ¿ ¡.

**Task 1, a form (10 points).** A form for something in the town (the library card, the fort's music night, a bus pass): ten fields. Some are facts about himself (name, nationality, where he lives, age, phone), some are short answers to a question ("¿Qué te gusta hacer los domingos?"). One point a field that is filled with an answer of the right kind: a name where the name goes, a number where a number goes, a short answer that uses a word from the question's set of accepted words. Personal facts are not checked for truth: any name is a name, any town is a town.

**Task 2, a short text (15 points).** A message from a character asks for something with three points ("Escribe a Luis: saluda, dile qué día puedes ir y pregúntale a qué hora es la fiesta"). He writes 20 to 30 words.
- Content, 9 points: 3 for each of the three points that is there. Each point has a list of accepted ways to say it, written by the content lane from the course's words (a day of the week for "qué día", a question with "¿a qué hora" for the last).
- Length, 3 points: 3 for 20 to 30 words, 2 for 15 to 19 or 31 to 40, 1 for 10 to 14 or 41 to 50, 0 below 10 or over 50.
- Correctness, 3 points: words not in the course list or misspelt (a missing accent or ñ counts as one): 0 or 1 is 3, 2 to 3 is 2, 4 to 5 is 1, 6 or more is 0. Names are not errors: the names in the prompt and the name he gave in task 1's form. Every other word is checked, capitalised or not. Correctness scores only when the text has 10 or more words and at least one content point; otherwise it is 0.

The marking is done by the app from fixed rules and lists, so it costs nothing and gives the same mark every time. It is cruder than a human rater; that is the known trade-off (section 9).

## 8. Speaking (Habla): 15 min, 4 tasks, 25 points

He prepares tasks 1 and 2 for up to 15 minutes with the two task cards on screen (as on the real exam, he may make notes but the cards close when he starts). Then an examiner leads the four tasks in one go, about 12 minutes.

| Task | What happens | Points |
| --- | --- | --- |
| 1 | Presentation: he says who he is from the card's five points (name, where he is from, where he lives, family, what he does) | 5: one for each point heard |
| 2 | Talk: he picks one of two topics (my house, my town, my day, my food) and talks 2 to 3 minutes; the card lists six points | 6: one for each point heard |
| 3 | Conversation: the examiner asks eight short questions about tasks 1 and 2 | 8: one for each question answered with an accepted answer |
| 4 | Picture cards: six cards; on three the examiner asks him for the pictured thing, on three he asks the examiner for it | 6: one for each card done |

- **How it is heard.** The phone's speech recognition writes what he says, as in Hablar. The app marks the text from fixed rules: each point and each question has a list of accepted answers, matched leniently, as Hablar's accepted forms are. No button takes his word for anything.
- **Open answers (his name, his town, his family, his work).** These cannot be on a list. A point is heard when its frame or key word is heard: "me llamo" or "mi nombre es" followed by any word for the name; "soy de" or "vivo en" followed by any word for where; a family word from the course for family; "trabajo" or "estudio" followed by any word, or "soy" followed by a job word from the course, for what he does. The frames do not overlap: "soy de" is only where, and one phrase scores one point. The open word itself is not checked, because speech recognition is weak on names.
- **Picture cards (task 4).** Each card names its thing and its accepted forms. On the three cards where he asks, the point is a request heard with the thing's word ("¿Tiene…?", "Quiero…", "¿Me da…?", "Un/una… por favor"). On the three where the examiner asks, it is an answer heard with the thing's word or a handing-over line ("Sí, aquí tiene"). Nothing on screen is tapped to count a card.
- **The examiner, version 1: recorded.** The examiner's lines are recorded (section 4) and played by the app in a fixed order, waiting for his answer each time. This needs no call, costs nothing per sitting and is built first.
- **The examiner, version 2: Danny.** Danny runs the same four tasks on a call, from the same script, and the app marks what it heard by the same rules. A sitting is about 12 minutes on the call: about 7,800 ElevenLabs credits a sitting at about 650 credits a minute (page 05), about $1.30. It waits for the call-token server (page 25) and for Salim's yes on that spend. Until then, version 1 is the speaking paper.
- Speaking needs a microphone that works and "Speak in stories" on. Without it the paper cannot be taken, so group 2 cannot pass. There is no stand-in.

## 9. The result

- No score while a paper runs. When all four papers are done: each paper out of 25, each group out of 50, and the outcome.
- **A1 is done** when both groups have 30 or more. The map's road to A2 opens. That is stored in the progress store.
- **Not yet** otherwise: the screen says which group was under 30 and by how much, and when he can take it again (after 7 days, with the other form).
- Every item is tagged with the place and the words it is about. The result also shows the ten places as strong or coming back (a place is coming back when half or more of its tagged items were missed) and puts the words of every missed item into Repaso as due now. A miss in listening goes to the word's ear record, a miss in speaking to its mouth record, as the course's records already work. A miss in reading or writing makes the word due and changes no record (the course tracks no reading record at A1).
- Known trade-off: the app's writing and speaking marks follow fixed rules, not a trained rater. A pass here is not a DELE certificate and the screen does not say it is. An AI rater for writing and speaking would mark closer to a real one but costs money per sitting; it is left out until Salim asks for it (section 11).

## 10. Build stories this page needs

For the board, to be written as stories (one lane each). Numbers are this page's, not issue numbers.

1. **docs:** check sections 2, 5 to 8 against the official DELE A1 guide (2020) and fix this page where it differs.
2. **content:** the item plan and form A (all four papers' texts, items, options, accepted answers, place and word tags, task cards, the examiner script), the pictures it needs (drawn from the course's set and sprite art, no story screenshots), the checker that every word is a course word, a timing check that the listening paper fits 20 min, and the recording count. Then form B.
3. **coqui_contracts** (Claude): the check's content types (form, paper, task, item, accepted answers) and the result record in progress. Requested from the feature lane through `coqui/requests/`.
4. **app / tool** (Claude): add the new feature package `feature_check` (the lane, the boundary table row, the module in the shell's list).
5. **feature_check:** the four papers on the fakes: clocks, resume, "Ejemplo 0", the typing row, the marking rules as pure Dart with tests, the result screen.
6. **feature_map:** the fort's last stop opens after story 119 and starts the check; the road to A2 shows when the result says A1 is done.
7. **content:** record form A (after Salim's yes on the character count).
8. **feature_check:** speaking with Danny (version 2), after the call-token server and Salim's yes on the spend.

## 11. Open for Salim (not blocking the build)

- An AI rater for writing and speaking: closer to a real exam, costs money per sitting. Left out until he asks.
- The Danny examiner's cost per sitting (section 8) when the call server is ready.
