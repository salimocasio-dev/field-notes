# 36. Calls in the Town (Hablar, designed from the beginning)

Story `#799`, epic `#3`. Written Dec 3, 2026. No code, no drawn boards and no spend in this story. This page replaces the old plan of calls tied to the ten Classic places.

Salim's words:

- "we have to design calls from the beginning." (Dec 3, 2026)
- "Calls need real titles. A list of 'Call Danny' isn't it."
- "Titles should be descriptive and engaging."
- "A plain list is not good design. The calls screen needs a better layout."
- On speaking: "you had me repeating to no one, to myself, unheard by anyone or even the app." (Nov 13, 2026)

---

## 1. The idea

Danny is someone you know in town, and you only ever talk by phone. Each call is about something you have just been doing in the Town. You went to the colmado, so Danny phones because the bread ran out. The call uses the words you can already say, and you get something done in it.

- **At A1 you are the kid at home.** The family phone in the living room (`prop_phone` in `family_house_living`) is where Danny's calls come in. Danny is a friend of the family.
- **From A2 you have your own phone.** Danny is your friend.
- **Two doors, one place.** Tapping the phone in the Town and opening Hablar show the same screen.
- **The phone glows softly when a call is open and not done.** No missed calls, no red numbers, no countdown, no push message.
- **The game never needs a call.** Calls cost real money per minute and need a quiet room. No errand, need, streak day or stage waits for one.

## 2. When a call opens

A call opens from **words you can say**, not from a story you finished.

Each call lists up to 12 words. Three of them are its **key words**, the ones the job cannot happen without. The call opens when both are true:

1. all three key words pass `progress.openForSpeaking(word)`;
2. at least 6 of its words pass it.

`openForSpeaking` is the app's one rule for "ready to say": you got the word right by ear on two different days, or you have said it before, or the level check marked it known. Town, Repaso, Palabras and Hablar all use this same rule (`#803`, `#805`).

- **A learner placed by the level check has calls at once**, because known words pass the rule ([page 35](35-level-check-review.md), rule 3b).
- **A closed call says what is missing:** "Opens when you can say: leche, ¿cuánto es?" Tapping a word plays it and offers Dilo, the saying practice in Repaso.
- **Nothing is sold as open that cannot start.** If calls are off in this build or the plan has no calls, the screen says so in one line, once.

## 3. The calls

One call for each Town stage and situation first. That is 20 calls. A second, shorter call per situation can come later.

Titles are in Spanish, and each has one plain English line saying what you do. Every word below is in `content/town/es/items.json` today. Key words are in bold.

### A1: the kid on the family phone (about 5 minutes)

| Opens after | Title | What you do | Words |
| --- | --- | --- | --- |
| A1-1 The family house | **¿Quién está en casa?** | Tell Danny who is home and how you are. | **hola**, **mamá**, **bien**, abuelo, hermana, familia, casa, aquí, ¿cómo estás?, hasta mañana |
| A1-2 The park | **¡El perro se fue!** | Danny's dog ran off. Say what you see and where. | **perro**, **¿dónde está?**, **negro**, parque, blanco, grande, ¿de qué color?, rápido, hay, arriba |
| A1-3 The kitchen | **Tengo hambre** | Danny wants to eat. Say what there is and what you like. | **tengo hambre**, **me gusta**, **no hay**, no me gusta, ¿qué quieres?, cocina, nevera, comida, fruta, caliente, un poco |
| A1-4 El colmado | **Se acabó el pan** | Ask for three things and find out what they cost. | **pan**, **necesito**, **¿cuánto es?**, leche, huevo, colmado, uno, dos, caro, barato, chavos, ¿algo más? |
| A1-5 The street | **Danny está perdido** | Danny is lost. Get your friend to the bus stop. | **izquierda**, **derecha**, **parada**, derecho, esquina, calle, cerca, lejos, banco, farmacia, al lado de, guagua |
| A1-6 La plaza | **¿A qué hora nos vemos?** | Pick a day and a time to meet. | **¿qué hora es?**, **son las**, **sábado**, hora, y media, hoy, mañana, domingo, temprano, tarde, nos vemos |
| A1-7 The beach | **¿Playa o lluvia?** | Say what the weather is doing and decide together. | **playa**, **hace calor**, **está lloviendo**, ¿cómo está el tiempo?, nube, mar, agua, toalla, sombrero, chancletas, puedo |
| A1-8 La fonda | **¿Qué vas a pedir?** | Danny cannot choose. Say what is good and order for both of you. | **para mí**, **menú**, **delicioso**, mesa, mesero, sopa, pescado, con, sin, postre, cuenta, propina |
| A1-9 A whole day | **Cuéntame tu día** | Tell Danny your day from morning to night. | **la mañana**, **después**, **noche**, primero, la tarde, despertarse, bañarse, vestirse, estudia, acostarse, siempre, todos los días |
| A1-10 The fort | **Una sorpresa para abuela** | Plan the birthday party and invite Danny. | **fiesta**, **¿quieres venir?**, **cumpleaños**, bizcocho, regalo, música, ¿cuándo?, invitar, bailar, claro, ¡qué bueno!, nos vemos |

### A2: your own phone (about 5 to 6 minutes)

| Situation | Title | What you do | Words |
| --- | --- | --- | --- |
| S1 Home | **¡Se fue la luz!** | The power is out. Say what stopped working and who you called. | **se fue la luz**, **apartamento**, **dueño**, sala, estufa, abanico, arreglar, limpiar, renta, mudarse |
| S2 Days and weather | **¿Qué pasó anoche?** | Tell Danny about last night's storm, in order. | **anoche**, **tormenta**, **entonces**, ayer, mientras, luego, por eso, además, todavía |
| S3 Food | **La receta de abuela** | Explain how to cook something, step by step. | **cocinar**, **aceite**, **preparar**, cenar, salsa, calentar, hacer compra, supermercado, hice |
| S4 Clothes | **No me queda bien** | It does not fit. Work out how to return it. | **talla**, **devolver**, **recibo**, quedar bien, cambiar, camiseta, largo, corto, precio, gastar |
| S5 Getting around | **Estoy en el tapón** | Danny is stuck in traffic. Give another way. | **tapón**, **carretera**, **cuadra**, guiar, gasolina, goma, parquear, enfrente, puente, coger pon |
| S6 Errands | **El paquete que no llega** | Your package is missing. Say what it is and where it should go. | **paquete**, **dirección**, **mensaje**, hacer fila, factura, llenar, menudo, cajero automático, sacar dinero |
| S7 Friends | **¿Qué hacemos hoy?** | Agree on a plan. You want different things. | **película**, **tener ganas de**, **ponerse de acuerdo**, vecino, cine, aburrido, janguear, chévere, fuimos |
| S8 Health | **Me siento mal** | Say what hurts and get help to make an appointment. | **sentirse**, **dolor**, **cita**, fiebre, estómago, enfermo, medicina, sacar cita, cuerpo |
| S9 Work | **Tengo una entrevista** | Practise for the interview with Danny. | **oficina**, **empezar**, **buscar trabajo**, jefe, terminar, ganar, medio tiempo, pedir permiso |
| S10 Family | **¿Quién se casa?** | Tell the news and describe the people. | **boda**, **casarse**, **conocer**, presentar, novio, cabello, recordar, olvidar, llevarse bien |

`novio` here means the groom, as in [page 30](30-a2-pr-lexicon.md). No call is about dating.

### How calls grow, A1 to B2

| | A1 | A2 | B1 | B2 |
| --- | --- | --- | --- | --- |
| Who leads | Danny asks, you answer | You have one thing to get done | You tell it, Danny asks about it | You disagree and settle it |
| Your turn | a word or a short phrase | one or two sentences | a short story, several sentences | an opinion with reasons |
| Danny's turn | 2 to 5 words, slow | one short sentence and a question | normal sentences, still clear | normal speed |
| Time talked about | now | now, yesterday, tomorrow | what happened and why | what could happen |
| Help | picture, first word, then the whole answer | picture, then a first word | Danny says it another way | Danny says it another way |
| Length | 5 min | 5 to 6 min | 6 min | 6 to 7 min |
| A wrong word | Danny says it right once and goes on | same | same | same |

B1 and B2 calls are written when those stages have a word pack. This table is their brief.

## 4. The Hablar screen

Three parts from top to bottom, and no list.

1. **The call (most of the screen).** One big card for the call that is open now: the Town room it is about as its picture, the Spanish title large, the English line, the minutes, and the words you can use as chips. The round call button sits under it, in thumb reach.
2. **Around town.** A strip of the town's own buildings in street order. Each one is a place with a call. Open ones are lit, finished ones have a light in the window, closed ones have their shutters down. Tapping a building puts its call in the big card. A closed one shows the words still missing.
3. **What you talked about.** Finished calls as small cards: the title, the day, the minutes, and the words Danny heard you say. Tap one to call again.

**Which call is in the big card first:** an open call you have not done, from the building you visited last. If every open call is done, the one you did longest ago. If none is open yet, the nearest one, with its missing words.

**First day:** the card shows "¿Quién está en casa?" and the words that open it. Nothing looks broken or empty.

**Pictures** are the Town's own rooms and word pictures. Never a story screenshot.

**In the call:** the picture on top, Danny's last line, what the app heard you say, the mic with one Spanish state word, Help, and a calm cue in the last minute. These are `#805` and stay.

**After the call:** "Call done", the minutes, and the words Danny heard. One button back.

The boards get drawn from this section, and Salim sees them before `feature_speaking` builds the screen. `noche/Noche-Hablar.png` shows the old place pills and is replaced then.

## 5. What a call counts for

| | Rule |
| --- | --- |
| Minutes | Every minute talked counts toward the daily minutes. |
| Streak | A call is never a streak day. A streak day is the Town's needs met (Dec 3 ruling; needs the API in `#793`). |
| Words | A word from the call's list that the app hears you say is a right answer for saying it. This is how it works today. |
| Words you did not say | Nothing. A call never marks a word wrong. |
| Done | The call is done once you were heard at least once, however it ended (`#805`). |

## 6. Rules that do not move

- **No self-report.** There is no "I said it" button and no rating yourself. What you say is heard or it does not count.
- **No pet names**, and Danny calls you nothing at all. "mi amor", "nene", "nena", "papi", "mijo" and "cariño" stay banned in the prompt.
- **Danny's ElevenLabs allowlist, origin lock and rate limit stay as they are.** So does his voice. No AI changes them.
- **The A1 prompt stays version 3.** It already has two lists, words Danny may ask you to say and words only Danny may use. Today the app fills the first with every word of the place and leaves the second empty. In the new calls:
  - the first list is the call's words that pass `openForSpeaking`;
  - the second list is the call's other words you have met in the Town.
- **Spanish only in the call.** The English line is on the screen before it.
- **The 7-minute stop stays.**
- **Quiet mode on:** the phone does not glow, and Hablar says calls need your voice.
- **Phones (Android and iPhone apps):** calls stay off there until the call server exists (`#72`, `#238`).

## 7. What has to change behind it

**The data.** One file per language, `content/town/<lang>/calls.json`. Each call has:

| Field | Meaning |
| --- | --- |
| `id` | stable name, such as `call_a1_4` |
| `stage` or `situationId` | `a1_4`, or `s3` |
| `buildingId`, `roomId` | where it belongs, and the room used as its picture |
| `title`, `job` | Spanish title, English line. `job` also goes to Danny |
| `opening` | Danny's first sentence. It uses only this call's words, words from earlier stages and the prompt's glue words |
| `minutes` | 5, or 6 |
| `keyWords` | exactly 3 item ids |
| `words` | 6 to 12 item ids, the key words included |

French and Arabic get the same file shape. Their calls need their own voice agent and their own yes, so they are not part of this.

**The call server ([page 25](25-call-token-server.md)).** It looks words up by `placeId` today. For Town calls it looks them up by `callId`, and checks the learner's words against that call's `words`. Nothing else in page 25 changes: the key stays on the server, 3 calls a day per person, 12 a day in all.

**A2 and up need a second prompt.** Version 3 tells Danny to speak in two to five words to a beginner, which is right for A1 and wrong for "¿Qué pasó anoche?". The A2 prompt is written and reviewed as text first. Testing it costs money, so it waits for the yes in section 9. It goes on a **copy** of the agent, so the working A1 Danny is never edited.

**The old calls.** The 30 unfinished Classic calls are never published, and their titles in `call_catalog.dart` are deleted. The one working call (La casa) stays until "¿Quién está en casa?" works, then goes too.

## 8. Price

| | Cost |
| --- | --- |
| One minute, as we measured it ([page 05](05-build-and-tools.md): 650 credits, $1.65 per 10,000) | $0.107 |
| One 5-minute call | $0.54 |
| One call that runs to the 7-minute stop | $0.75 |
| One 5-minute call every day for 30 days | $16.09 |
| Testing four calls before they go live, 7 minutes each at most (28 min) | $3.01 at most |

ElevenLabs' [price page](https://elevenlabs.io/pricing/agents) on Dec 3, 2026 says $0.08 a minute after the minutes in the plan, with the language model billed on top. That is in line with our number. Before any paid call, someone checks the credits left and tells Salim the amount.

## 9. Salim's answers

- [ ] Yes to this design. Draw the boards next.
- [ ] Yes, except: ______
- [ ] Yes to testing the first two A1 calls and the first two A2 calls, up to **$3.01** (18,200 credits). This is asked again when they are ready to test.

## 10. Build order after the yes

One story per lane, in this order.

1. `design`: the Hablar boards from section 4. Salim looks at them.
2. `coqui_contracts`: the Town call type and an optional catalog for it.
3. `coqui_content`: load and check `calls.json` (every word exists, 3 key words, no opening left empty).
4. `content`: the 10 A1 calls with their openings. Then the 10 A2 calls.
5. `feature_speaking`: the new screen, the opening rule from section 2, the two word lists from section 6. Delete the old catalog.
6. `feature_town`: the phone glows and opens Hablar.
7. `docs`: the A2 prompt as text, for review.
8. `coqui_platform` (Salim approves this one, it is a locked path) and the call server, under `#72` and `#238`.
