# Puerto Rican Spanish CEFR A2 Lexicon & Situational Syllabus (Reconciled)

> **Source:** Google Drive doc `Puerto Rican Spanish A2 Lexicon` (`1W12LAaKajjpVlrqGF26X5TU3zYZLQlC1kqT7tEN3qqY`), reconciled against `docs/proyecto/02-all-40-scenes.md` and Salim’s standing rules on Dec 1, 2026.
> **Used by:** `docs/proyecto/28-town-epics.md`, `#521` (`coqui_contracts`), `#525`/`#527` (`coqui_world`), `#540` (`coqui_content`), `#541` (`content/town/es/`).

## Reconciliation Against A1 (`02-all-40-scenes.md`) & Salim’s Rules

Because the original research run did not have `02-all-40-scenes.md` attached, we ran an automated diff before importing this syllabus into the Town epics:

| Category | Count | How It Enters the Unified Town Pack (`content/town/es/`) |
| --- | ---: | --- |
| Original Master A2 list | 500 | Audited item-by-item below |
| Already taught in A1 (`02-all-40-scenes.md`, incl. 28 verbs introduced conjugated in A1) | −135 | Stay tagged `level: a1` (never duplicated as new A2 items) |
| Removed per Salim’s **no-dating rule** (`#498 salir con alguien`) | −1 | Excluded. `#453 el novio / la novia` is scoped strictly to *fiancé(e) / groom & bride* (getting to know someone → marriage; S10 retitled *Family & Marriage*). |
| **Genuinely new A2 core lexical & phrase items** | **364** | Tagged `level: a2`, assigned to `S1`–`S10` and mapped to the 5 need areas / side venues |
| **PCIC A1 Gap-Audit words genuinely missing from `02-all-40-scenes.md`** | **+14** | `ayer, segundo, tercero, cero, mil, alguno, ninguno, restaurante, hijo, hija, ayudar, edad, nacionalidad, idioma` — added as ordinary A2 items (opening in S1–S2) |
| **Standalone irregular past, imperfect & polite-request verb forms** | **+48** | First-class SRS items (`ItemKind.verbForm`): **34 `SpeakingTier.active`** + **14 `SpeakingTier.receptiveFirst`** |
| **Total net new A2 SRS items** | **426** | Reconciles earlier draft counts (`409` / `361+48`) with one authoritative audited list |

### Standing Integration Rules From This Research

1. **Receptive vs. Productive Speaking Targets:** Target **100% listening & reading** across all 426 new A2 items and **60%–70% active speaking** (`SpeakingTier.active`: concrete everyday nouns, all 44 set phrases, all 24 S2 small words/connectors, core verbs, and 34 active irregular verb forms). Keep specialized/late-A2 nouns and the 14 `receptiveFirst` verb forms (`fueron, tuvieron, estuvieron, vinieron, supe, supo, quise, quiso, trajo, eran, estaban, iban, veía, sentía`) in listening/reading first before prompting spoken production.
2. **Puerto Rican Past-Tense & Pronoun Calibration:** Anchor A2 speaking on **pretérito indefinido** (*hoy fui al banco*) and **pretérito imperfecto** (*tenía fiebre, estaba allí*), leaving Spain-style *pretérito perfecto* (*hoy he ido*) receptive-only until B1. Always use **ustedes** (never *vosotros*).
3. **Ten Situations (`S1`–`S10`) Mapped to the Coherent Small Town:**
   - **S1 Home & Daily Routine** → Player apartment / home (unblocks first after A1)
   - **S2 Calendar, Weather & Connectors** → Town-wide weather, clocks, plans (`mañana`, `después`, 12 months, 24 connectors)
   - **S3 Eating & Buying Food** → El colmado + La fonda
   - **S4 Shopping for Clothes & Everyday Things** → Clothing & general shop (earnable outfits/gear)
   - **S5 Getting Around & Driving** → Connected town streets, driving/parking, gas station, bus stop
   - **S6 Town Services, Banking & Errands** → Bank, post office, bills, texting, emergency services
   - **S7 Friends, Neighbors & Free Time** → La plaza, beach/park, neighbours’ homes
   - **S8 Health & Medical Care** → Clinic & pharmacy
   - **S9 Work & Earning a Living** → Workplace / office (late A2 interview → B1 shifts)
   - **S10 Family & Marriage** *(no dating)* → Extended family homes & wedding venue (late A2 getting to know someone → B2 wedding)
4. **45 `PR Confirm = Yes` Items:** Keep both variants as accepted synonyms in `content/town/es/items.json` (same pattern as `espejuelos`/`gafas` and `traje`/`vestido`) and verify preferred spoken NPC default with a Puerto Rican speaker during `#538` / `#541` before voice recording.
5. **33 False Friends (`isFalseFriend: true`):** Flagged in `items.json` so listening distractors and dialogue prompts give unambiguous in-world visual context (e.g., *embarazada, sopa, librería, vaso, pie, carta, dirección, efectivo, asistir, atender, recordar, contestar, largo, sano, simpático, boda, disponible, cuarto, marquesina*).

---

# Puerto Rican Spanish CEFR A2 Word List and Situational Architecture

## Executive Summary

Beyond an existing \~500-item A1 baseline, a solid CEFR A2 life-simulation course for English-speaking adults requires **500 new core lexical and phrase items** (263 nouns, 116 dictionary-form verbs, 77 adjectives/adverbs/connectors, and 44 fixed set phrases) plus **48 standalone high-frequency irregular past, imperfect, and polite-request verb forms**, totaling **548 new spaced-repetition (SRS) items** (**\~1,048 cumulative taught items**). Combined with roughly 350–500 transparent English–Spanish cognates that adult English speakers already recognize receptively, this syllabus aligns with an effective receptive breadth of **\~1,500–1,900 lemmas**—bridging the Council of Europe *Waystage* floor (\~1,000 base words) and Milton's (2010) empirical A2 recognition range (1,500–2,500 lemmas). Empirical studies on elementary receptive-to-productive lag support separate skill targets: target **100% listening and reading mastery** across all 548 new items, and **60%–70% active speaking mastery** (**300–350 new core items + 34 core standalone verb forms**, or \~650–800 cumulative active speaking items across A1+A2).

Letting the A2 lexicon determine boundaries rather than starting from fixed textbook topics splits "getting around and using services" into two separate situations (combining them exceeded 100 items and mixed spatial mobility with banking/paperwork) and adds an early structural situation for the 12 months, weather, and A2 connecting words. Each of the 10 situations holds **46 to 55 items** and blends nouns, verbs, descriptions, and fixed phrases, opening in this recommended order:

- **S1: Home and Daily Routine** (*Vivienda y rutina diaria*, 55 items) — Renting, furnishing, household upkeep, power outages, and daily self-care.
- **S2: Calendar, Weather and Everyday Connectors** (*Calendario, tiempo y conectores*, 54 items) — All 12 months, seasons, rain/storm weather, dates, and A2 linking and time words.
- **S3: Eating and Buying Food** (*Comer y hacer compra*, 54 items) — Grocery shopping, cooking, ingredients, and restaurant ordering and tipping.
- **S4: Shopping for Clothes and Everyday Things** (*Compras y ropa*, 46 items) — Trying on clothes, checking sizes and sales, and returning items.
- **S5: Getting Around and Driving** (*Moverse, guiar y viajes*, 52 items) — Driving in traffic, parking, giving and following directions, catching rides/buses, and short trips.
- **S6: Town Services, Banking and Errands** (*Servicios, banco y diligencias*, 46 items) — Banking, cash/cards, mail, forms, texting, and emergency services.
- **S7: Friends, Neighbors and Free Time** (*Amigos, vecinos y tiempo libre*, 48 items) — Social plans, outings, sports, music, and casual Puerto Rican conversation.
- **S8: Health and Medical Care** (*Salud y citas médicas*, 50 items) — Body parts, symptoms, clinic visits, prescriptions, health insurance, and emergencies.
- **S9: Work and Earning a Living** (*Trabajo y dinero*, 46 items) — Job applications, workplace duties, schedules, and pay.
- **S10: Family and Marriage** (*Familia y matrimonio*, 48 active items; `#498` excluded per Salim’s no-dating rule) — Extended family, physical and character description, getting to know someone, marriage, and life milestones.

Four main uncertainties and source limitations must be flagged before importing this syllabus into your app. First, neither attached file (02-all-40-scenes nor Spanish A1-B2 Vocabulary Lists) was present in the working environment; standard PCIC A1 core vocabulary plus the seven Puerto Rican A1 words you cited (*guagua, chavos, china, habichuelas, mantecado, carro, nevera*) were excluded from the A2 list, and a 60-item **PCIC A1 Gap-Audit Checklist** is provided at the end so you can diff directly against 02-all-40-scenes. Second, direct HTML pages on cvc.cervantes.es returned access errors, and raw downloadable tables for SUBTLEX-ESP, CORPES XXI oral, PRESEEA San Juan transcripts, and the full 5,000-entry Davies database could not be opened. Substitutes used—the official UNED/Instituto Cervantes PCIC A1–A2 lexicon *Las palabras del español*, Wiktionary's 27.4M-word *Spanish Subtitles Frequency List (Subtitles10K)*, verified Davies rank excerpts, OpenSubtitles verified ranks, *Tesoro lexicográfico del español de Puerto Rico* (*Tesoro.pr*), and ASALE's *Diccionario de americanismos* (*DAMER*)—anchor the list tightly, while every item lacking verified rank evidence in opened excerpts is explicitly marked Unverified (judgment). Third, items marked Yes in PR Confirm involve competing generational or register variants (e.g., *rentar* vs. *alquilar*, *fregar* vs. *lavar los platos*, *el especial* vs. *la oferta*, *sacar cita* vs. *pedir cita*, *el traje* as "dress" vs. "suit") that a Puerto Rican speaker should verify for your target voice. Fourth, unlike Spain-centered DELE/PCIC tables, everyday Puerto Rican speech uses the *pretérito indefinido* rather than *pretérito perfecto compuesto* for completed same-day actions, and Part 4 calibrates A2 verb targets accordingly.

## Part 1. Size: Reconciling A2 Estimates and Setting Targets

Published CEFR A2 vocabulary sizes appear to disagree by a factor of two—from \~1,000 words to \~2,400 words—because studies count **different lexical units**, rely on **different test formats**, and reflect **differing cognate bonuses**.

| Benchmark / Study | Reported A2 Figure | Unit Counted | What It Measures | Why It Differs From Other Estimates |
| --- | --- | --- | --- | --- |
| **Waystage 1990** (Van Ek & Trim) | \~1,000 words | Core base words | Curricular specification (productive + receptive floor) | Minimum functional syllabus; excludes derived forms and low-frequency synonyms. |
| **Nation (2006 / 2013)** | \~1,000–1,200 | **Word families** (headword + inflections + derivations) | Corpus-coverage estimate for elementary texts | One word family (e.g., *trabajar, trabajo, trabajador, trabajadora*) counts as **1** item, producing smaller totals than lemma counts. |
| **Finlayson et al. (2024)** | 1,121–1,581 lemmas (1,250–1,750 items) | **Lemmas** (headword + same-POS inflections) | Corpus-informed A1/A2 Foundation–Higher syllabus | Splits part of speech and derivations (*trabajo* n. vs. *trabajar* v.), raising the count relative to word families. |
| **Meara & Milton (2003); Milton (2010)** | 1,500–2,500 (KET A2 band; \~2,000 threshold) | **Lemmas** (out of top 5,000) | **X\_Lex** Yes/No written recognition checklist | Measures passive recognition only, not recall or speech; counts derivations separately and captures cognate recognition. |
| **Milton & Alexiou (2009)** | English (Greece): 2,157; Modern Greek: 2,237; French: 1,650–1,756 | **Lemmas** (out of top 5,000) | **X\_Lex** empirical learner means | The frequently cited **2,400** figure actually appears in Milton & Alexiou (2009) as **French B1 in Greece** (2,400–2,422), while sitting near the upper ceiling of Meara & Milton's 1,500–2,500 A2 KET range. |

Three mechanisms reconcile these benchmarks for an English-to-Spanish app. First, counting unit matters dramatically in morphologically rich languages like Spanish: 1,000 word families expand into roughly 1,400–1,700 lemmas and several thousand inflected forms. Illustratively, a subtitle-corpus analysis published by Spark found that the top 1,000 cleaned Spanish word forms map to just 632 lemmas, and the top 2,000 forms map to 1,208 lemmas. Because psycholinguistic research indicates that elementary learners store high-frequency irregular inflections (such as *fui, hice, tuve, era*) as separate entries rather than computing them on the fly, an SRS syllabus must explicitly budget for standalone irregular verb forms alongside base lemmas.

Second, a recognition checklist (such as X\_Lex) measures every word form a learner can recognize on sight out of the top 5,000 lemmas, not just words explicitly drilled in class. Adult English speakers learning Spanish recognize hundreds of transparent Latinate cognates (*hospital, policía, música, familia, problema, teléfono, restaurante, apartamento, importante, diferente, posible*) without dedicated flashcards. Explicitly teaching **\~1,048 cumulative A1+A2 SRS items** therefore aligns with an X\_Lex recognition score inside Milton's **1,500–2,200 A2 band** (French A2 learners in Milton & Alexiou averaged 1,650–1,756 lemmas across reported cohorts, midpoint 1,703).

Third, empirical studies show a wide gap between receptive and productive vocabulary at elementary stages. A 2025 study of Turkish EFL learners measured an A2 productive-to-receptive ratio of **47.3%** (before rising to 61.9% at B1); a latent-trait vocabulary estimation study found learners recalled meanings for **62%** of the word forms they recognized (2,345 recalled vs. 3,799 recognized); Webb (2008) reported **77%** under strict scoring (and 93% for partial knowledge); and Milton (2009) characterizes typical productive-to-receptive ratios as falling between **50% and 80%**. Notably for a listening-first app, Milton, Wade, and Hopkins (2010) found that **aural receptive vocabulary size** correlates more strongly with speaking scores than written recognition alone.

### Recommended New A2 Targets (Beyond the \~500-Item A1 Course)

- **Total New SRS Items to Build: 548 items** = **500 new core lexical and phrase items** (Parts 2–3) + **48 standalone irregular past, imperfect, and polite-request verb forms** (Part 4).
- **Listening and Reading (Receptive) Target: 100% of all 548 new items** (\~1,048 cumulative taught items). A2 oral comprehension requires recognizing full NPC speech across all 10 town venues, including domain-specific nouns (*marquesina, zafacón, receta, plan médico, código postal*) and imperfect/preterite verb morphology.
- **Speaking (Productive) Target: 60%–70% of new core items (300–350 items)** plus **34 of the 48 standalone verb forms** (the 34 highest-frequency singular forms plus *fuimos*, keeping the 7 *ellos/ustedes* forms and 7 lower-frequency/late-A2 past forms receptive-first; see Part 4). All 24 S2 small words/connectors, all 44 set phrases, core high-frequency verbs, and everyday concrete nouns belong in the active speaking tier.

## Parts 2 & 3. Situational Architecture and Word List by Situation

### Evaluating the Eight Proposed Situations

Clustering the A2 vocabulary bottom-up from PCIC (*Nociones generales* and *Nociones específicas* via *Las palabras del español*), *Waystage 1990*'s 14 thematic areas, DELE A2 exam domains, and Puerto Rican lexicography (*Tesoro.pr*, *DAMER*) yields **10 balanced situations** of **46 to 55 items each**—keeping seven of your proposed domains, splitting one, and adding one structural situation:

| Proposed Domain | Decision | Evidence & Lexical Reason |
| --- | --- | --- |
| Home and daily routine | **Keep (S1, 55)** | Cohesive cluster of PCIC Tema 10 (*Vivienda*), Tema 13.3 (*Higiene*), and reflexive routine verbs. Natural starting anchor for a town life-sim. |
| *(Added)* Calendar, weather & connectors | **Add (S2, 54)** | The **12 months** (moved from A1), seasons and Puerto Rican storm weather (Waystage Theme 14; PCIC Tema 20.2), and **24 A2 small words** (PCIC *Nociones generales*) belong to no single building and unlock dates and clause linking across all later zones. |
| Eating and buying food | **Keep (S3, 54)** | PCIC Tema 5 + 12.1/12.3 and Waystage Theme 10. Grocery shopping (*hacer compra, colmado*), cooking, and dining (*mesero, cuenta, propina*) share foods, quantities, and verbs. |
| Shopping for clothes and things | **Keep (S4, 46)** | PCIC Tema 12.2 and Waystage Theme 9. Distinct reflexive fitting verbs (*probarse, ponerse, quitarse*), PR apparel (*mahones, tenis, espejuelos, pantallas*), and return/price exchanges. |
| Getting around and using services | **Split into S5 (52) & S6 (46)** | Combining them exceeded 100 items and merged two distinct domains: spatial movement/driving/transit (PCIC Tema 14; Waystage Themes 5 & 12) vs. banking/mail/forms/telecom/safety (PCIC Temas 9, 11, 15; Waystage Theme 11). |
| Friends, neighbors and free time | **Keep (S7, 48)** | PCIC Tema 4.2 + Tema 8 and Waystage Themes 4 & 6. Invitations, PR social terms (*corillo, pana, janguear, chévere*), outings, sports, and casual media. |
| Health | **Keep (S8, 50)** | PCIC Tema 1.1 + Tema 13 and Waystage Theme 7. Combines body parts, symptoms (*doler, fiebre, catarro*), pharmacy (*receta, pastilla*), and PR medical terms (*plan médico, sala de emergencia*). |
| Work | **Keep (S9, 46)** | PCIC Tema 7 + personal pay slice of Tema 15; DELE A2 *ámbito profesional*. Applications (*resumé, entrevista*), workplace tasks (*reunión, bregar, atender*), and pay (*sueldo, cobrar*). |
| Family and marriage | **Keep (S10, 48 active; no dating)** | PCIC Temas 1.2, 1.4, 2.1, 2.2, 4.1. Extended family, life stages (*casarse, divorciarse, embarazada, nacer*), appearance, character, and relationship repair. |

### Instituto Cervantes PCIC A2 Themes Not Covered (and Why)

Out of the 20 PCIC *Nociones específicas* themes, seven are omitted or intentionally trimmed for an adult town-life game:

- **Tema 6 — Educación:** Formal school systems, classrooms, and grading have low relevance for an adult town simulation; basic study verbs sit in A1, while *aprender* is folded into S9 (Work).
- **Tema 15 — Economía e industria (macroeconomics/industry):** Personal banking (S6) and pay (S9) are covered, while stock exchanges (*bolsa*), macroeconomics, and industrial production have low spoken utility at A2.
- **Tema 16 — Ciencia y tecnología:** Everyday phone, internet, and appliance vocabulary appears in S1 and S6; laboratory science, physics/chemistry, and technical computing belong at B1+.
- **Tema 17 — Gobierno, política y sociedad:** Everyday public safety (*policía, bombero*) appears in S6; parliaments, elections, and political institutions fall outside routine A2 town errands.
- **Tema 18 — Actividades artísticas (fine arts):** Everyday entertainment (*música, canción, concierto, película, bailar*) is placed in S7; architecture, sculpture, painting movements, and literary analysis have low spoken frequency at A2.
- **Tema 19 — Religión y filosofía:** Excluded completely per your rule (no religious vocabulary).
- **Tema 20 — Geografía y naturaleza (astronomy/taxonomy/geopolitics):** Weather (S2) and local landscapes (*playa, mar, montaña, río* in S7) are covered; planets/universe, animal taxonomy, and world geography are omitted.

### Method and Column Key for Situation Tables

Every item appears in **one** primary situation (IDs 1–500, zero repeats). The per-situation tables below present core operational columns; **all 10 columns requested in Part 2**—including A2 Placement Basis, Cognate / False Friend, and Picturable—are unified in the **Spreadsheet-Ready Master Word List** at the end. Frequency source abbreviations: Sub10K = Wiktionary Spanish Subtitles 27.4M-word list (orthographic word-form ranks); Davies = Davies *Frequency Dictionary of Spanish* (1st/2nd ed. lemma ranks); Davies/Spk = Davies-derived Top 1,000 lemma table (verified A–S entries); OpenSub = OpenSubtitles verified ranks; Unverified (judgment) = absent from opened frequency excerpts (or only attested via a homograph or rare inflection in those excerpts; no ranks invented).

### S1. Home and Daily Routine (Vivienda y rutina diaria — 55 items)

- **Without these words, a person cannot:** Rent or inspect a place to live, describe rooms and household problems (including a power outage), clean the house, or narrate morning and bedtime routines.
- **Reuses from A1:** *casa, puerta, baño, cocina, cama, mesa, silla, agua, nevera, chavos, vivir, dormir, abrir, cerrar, pagar*.
- **Tenses needed:** Present indicative (with reflexive pronouns *me/te/se/nos*), near future (*ir a + infinitivo*), and basic completed past (*pretérito indefinido*) for household events (*se fue la luz, arreglé*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | el apartamento | el piso / apartamento | n.m. | apartment | Unverified (judgment) | No |
| 2 | el cuarto | el dormitorio / habitación | n.m. | bedroom | Top 500 (Sub10K \#494) | No |
| 3 | la sala | el salón / sala de estar | n.f. | living room | Top 1,000 (Davies/Spk) | No |
| 4 | el pasillo | — | n.m. | hallway | 2,000–3,000 (Sub10K \#2467) | No |
| 5 | el balcón | el balcón / terraza | n.m. | balcony, front porch | Unverified (judgment) | Yes |
| 6 | la marquesina | el garaje | n.f. | carport, covered garage | Unverified (judgment) | No |
| 7 | el patio | — | n.m. | yard, patio | Beyond (Sub10K \#3428) | No |
| 8 | la ventana | — | n.f. | window | 1,000–2,000 (Sub10K \#1033) | No |
| 9 | la pared | — | n.f. | wall | Unverified (judgment) | No |
| 10 | el techo | — | n.m. | ceiling, roof | Unverified (judgment) | No |
| 11 | la escalera | — | n.f. | stairs, staircase | 2,000–3,000 (Sub10K \#2149) | No |
| 12 | la llave | — | n.f. | key | 1,000–2,000 (Sub10K \#1219) | No |
| 13 | el sofá | — | n.m. | sofa, couch | Unverified (judgment) | No |
| 14 | el clóset | el armario | n.m. | closet | Unverified (judgment) | Yes |
| 15 | la gaveta | el cajón | n.f. | drawer | Unverified (judgment) | Yes |
| 16 | la estufa | la cocina | n.f. | stove | Unverified (judgment) | No |
| 17 | el fregadero | el fregadero / lavaplatos | n.m. | kitchen sink | Unverified (judgment) | Yes |
| 18 | la lavadora | — | n.f. | washing machine | Unverified (judgment) | No |
| 19 | el abanico | el ventilador | n.m. | electric fan | Unverified (judgment) | No |
| 20 | el aire acondicionado | — | n.m. | air conditioning | Unverified (judgment) | No |
| 21 | el zafacón | el cubo de basura | n.m. | trash can | Unverified (judgment) | No |
| 22 | la frisa | la manta / cobija | n.f. | blanket | Unverified (judgment) | Yes |
| 23 | la toalla | — | n.f. | towel | Beyond (Sub10K \#4310) | No |
| 24 | el jabón | — | n.m. | soap | Beyond (Sub10K \#4963) | No |
| 25 | el cepillo de dientes | — | n.m. | toothbrush | Unverified (judgment) | No |
| 26 | la renta | el alquiler | n.f. | rent | Beyond (Sub10K \#4291) | Yes |
| 27 | el dueño / la dueña | el propietario / casero | n.m./f. | landlord, owner | Unverified (judgment) | Yes |
| 28 | la basura | — | n.f. | trash, garbage | Unverified (judgment) | No |
| 29 | la luz | — | n.f. | light, electricity | 500–1,000 (Sub10K \#504) | No |
| 30 | rentar | alquilar | v. | to rent | Beyond (Sub10K \#4291) | Yes |
| 31 | mudarse | mudarse / cambiarse de casa | v.prnl. | to move house | Unverified (judgment) | No |
| 32 | compartir | — | v. | to share | Unverified (judgment) | No |
| 33 | despertarse | — | v.prnl. | to wake up | 1,000–2,000 (Sub10K \#1041) | No |
| 34 | levantarse | — | v.prnl. | to get up | Unverified (judgment) | No |
| 35 | bañarse | ducharse | v.prnl. | to shower, bathe | Unverified (judgment) | No |
| 36 | cepillarse | — | v.prnl. | to brush (teeth/hair) | Unverified (judgment) | No |
| 37 | vestirse | — | v.prnl. | to get dressed | Unverified (judgment) | No |
| 38 | acostarse | — | v.prnl. | to go to bed, lie down | Beyond (Sub10K \#9294) | No |
| 39 | limpiar | — | v. | to clean | 2,000–3,000 (Sub10K \#2192) | No |
| 40 | fregar | lavar los platos | v. | to wash dishes | Unverified (judgment) | Yes |
| 41 | lavar | — | v. | to wash (clothes/hands) | Beyond (Sub10K \#4213) | No |
| 42 | barrer | — | v. | to sweep | Unverified (judgment) | No |
| 43 | mapear | fregar el suelo / trapear | v. | to mop | Unverified (judgment) | No |
| 44 | botar | tirar | v. | to throw away | Unverified (judgment) | Yes |
| 45 | prender | encender | v. | to turn on (light/stove) | Unverified (judgment) | Yes |
| 46 | apagar | — | v. | to turn off | Unverified (judgment) | No |
| 47 | arreglar | — | v. | to fix, tidy up | 1,000–2,000 (Sub10K \#1531) | No |
| 48 | limpio / limpia | — | adj. | clean | 2,000–3,000 (Sub10K \#2192) | No |
| 49 | sucio / sucia | — | adj. | dirty | 1,000–2,000 (Davies \#1854) | No |
| 50 | amueblado / amueblada | — | adj. | furnished | Unverified (judgment) | No |
| 51 | oscuro / oscura | — | adj. | dark | 500–1,000 (Davies \#802) | No |
| 52 | hacer la cama | — | phrase | to make the bed | Unverified (judgment) | No |
| 53 | en buen estado | — | phrase | in good condition | Unverified (judgment) | No |
| 54 | quedarse dormido | — | phrase | to oversleep | Unverified (judgment) | No |
| 55 | se fue la luz | — | phrase | the power went out | Unverified (judgment) | No |

### S2. Calendar, Weather and Everyday Connectors (Calendario, tiempo y conectores — 54 items)

- **Without these words, a person cannot:** Give dates across the year, talk about rain and storm alerts, or link cause, contrast, sequence, and duration in everyday speech.
- **Reuses from A1 + S1:** *hoy, mañana, ayer, día, noche, tarde, semana, año, hora, sol, calor, frío, lunes–domingo; ventana, luz, balcón, patio, despertarse, acostarse*.
- **Tenses needed:** Present indicative, *ir a + infinitivo* (forecasts/plans), *pretérito indefinido* (*anoche llovió*), and *pretérito imperfecto* (*mientras llovía*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 56 | enero | — | n.m. | January | 1,000–2,000 (Davies \#1449) | No |
| 57 | febrero | — | n.m. | February | 1,000–2,000 (Davies \#1722) | No |
| 58 | marzo | — | n.m. | March | 2,000–3,000 (Davies \#2002) | No |
| 59 | abril | — | n.m. | April | 1,000–2,000 (Davies \#1922) | No |
| 60 | mayo | — | n.m. | May | 1,000–2,000 (Davies \#1422) | No |
| 61 | junio | — | n.m. | June | 2,000–3,000 (Davies \#2349) | No |
| 62 | julio | — | n.m. | July | 1,000–2,000 (Davies \#1559) | No |
| 63 | agosto | — | n.m. | August | 1,000–2,000 (Davies \#1244) | No |
| 64 | septiembre | — | n.m. | September | 2,000–3,000 (Davies \#2574) | No |
| 65 | octubre | — | n.m. | October | 1,000–2,000 (Davies \#1688) | No |
| 66 | noviembre | — | n.m. | November | 2,000–3,000 (Davies \#2148) | No |
| 67 | diciembre | — | n.m. | December | 1,000–2,000 (Davies \#1341) | No |
| 68 | el verano | — | n.m. | summer | 500–1,000 (Davies \#893) | No |
| 69 | el invierno | — | n.m. | winter | 1,000–2,000 (Davies \#1340) | No |
| 70 | la primavera | — | n.f. | spring | 2,000–3,000 (Davies \#2325) | No |
| 71 | el otoño | — | n.m. | autumn, fall | Beyond (Davies \#3357) | No |
| 72 | la fecha | — | n.f. | date | 500–1,000 (Davies \#749) | No |
| 73 | el mes | — | n.m. | month | Top 500 (Davies \#210) | No |
| 74 | el fin de semana | — | n.m. | weekend | Unverified (judgment) | No |
| 75 | el rato | — | n.m. | while, short time | 1,000–2,000 (Sub10K \#1029) | No |
| 76 | el mediodía | — | n.m. | noon, midday | 2,000–3,000 (Davies \#2618) | No |
| 77 | la medianoche | — | n.f. | midnight | 2,000–3,000 (Sub10K \#2397) | No |
| 78 | la lluvia | — | n.f. | rain | 1,000–2,000 (Davies \#1217) | No |
| 79 | llover | — | v. | to rain | Unverified (judgment) | No |
| 80 | el viento | — | n.m. | wind | 1,000–2,000 (Davies \#1216) | No |
| 81 | la nube | — | n.f. | cloud | Unverified (judgment) | No |
| 82 | la tormenta | — | n.f. | storm | Unverified (judgment) | No |
| 83 | el huracán | — | n.m. | hurricane | Unverified (judgment) | No |
| 84 | nublado / nublada | — | adj. | cloudy | Unverified (judgment) | No |
| 85 | durar | — | v. | to last | Unverified (judgment) | No |
| 86 | entonces | — | adv./conj. | then, so | Top 500 (Sub10K \#108) | No |
| 87 | mientras | — | conj. | while | Top 500 (Sub10K \#323) | No |
| 88 | todavía | — | adv. | still, yet | Top 500 (Davies \#211) | No |
| 89 | casi | — | adv. | almost | Top 500 (Sub10K \#296) | No |
| 90 | además | — | adv. | besides, also | 500–1,000 (Sub10K \#618) | No |
| 91 | aunque | — | conj. | although, even though | Top 500 (Davies \#131) | No |
| 92 | tampoco | — | adv. | neither, not either | 500–1,000 (Sub10K \#524) | No |
| 93 | antes | — | adv. | before | Top 500 (Sub10K \#131) | No |
| 94 | después | — | adv. | after, later | Top 500 (Sub10K \#174) | No |
| 95 | luego | — | adv. | then, later | Top 500 (Sub10K \#216) | No |
| 96 | pronto | — | adv. | soon | Top 500 (Sub10K \#329) | No |
| 97 | temprano | — | adv. | early | 1,000–2,000 (Sub10K \#1070) | No |
| 98 | anoche | — | adv. | last night | 500–1,000 (Sub10K \#607) | No |
| 99 | desde | — | prep. | since, from | Top 500 (Sub10K \#176) | No |
| 100 | hasta | — | prep. | until, up to | Top 500 (Sub10K \#118) | No |
| 101 | durante | — | prep. | during, for | Top 500 (Sub10K \#397) | No |
| 102 | bastante | — | adv./adj. | enough, quite | 500–1,000 (Sub10K \#515) | No |
| 103 | demasiado | — | adv./adj. | too much, too | Top 500 (Sub10K \#260) | No |
| 104 | cerca | — | adv. | near, close | Top 500 (Sub10K \#369) | No |
| 105 | lejos | — | adv. | far | 500–1,000 (Sub10K \#558) | No |
| 106 | por eso | — | phrase | that's why, therefore | Unverified (judgment) | No |
| 107 | sin embargo | — | phrase | however | Unverified (judgment) | No |
| 108 | a veces | — | phrase | sometimes | Unverified (judgment) | No |
| 109 | el año pasado | — | phrase | last year | Unverified (judgment) | No |

### S3. Eating and Buying Food (Comer y hacer compra — 54 items)

- **Without these words, a person cannot:** Buy groceries by weight or container, cook a basic meal, order food or ask for substitutions at a restaurant, or settle the bill and tip.
- **Reuses from A1 + S1–S2:** *agua, café, leche, pan, arroz, pollo, carne, fruta, china, habichuelas, mantecado, nevera, comida, restaurante, mesa, comer, beber, comprar, pagar; estufa, fregadero, fregar, prender, mediodía, temprano, bastante, demasiado*.
- **Tenses needed:** Present indicative (stem-changers *pedir, servir, probar*), polite request (*quisiera*), and *pretérito indefinido* (*pedí, cociné, comimos*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 110 | el desayuno | — | n.m. | breakfast | Unverified (judgment) | No |
| 111 | el almuerzo | — | n.m. | lunch | 1,000–2,000 (Sub10K \#1982) | No |
| 112 | la cena | — | n.f. | dinner | Unverified (judgment) | No |
| 113 | el pescado | — | n.m. | fish (food) | 2,000–3,000 (Sub10K \#2481) | No |
| 114 | el huevo | — | n.m. | egg | Beyond (Sub10K \#3171) | No |
| 115 | el queso | — | n.m. | cheese | Unverified (judgment) | No |
| 116 | la verdura | la verdura / vegetales | n.f. | vegetable | Unverified (judgment) | Yes |
| 117 | la ensalada | — | n.f. | salad | Unverified (judgment) | No |
| 118 | la sopa | — | n.f. | soup | 2,000–3,000 (Sub10K \#2927) | No |
| 119 | el guineo | el plátano / banana | n.m. | banana | Unverified (judgment) | No |
| 120 | salado / salada | — | adj. | salty | Unverified (judgment) | No |
| 121 | el tomate | — | n.m. | tomato | Unverified (judgment) | No |
| 122 | calentar | — | v. | to heat up | Unverified (judgment) | No |
| 123 | fresco / fresca | — | adj. | fresh | Unverified (judgment) | No |
| 124 | la papa | la patata / papa | n.f. | potato | Beyond (Sub10K \#3087) | No |
| 125 | el aceite | — | n.m. | cooking oil | Unverified (judgment) | No |
| 126 | la sal | — | n.f. | salt | 2,000–3,000 (Davies \#2608) | No |
| 127 | el azúcar | — | n.m. | sugar | 2,000–3,000 (Sub10K \#2088) | No |
| 128 | la salsa | — | n.f. | sauce | Beyond (Sub10K \#3097) | No |
| 129 | el postre | — | n.m. | dessert | Unverified (judgment) | No |
| 130 | el bizcocho | el pastel / tarta | n.m. | cake | Unverified (judgment) | Yes |
| 131 | el jugo | el zumo / jugo | n.m. | juice | Unverified (judgment) | No |
| 132 | el refresco | — | n.m. | soda, soft drink | Unverified (judgment) | No |
| 133 | la cerveza | — | n.f. | beer | 1,000–2,000 (Sub10K \#1174) | No |
| 134 | ¡buen provecho! | — | phrase | enjoy your meal | Unverified (judgment) | No |
| 135 | el supermercado | — | n.m. | supermarket | Unverified (judgment) | No |
| 136 | el colmado | la tienda de comestibles | n.m. | corner grocery store | Unverified (judgment) | Yes |
| 137 | cenar | — | v. | to have dinner | 1,000–2,000 (Sub10K \#1125) | No |
| 138 | el mesero / la mesera | el camarero / camarera | n.m./f. | waiter, waitress | Unverified (judgment) | No |
| 139 | el menú | la carta / el menú | n.m. | menu | Unverified (judgment) | No |
| 140 | la cuenta | — | n.f. | restaurant bill, check | Top 500 (Sub10K \#287) | No |
| 141 | la propina | — | n.f. | tip | Unverified (judgment) | No |
| 142 | el plato | — | n.m. | plate, dish | Unverified (judgment) | No |
| 143 | el vaso | — | n.m. | drinking glass | Unverified (judgment) | No |
| 144 | la taza | — | n.f. | cup, mug | 2,000–3,000 (Sub10K \#2373) | No |
| 145 | la cuchara | — | n.f. | spoon | Unverified (judgment) | No |
| 146 | el tenedor | — | n.m. | fork | Unverified (judgment) | No |
| 147 | el cuchillo | — | n.m. | knife | Unverified (judgment) | No |
| 148 | la servilleta | — | n.f. | napkin | Unverified (judgment) | No |
| 149 | el sorbeto | la pajita / popote | n.m. | drinking straw | Unverified (judgment) | Yes |
| 150 | la botella | — | n.f. | bottle | Unverified (judgment) | No |
| 151 | picante | — | adj. | spicy | Unverified (judgment) | No |
| 152 | la libra | el kilo / medio kilo | n.f. | pound (weight) | Unverified (judgment) | No |
| 153 | cocinar | — | v. | to cook | Unverified (judgment) | No |
| 154 | preparar | — | v. | to prepare, make (food) | Beyond (Sub10K \#3168) | No |
| 155 | ordenar | pedir | v. | to order (food) | Unverified (judgment) | Yes |
| 156 | pedir | — | v. | to ask for, order | 1,000–2,000 (Sub10K \#1482) | No |
| 157 | probar | — | v. | to taste, try | Unverified (judgment) | No |
| 158 | servir | — | v. | to serve | Unverified (judgment) | No |
| 159 | traer | — | v. | to bring | 1,000–2,000 (Sub10K \#1631) | No |
| 160 | rico / rica | — | adj. | delicious (food); rich | 1,000–2,000 (Sub10K \#1197) | No |
| 161 | dulce | — | adj. | sweet | Unverified (judgment) | No |
| 162 | hacer compra | hacer la compra | phrase | to go grocery shopping | Unverified (judgment) | Yes |
| 163 | para llevar | — | phrase | to go, takeout | Unverified (judgment) | No |

### S4. Shopping for Clothes and Everyday Things (Compras y ropa — 46 items)

- **Without these words, a person cannot:** Ask for a clothing size, try something on, compare prices and sales, or exchange or return an item with a receipt.
- **Reuses from A1 + S1–S3:** *ropa, zapato, tienda, chavos, grande, pequeño, colores, comprar, pagar; clóset, lavar, vestirse, limpio, sucio, demasiado, bastante, aunque*.
- **Tenses needed:** Present indicative (reflexives *probarse, ponerse, quitarse*; *gustar*-type *me queda bien/mal*) and *pretérito indefinido* (*compré, costó, cambié, devolví*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 164 | la camisa | — | n.f. | shirt | 2,000–3,000 (Davies \#2443) | No |
| 165 | la camiseta | la camiseta / playera | n.f. | T-shirt | Unverified (judgment) | Yes |
| 166 | la blusa | — | n.f. | blouse | Beyond (Davies \#5254) | No |
| 167 | los pantalones | — | n.m.pl. | pants, trousers | 2,000–3,000 (Davies \#2489) | No |
| 168 | los mahones | los vaqueros / jeans | n.m.pl. | jeans | Unverified (judgment) | No |
| 169 | la falda | — | n.f. | skirt | Beyond (Davies \#3143) | No |
| 170 | el traje | el vestido / traje | n.m. | dress (PR); suit | Unverified (judgment) | Yes |
| 171 | el abrigo | — | n.m. | coat | 2,000–3,000 (Davies \#2996) | No |
| 172 | los tenis | las zapatillas deportivas | n.m.pl. | sneakers | Unverified (judgment) | No |
| 173 | las chancletas | las chanclas / sandalias | n.f.pl. | flip-flops, sandals | Unverified (judgment) | No |
| 174 | las medias | los calcetines | n.f.pl. | socks | Unverified (judgment) | No |
| 175 | la gorra | — | n.f. | cap | Unverified (judgment) | No |
| 176 | el cinturón | — | n.m. | belt | Beyond (Sub10K \#3086) | No |
| 177 | la cartera | el bolso | n.f. | purse, handbag; wallet | Unverified (judgment) | Yes |
| 178 | los espejuelos | las gafas / lentes | n.m.pl. | eyeglasses | Unverified (judgment) | No |
| 179 | las pantallas | los pendientes / aretes | n.f.pl. | earrings | Unverified (judgment) | No |
| 180 | la sortija | el anillo | n.f. | ring | Unverified (judgment) | Yes |
| 181 | el reloj | — | n.m. | watch, clock | 1,000–2,000 (Sub10K \#1471) | No |
| 182 | el centro comercial | — | n.m. | shopping mall | Unverified (judgment) | Yes |
| 183 | la librería | — | n.f. | bookstore | Beyond (Sub10K \#9214) | No |
| 184 | la talla | la talla / el size | n.f. | clothing size | Unverified (judgment) | Yes |
| 185 | el precio | — | n.m. | price | Unverified (judgment) | No |
| 186 | el recibo | — | n.m. | receipt | Unverified (judgment) | No |
| 187 | el especial | la oferta / rebaja | n.m. | sale, store special | Unverified (judgment) | Yes |
| 188 | la bolsa | — | n.f. | shopping bag | 1,000–2,000 (Sub10K \#1142) | No |
| 189 | el regalo | — | n.m. | gift, present | Beyond (Sub10K \#3118) | No |
| 190 | el bolsillo | — | n.m. | pocket | 2,000–3,000 (Sub10K \#2551) | No |
| 191 | el par | — | n.m. | pair (of shoes/socks) | 500–1,000 (Sub10K \#547) | No |
| 192 | probarse | — | v.prnl. | to try on | Unverified (judgment) | No |
| 193 | ponerse | — | v.prnl. | to put on (clothes) | Beyond (Sub10K \#3075) | No |
| 194 | quitarse | — | v.prnl. | to take off (clothes) | 2,000–3,000 (Sub10K \#2111) | No |
| 195 | llevar | — | v. | to wear; to carry | Top 500 (OpenSub \#38) | No |
| 196 | costar | — | v. | to cost | 1,000–2,000 (OpenSub \#1832) | No |
| 197 | cambiar | — | v. | to exchange, change | 2,000–3,000 (Sub10K \#2419) | No |
| 198 | devolver | — | v. | to return (an item) | Beyond (Sub10K \#4002) | No |
| 199 | escoger | elegir / escoger | v. | to choose, pick | Beyond (Sub10K \#3974) | No |
| 200 | gastar | — | v. | to spend (money) | Unverified (judgment) | No |
| 201 | barato / barata | — | adj. | cheap, inexpensive | Unverified (judgment) | No |
| 202 | caro / cara | — | adj. | expensive | Beyond (Sub10K \#3079) | No |
| 203 | cómodo / cómoda | — | adj. | comfortable | Unverified (judgment) | No |
| 204 | apretado / apretada | — | adj. | tight (clothing) | Unverified (judgment) | No |
| 205 | largo / larga | — | adj. | long | Top 1,000 (Davies/Spk) | No |
| 206 | corto / corta | — | adj. | short (length) | 2,000–3,000 (Sub10K \#2038) | No |
| 207 | estar en especial | estar en oferta | phrase | to be on sale | Unverified (judgment) | Yes |
| 208 | quedar bien / mal | — | phrase | to fit well / poorly | Unverified (judgment) | No |
| 209 | solo estoy mirando | — | phrase | I'm just looking | Unverified (judgment) | No |

### S5. Getting Around and Driving (Moverse, guiar y viajes — 52 items)

- **Without these words, a person cannot:** Drive or park a car, explain traffic or a flat tire, ask for or follow turn-by-turn directions, catch a bus or ride, or book a simple trip.
- **Reuses from A1 + S1–S4:** *carro, guagua, calle, ciudad, país, llegar, salir, venir, caminar; marquesina, llave, cerca, lejos, temprano, entonces, hasta, llevar, centro comercial*.
- **Tenses needed:** Present indicative, affirmative imperative (*dobla/doble, sigue/siga, cruza/cruce*), *estar + gerundio*, and irregular *pretérito indefinido* (*fui, vine, estuve, me perdí*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 210 | el tapón | el atasco / embotellamiento | n.m. | traffic jam | Unverified (judgment) | No |
| 211 | la luz del semáforo | el semáforo | n.f. | traffic light | Unverified (judgment) | Yes |
| 212 | la carretera | — | n.f. | highway, main road | 2,000–3,000 (Sub10K \#2043) | No |
| 213 | la esquina | — | n.f. | street corner | Unverified (judgment) | No |
| 214 | la cuadra | la manzana / cuadra | n.f. | city block | Unverified (judgment) | Yes |
| 215 | el puente | — | n.m. | bridge | 1,000–2,000 (Sub10K \#1213) | No |
| 216 | el parqueo | el aparcamiento / estacionamiento | n.m. | parking lot, parking space | Unverified (judgment) | No |
| 217 | la gasolina | — | n.f. | gasoline, gas | 2,000–3,000 (Sub10K \#2554) | No |
| 218 | la goma | la rueda / llanta / neumático | n.f. | car tire | Unverified (judgment) | No |
| 219 | la licencia | el carné de conducir | n.f. | driver's license | Unverified (judgment) | No |
| 220 | la parada | — | n.f. | bus stop | 2,000–3,000 (Sub10K \#2383) | No |
| 221 | la estación | — | n.f. | station (train/bus/gas) | 1,000–2,000 (Sub10K \#1100) | No |
| 222 | el tren | — | n.m. | train | Unverified (judgment) | No |
| 223 | el avión | — | n.m. | airplane | 500–1,000 (Sub10K \#664) | No |
| 224 | el aeropuerto | — | n.m. | airport | Unverified (judgment) | No |
| 225 | el barco | — | n.m. | boat, ship | Unverified (judgment) | No |
| 226 | la bicicleta | — | n.f. | bicycle | Unverified (judgment) | No |
| 227 | el taxi | — | n.m. | taxi, cab | 1,000–2,000 (Sub10K \#1144) | No |
| 228 | el boleto | el billete | n.m. | ticket (travel/event) | Beyond (Sub10K \#4270) | No |
| 229 | el pasaporte | — | n.m. | passport | Beyond (Sub10K \#3002) | No |
| 230 | la maleta | — | n.f. | suitcase | Beyond (Sub10K \#3083) | No |
| 231 | el mapa | — | n.m. | map | 1,000–2,000 (Sub10K \#1474) | No |
| 232 | el viaje | — | n.m. | trip, journey | 500–1,000 (Sub10K \#657) | No |
| 233 | el hotel | — | n.m. | hotel | Unverified (judgment) | No |
| 234 | guiar | conducir / manejar | v. | to drive | Unverified (judgment) | No |
| 235 | parquear | aparcar / estacionar | v. | to park | Unverified (judgment) | No |
| 236 | doblar | girar / doblar | v. | to turn (left/right) | Unverified (judgment) | Yes |
| 237 | cruzar | — | v. | to cross (a street) | Unverified (judgment) | No |
| 238 | seguir | — | v. | to continue, go straight | Top 500 (Sub10K \#371) | No |
| 239 | bajar | — | v. | to go down, get off (bus) | 500–1,000 (Davies \#569) | No |
| 240 | subir | — | v. | to go up, get on (bus) | Unverified (judgment) | No |
| 241 | parar | — | v. | to stop | 1,000–2,000 (Sub10K \#1123) | No |
| 242 | viajar | — | v. | to travel | Unverified (judgment) | No |
| 243 | volar | — | v. | to fly | 1,000–2,000 (Sub10K \#1131) | No |
| 244 | reservar | — | v. | to book, reserve | Unverified (judgment) | No |
| 245 | regresar | volver / regresar | v. | to return, go back | 1,000–2,000 (Sub10K \#1215) | No |
| 246 | volver | — | v. | to come back, return | Top 500 (Sub10K \#349) | No |
| 247 | perderse | — | v.prnl. | to get lost | 500–1,000 (Sub10K \#608) | No |
| 248 | la izquierda | — | n.f. | left (side) | Unverified (judgment) | No |
| 249 | la derecha | — | n.f. | right (side) | Unverified (judgment) | No |
| 250 | derecho | todo recto / derecho | adv. | straight ahead | Unverified (judgment) | No |
| 251 | enfrente | — | adv. | across from, opposite | 2,000–3,000 (Sub10K \#2203) | No |
| 252 | detrás | — | adv. | behind | 500–1,000 (Sub10K \#639) | No |
| 253 | adelante | — | adv. | ahead, forward | Top 500 (Sub10K \#359) | No |
| 254 | atrás | — | adv. | back, behind | Top 500 (Sub10K \#396) | No |
| 255 | la salida | — | n.f. | exit, departure | 1,000–2,000 (Sub10K \#1055) | No |
| 256 | la entrada | — | n.f. | entrance, ticket | 1,000–2,000 (Sub10K \#1172) | No |
| 257 | coger pon | pedir un aventón | phrase | to catch a ride | Unverified (judgment) | No |
| 258 | dar pon | llevar en coche / dar aventón | phrase | to give someone a ride | Unverified (judgment) | No |
| 259 | echar gasolina | repostar / poner gasolina | phrase | to fill up with gas | Unverified (judgment) | No |
| 260 | coger la guagua | tomar el autobús | phrase | to catch the bus | Unverified (judgment) | No |
| 261 | hacer la maleta | — | phrase | to pack a suitcase | Unverified (judgment) | No |

### S6. Town Services, Banking and Errands (Servicios, banco y diligencias — 46 items)

- **Without these words, a person cannot:** Use an ATM or pay utility bills, send or pick up a package, fill out and sign an official form, text or leave a voice message, or call police or firefighters.
- **Reuses from A1 + S1–S5:** *chavos, dinero, teléfono, número, pagar, llamar, escribir; renta, luz, arreglar, fecha, antes, hasta, recibo, licencia, esquina, enfrente*.
- **Tenses needed:** Present indicative (with formal *usted*), obligation (*tener que / hay que*), polite *podría*, and *pretérito indefinido* (*mandé, pagué, firmé, no funcionó*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 262 | el banco | — | n.m. | bank | Top 1,000 (Davies/Spk) | No |
| 263 | el cajero automático | el cajero automático (PR: ATH) | n.m. | ATM | Unverified (judgment) | Yes |
| 264 | la tarjeta | — | n.f. | bank, debit, or credit card | Unverified (judgment) | No |
| 265 | el efectivo | — | n.m. | cash | 2,000–3,000 (Sub10K \#2097) | No |
| 266 | el menudo | el cambio / suelto | n.m. | loose change, coins | Unverified (judgment) | Yes |
| 267 | la moneda | — | n.f. | coin, currency | Beyond (Sub10K \#4312) | No |
| 268 | el dólar | — | n.m. | dollar | Top 500 (Sub10K \#498) | No |
| 269 | el cambio | — | n.m. | change (money); exchange | 500–1,000 (Sub10K \#588) | No |
| 270 | el correo | — | n.m. | post office, mail | 2,000–3,000 (Sub10K \#2407) | No |
| 271 | el correo electrónico | — | n.m. | email | Unverified (judgment) | No |
| 272 | el paquete | — | n.m. | package, parcel | 2,000–3,000 (Sub10K \#2410) | No |
| 273 | la carta | — | n.f. | letter | 1,000–2,000 (Sub10K \#1189) | No |
| 274 | la dirección | — | n.f. | address | Top 1,000 (Davies/Spk) | No |
| 275 | el código postal | — | n.m. | zip code, postal code | Unverified (judgment) | No |
| 276 | el celular | el móvil | n.m. | cell phone | Unverified (judgment) | No |
| 277 | el mensaje | — | n.m. | message | Top 1,000 (Davies/Spk) | No |
| 278 | el internet | — | n.m. | internet | Top 1,000 (Davies/Spk) | No |
| 279 | el formulario | — | n.m. | form (paperwork) | Unverified (judgment) | No |
| 280 | la firma | — | n.f. | signature | 2,000–3,000 (Sub10K \#2172) | No |
| 281 | la copia | — | n.f. | copy | 2,000–3,000 (Sub10K \#2411) | No |
| 282 | la factura | — | n.f. | utility bill, invoice | Unverified (judgment) | No |
| 283 | la policía | — | n.f. | police | Top 500 (Sub10K \#258) | No |
| 284 | el bombero / la bombera | — | n.m./f. | firefighter | Unverified (judgment) | No |
| 285 | la biblioteca | — | n.f. | library | 2,000–3,000 (Sub10K \#2398) | No |
| 286 | sacar | — | v. | to withdraw (money), take out | 1,000–2,000 (Sub10K \#1042) | No |
| 287 | depositar | — | v. | to deposit | Unverified (judgment) | No |
| 288 | ahorrar | — | v. | to save (money) | Unverified (judgment) | No |
| 289 | prestar | — | v. | to lend | Beyond (Sub10K \#4370) | No |
| 290 | enviar | — | v. | to send | 2,000–3,000 (Sub10K \#2500) | No |
| 291 | mandar | — | v. | to send (everyday spoken) | Beyond (Sub10K \#3106) | No |
| 292 | recibir | — | v. | to receive | Top 1,000 (Davies/Spk) | No |
| 293 | firmar | — | v. | to sign | 2,000–3,000 (Sub10K \#2945) | No |
| 294 | llenar | — | v. | to fill out (a form), fill | Unverified (judgment) | No |
| 295 | textear | mandar un mensaje de texto | v. | to text | Unverified (judgment) | No |
| 296 | chequear | revisar / comprobar | v. | to check | Unverified (judgment) | No |
| 297 | funcionar | — | v. | to work, function (machine) | Beyond (Sub10K \#3150) | No |
| 298 | abierto / abierta | — | adj. | open | Unverified (judgment) | No |
| 299 | cerrado / cerrada | — | adj. | closed | Unverified (judgment) | No |
| 300 | gratis | — | adj./adv. | free (no cost) | Unverified (judgment) | No |
| 301 | urgente | — | adj. | urgent | 2,000–3,000 (Sub10K \#2820) | No |
| 302 | hacer fila | hacer cola | phrase | to stand in line | Unverified (judgment) | Yes |
| 303 | hacer diligencias | hacer recados / gestiones | phrase | to run errands | Unverified (judgment) | Yes |
| 304 | pagar con tarjeta | — | phrase | to pay by card | Unverified (judgment) | No |
| 305 | pagar en efectivo | — | phrase | to pay in cash | Unverified (judgment) | No |
| 306 | sacar dinero | — | phrase | to withdraw cash | Unverified (judgment) | No |
| 307 | dejar un mensaje | — | phrase | to leave a message | Unverified (judgment) | No |

### S7. Friends, Neighbors and Free Time (Amigos, vecinos y tiempo libre — 48 items)

- **Without these words, a person cannot:** Invite a friend or neighbor out, negotiate weekend plans, talk about hobbies, sports, beach trips, or music, and recount how an outing went.
- **Reuses from A1 + S1–S6:** *amigo/a, gustar, salir, hablar; patio, balcón, fin de semana, rato, anoche, a veces, cerveza, bizcocho, regalo, boleto, entrada, textear, gratis*.
- **Tenses needed:** Present indicative (*encantar*), *ir a + infinitivo* (making plans), *pretérito indefinido* (*fuimos, bailamos, la pasamos bien*), and introductory *pretérito imperfecto* (*había mucha gente, estaba chévere*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 308 | el vecino / la vecina | — | n.m./f. | neighbor | Unverified (judgment) | No |
| 309 | el pana / la pana | el amigo cercano / colega | n.m./f. | close friend, buddy | Unverified (judgment) | Yes |
| 310 | el corillo | el grupo de amigos | n.m. | group of friends, crew | Unverified (judgment) | Yes |
| 311 | la fiesta | — | n.f. | party | Top 500 (Sub10K \#486) | No |
| 312 | el cumpleaños | — | n.m. | birthday | Unverified (judgment) | No |
| 313 | la playa | — | n.f. | beach | Unverified (judgment) | No |
| 314 | el mar | — | n.m. | sea, ocean | 1,000–2,000 (Sub10K \#1030) | No |
| 315 | la piscina | — | n.f. | swimming pool | 2,000–3,000 (Sub10K \#2409) | No |
| 316 | el parque | — | n.m. | park | 1,000–2,000 (Davies \#1354) | No |
| 317 | la montaña | — | n.f. | mountain | 2,000–3,000 (Sub10K \#2020) | No |
| 318 | el río | — | n.m. | river | 1,000–2,000 (Sub10K \#1071) | No |
| 319 | el cine | — | n.m. | movie theater | Unverified (judgment) | No |
| 320 | la película | — | n.f. | movie, film | 500–1,000 (Davies \#543) | No |
| 321 | la música | — | n.f. | music | Unverified (judgment) | No |
| 322 | la canción | — | n.f. | song | 1,000–2,000 (Sub10K \#1120) | No |
| 323 | el concierto | — | n.m. | concert | Unverified (judgment) | No |
| 324 | el deporte | — | n.m. | sport | Unverified (judgment) | No |
| 325 | el juego | el partido / juego | n.m. | game, match | Top 500 (Sub10K \#422) | Yes |
| 326 | la pelota | la pelota / el béisbol | n.f. | ball; baseball (PR) | Unverified (judgment) | Yes |
| 327 | el bar | — | n.m. | bar | 1,000–2,000 (Sub10K \#1067) | No |
| 328 | invitar | — | v. | to invite; to treat | Top 1,000 (Davies/Spk) | No |
| 329 | janguear | salir / pasar el rato | v. | to hang out | Unverified (judgment) | No |
| 330 | disfrutar | — | v. | to enjoy | Top 1,000 (Davies/Spk) | No |
| 331 | bailar | — | v. | to dance | 1,000–2,000 (Sub10K \#1114) | No |
| 332 | cantar | — | v. | to sing | 1,000–2,000 (Sub10K \#1990) | No |
| 333 | nadar | — | v. | to swim | Unverified (judgment) | No |
| 334 | correr | — | v. | to run | 1,000–2,000 (Sub10K \#1549) | No |
| 335 | jugar | — | v. | to play (sport/game) | 500–1,000 (Sub10K \#542) | No |
| 336 | descansar | — | v. | to rest | Unverified (judgment) | No |
| 337 | celebrar | — | v. | to celebrate | Beyond (Sub10K \#3135) | No |
| 338 | reírse | — | v.prnl. | to laugh | Unverified (judgment) | No |
| 339 | contar | — | v. | to tell (a story); to count | Top 500 (Davies \#155) | No |
| 340 | acompañar | — | v. | to go with, accompany | Top 1,000 (Davies/Spk) | No |
| 341 | encantar | — | v. | to love (things/activities) | Unverified (judgment) | No |
| 342 | chévere | genial / estupendo | adj. | cool, great, nice | Unverified (judgment) | No |
| 343 | divertido / divertida | — | adj. | fun, funny | Unverified (judgment) | No |
| 344 | aburrido / aburrida | — | adj. | bored, boring | Unverified (judgment) | No |
| 345 | genial | — | adj. | great, awesome | Top 500 (Sub10K \#416) | No |
| 346 | libre | — | adj. | free (available) | 500–1,000 (Sub10K \#634) | No |
| 347 | ocupado / ocupada | — | adj. | busy | 1,000–2,000 (Sub10K \#1145) | No |
| 348 | juntos / juntas | — | adj. | together | Top 500 (Sub10K \#365) | No |
| 349 | favorito / favorita | — | adj. | favorite | 2,000–3,000 (Sub10K \#2915) | No |
| 350 | tener ganas de | — | phrase | to feel like (doing) | Unverified (judgment) | No |
| 351 | pasarla bien | pasarlo bien | phrase | to have a good time | Unverified (judgment) | Yes |
| 352 | cogerlo suave | tomárselo con calma | phrase | to take it easy | Unverified (judgment) | Yes |
| 353 | ponerse de acuerdo | — | phrase | to agree on a plan | Unverified (judgment) | No |
| 354 | a menudo | — | phrase | often | Unverified (judgment) | No |
| 355 | ¿qué tal? | — | phrase | how's it going? | Unverified (judgment) | No |

### S8. Health and Medical Care (Salud y citas médicas — 50 items)

- **Without these words, a person cannot:** Explain where it hurts, describe fever, cough, allergies, or an accident, book a clinic appointment with health insurance, or pick up a prescription at the pharmacy.
- **Reuses from A1 + S1–S7:** *hospital, médico/doctor, agua, dormir, tomar; jabón, cepillarse, acostarse, anoche, desde, durante, todavía, comida, barato, tarjeta, formulario, urgente, descansar*.
- **Tenses needed:** Present indicative (*me duele / me duelen*), *pretérito indefinido* (onset/accidents: *me caí, me rompí el brazo, saqué cita*), and *pretérito imperfecto* (ongoing symptoms: *tenía fiebre, me sentía mal*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 356 | el cuerpo | — | n.m. | body | Top 500 (Sub10K \#444) | No |
| 357 | la cabeza | — | n.f. | head | Top 500 (Sub10K \#263) | No |
| 358 | la cara | — | n.f. | face | Top 500 (Sub10K \#414) | No |
| 359 | el ojo | — | n.m. | eye | Top 500 (Sub10K \#389) | No |
| 360 | la nariz | — | n.f. | nose | 1,000–2,000 (Sub10K \#1483) | No |
| 361 | la boca | — | n.f. | mouth | 500–1,000 (Sub10K \#689) | No |
| 362 | el diente | — | n.m. | tooth | 1,000–2,000 (Sub10K \#1581) | No |
| 363 | la garganta | — | n.f. | throat | Unverified (judgment) | No |
| 364 | la espalda | — | n.f. | back (body) | 1,000–2,000 (Sub10K \#1186) | No |
| 365 | el estómago | — | n.m. | stomach | 2,000–3,000 (Sub10K \#2057) | No |
| 366 | el brazo | — | n.m. | arm | 1,000–2,000 (Sub10K \#1085) | No |
| 367 | la pierna | — | n.f. | leg | Unverified (judgment) | No |
| 368 | el pie | — | n.m. | foot | Unverified (judgment) | No |
| 369 | la salud | — | n.f. | health | Top 1,000 (Davies/Spk) | No |
| 370 | el dolor | — | n.m. | pain, ache | 500–1,000 (Sub10K \#690) | No |
| 371 | la fiebre | — | n.f. | fever | Unverified (judgment) | No |
| 372 | la tos | — | n.f. | cough | Unverified (judgment) | No |
| 373 | el catarro | el resfriado / constipado | n.m. | head cold | Unverified (judgment) | Yes |
| 374 | la alergia | — | n.f. | allergy | Unverified (judgment) | No |
| 375 | la herida | — | n.f. | wound, cut, injury | 1,000–2,000 (Sub10K \#1634) | No |
| 376 | la enfermedad | — | n.f. | illness, disease | Top 1,000 (Davies/Spk) | No |
| 377 | la farmacia | — | n.f. | pharmacy | Unverified (judgment) | No |
| 378 | la receta | — | n.f. | prescription (also cooking recipe) | Beyond (Sub10K \#4971) | No |
| 379 | la medicina | el medicamento / medicina | n.f. | medicine | Unverified (judgment) | No |
| 380 | la pastilla | — | n.f. | pill, tablet | Unverified (judgment) | No |
| 381 | la cita | — | n.f. | appointment (also date) | Unverified (judgment) | No |
| 382 | el plan médico | el seguro médico | n.m. | health insurance | Unverified (judgment) | No |
| 383 | la sala de emergencia | urgencias | n.f. | emergency room | Unverified (judgment) | No |
| 384 | la ambulancia | — | n.f. | ambulance | 2,000–3,000 (Sub10K \#2191) | No |
| 385 | el enfermero / la enfermera | — | n.m./f. | nurse | Unverified (judgment) | No |
| 386 | doler | — | v. | to hurt, ache | 1,000–2,000 (Sub10K \#1062) | No |
| 387 | sentirse | — | v.prnl. | to feel (physically/emotionally) | Top 500 (Sub10K \#109) | No |
| 388 | respirar | — | v. | to breathe | 1,000–2,000 (Sub10K \#1989) | No |
| 389 | caerse | — | v.prnl. | to fall down | 1,000–2,000 (Sub10K \#1964) | No |
| 390 | romperse | — | v.prnl. | to break (bone/object) | 2,000–3,000 (Sub10K \#2198) | No |
| 391 | cuidar | — | v. | to take care of | 2,000–3,000 (Sub10K \#2466) | No |
| 392 | mejorar | — | v. | to get better, improve | Top 1,000 (Davies/Spk) | No |
| 393 | evitar | — | v. | to avoid | 1,000–2,000 (Sub10K \#1548) | No |
| 394 | enfermo / enferma | — | adj. | sick, ill | 500–1,000 (Davies \#698) | No |
| 395 | sano / sana | — | adj. | healthy | Beyond (Sub10K \#4009) | No |
| 396 | débil | — | adj. | weak | 1,000–2,000 (Sub10K \#1635) | No |
| 397 | fuerte | — | adj. | strong, severe (pain) | Top 500 (Sub10K \#446) | No |
| 398 | mareado / mareada | — | adj. | dizzy | Unverified (judgment) | No |
| 399 | el ejercicio | — | n.m. | exercise | Top 1,000 (Davies/Spk) | No |
| 400 | sacar cita | pedir cita | phrase | to make an appointment | Unverified (judgment) | Yes |
| 401 | tener fiebre | — | phrase | to have a fever | Unverified (judgment) | No |
| 402 | doler la cabeza | — | phrase | to have a headache | Unverified (judgment) | No |
| 403 | ponerse enfermo | ponerse enfermo (PR: maluco) | phrase | to get sick | Unverified (judgment) | Yes |
| 404 | el pecho | — | n.m. | chest | Unverified (judgment) | No |
| 405 | toser | — | v. | to cough | Unverified (judgment) | No |

### S9. Work and Earning a Living (Trabajo y dinero — 46 items)

- **Without these words, a person cannot:** Apply or interview for a job, manage work shifts, meetings, and coworkers, ask for time off, or discuss pay and benefits.
- **Reuses from A1 + S1–S8:** *trabajo, trabajar, dinero, chavos, pagar, hablar, llamar, escribir; fecha, mes, temprano, desde, hasta, durante, correo electrónico, celular, mensaje, firmar, llenar, factura, plan médico, ocupado, libre*.
- **Tenses needed:** Present indicative, *tener que / deber + infinitivo*, *pretérito indefinido* (*empecé, terminé, me contrataron*), and *pretérito imperfecto* (past job duties: *trabajaba, atendía clientes*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 406 | el jefe / la jefa | — | n.m./f. | boss | Top 500 (Sub10K \#374) | No |
| 407 | el compañero / la compañera | — | n.m./f. | coworker, colleague | 1,000–2,000 (Sub10K \#1184) | No |
| 408 | el cliente / la clienta | — | n.m./f. | customer, client | 1,000–2,000 (Sub10K \#1494) | No |
| 409 | el gerente / la gerente | — | n.m./f. | manager | Beyond (Sub10K \#4012) | No |
| 410 | el empleado / la empleada | — | n.m./f. | employee | Unverified (judgment) | No |
| 411 | la oficina | — | n.f. | office | 500–1,000 (Sub10K \#632) | No |
| 412 | la empresa | — | n.f. | company, business | Top 1,000 (Davies/Spk) | No |
| 413 | el negocio | — | n.m. | business, shop | Unverified (judgment) | No |
| 414 | el empleo | — | n.m. | job, employment | Top 1,000 (Davies/Spk) | No |
| 415 | la profesión | — | n.f. | profession, occupation | Unverified (judgment) | No |
| 416 | el resumé | el currículum | n.m. | résumé, CV | Unverified (judgment) | No |
| 417 | la entrevista | — | n.f. | job interview | Unverified (judgment) | No |
| 418 | la reunión | — | n.f. | meeting | Top 1,000 (Davies/Spk) | No |
| 419 | el horario | — | n.m. | schedule, working hours | 2,000–3,000 (Davies \#2095) | No |
| 420 | el turno | — | n.m. | work shift; turn | Unverified (judgment) | No |
| 421 | el sueldo | el sueldo / salario | n.m. | salary, pay | Beyond (Sub10K \#4263) | No |
| 422 | el contrato | — | n.m. | contract | Unverified (judgment) | No |
| 423 | la tarea | — | n.f. | task, assignment | 2,000–3,000 (Sub10K \#2106) | No |
| 424 | el proyecto | — | n.m. | project | Top 1,000 (Davies/Spk) | No |
| 425 | la experiencia | — | n.f. | work experience | Unverified (judgment) | No |
| 426 | las vacaciones | — | n.f.pl. | vacation, time off | Unverified (judgment) | No |
| 427 | empezar | — | v. | to start, begin | Top 1,000 (Davies/Spk) | No |
| 428 | terminar | — | v. | to finish, end | 1,000–2,000 (Sub10K \#1485) | No |
| 429 | ganar | — | v. | to earn (money); to win | 1,000–2,000 (Sub10K \#1607) | No |
| 430 | cobrar | — | v. | to get paid; to charge | Unverified (judgment) | No |
| 431 | contratar | — | v. | to hire | Unverified (judgment) | No |
| 432 | solicitar | — | v. | to apply for, request | Unverified (judgment) | No |
| 433 | bregar | encargarse de / lidiar con | v. | to handle, deal with, work on | Unverified (judgment) | Yes |
| 434 | resolver | — | v. | to solve, sort out | Top 1,000 (Davies/Spk) | No |
| 435 | entregar | — | v. | to hand in, deliver | Unverified (judgment) | No |
| 436 | atender | — | v. | to serve, assist (customers) | Top 1,000 (Davies/Spk) | No |
| 437 | asistir | — | v. | to attend (a meeting) | Top 1,000 (Davies/Spk) | No |
| 438 | explicar | — | v. | to explain | Beyond (Sub10K \#3513) | No |
| 439 | contestar | — | v. | to answer (phone/email) | Unverified (judgment) | No |
| 440 | aprender | — | v. | to learn | Top 1,000 (Davies/Spk) | No |
| 441 | vender | — | v. | to sell | Unverified (judgment) | No |
| 442 | responsable | — | adj. | responsible, reliable | Top 1,000 (Davies/Spk) | No |
| 443 | trabajador / trabajadora | — | adj. | hardworking | Unverified (judgment) | No |
| 444 | puntual | — | adj. | punctual, on time | Unverified (judgment) | No |
| 445 | disponible | — | adj. | available | Top 1,000 (Davies/Spk) | No |
| 446 | desempleado / desempleada | — | adj. | unemployed | Unverified (judgment) | No |
| 447 | buscar trabajo | — | phrase | to look for a job | Unverified (judgment) | No |
| 448 | pedir permiso | — | phrase | to ask for time off / permission | Unverified (judgment) | No |
| 449 | trabajar desde casa | teletrabajar / trabajar desde casa | phrase | to work from home | Unverified (judgment) | No |
| 450 | tiempo completo | — | phrase | full-time | Unverified (judgment) | No |
| 451 | medio tiempo | media jornada / medio tiempo | phrase | part-time | Unverified (judgment) | Yes |

### S10. Family and Marriage (Familia y matrimonio — 48 active items; no dating)

- **Without these words, a person cannot:** Describe people's looks and personalities, talk about extended relatives, navigate getting to know someone, marriage, or having children, or resolve family/relationship disagreements.
- **Reuses from A1 + S1–S9:** *familia, madre/mamá, padre/papá, hermano/a, hijo/a, niño/a, vivir, querer; apartamento, mudarse, compartir, meses, fecha, el año pasado, regalo, sortija, traje, fiesta, cumpleaños, celebrar, juntos, sentirse, cuidar*.
- **Tenses needed:** Full **Preterite vs. Imperfect** narrative contrast (*nos conocimos en mayo cuando vivía en Ponce*), *ser vs. estar* (appearance/character vs. emotional/marital states), and reflexive/reciprocal verbs (*nos conocimos, nos casamos, nos llevamos bien*).

| \# | Spanish (PR Everyday) | Gen. Spanish | POS | English Meaning | Spoken Freq. Band & Source | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- |
| 452 | la pareja | — | n.f. | partner, couple | 1,000–2,000 (Sub10K \#1477) | No |
| 453 | el novio / la novia | — | n.m./f. | fiancé(e); groom / bride *(scoped — no dating)* | Unverified (judgment) | No |
| 454 | el esposo / la esposa | el marido / mujer / esposo | n.m./f. | husband, wife | Top 500 (Sub10K \#328) | No |
| 455 | la boda | — | n.f. | wedding | Beyond (Sub10K \#4052) | No |
| 456 | el matrimonio | — | n.m. | marriage | Unverified (judgment) | No |
| 457 | el aniversario | — | n.m. | anniversary | Beyond (Sub10K \#4229) | No |
| 458 | el bebé | — | n.m. | baby | 500–1,000 (Sub10K \#556) | No |
| 459 | el abuelo / la abuela | — | n.m./f. | grandfather, grandmother | 1,000–2,000 (Sub10K \#1107) | No |
| 460 | el nieto / la nieta | — | n.m./f. | grandson, granddaughter | Unverified (judgment) | No |
| 461 | el tío / la tía | — | n.m./f. | uncle, aunt | Top 500 (Sub10K \#499) | No |
| 462 | el primo / la prima | — | n.m./f. | cousin | Unverified (judgment) | No |
| 463 | el sobrino / la sobrina | — | n.m./f. | nephew, niece | Beyond (Sub10K \#3459) | No |
| 464 | el suegro / la suegra | — | n.m./f. | father-in-law, mother-in-law | Beyond (Sub10K \#9300) | No |
| 465 | el amor | — | n.m. | love | Top 500 (Sub10K \#279) | No |
| 466 | la relación | — | n.f. | relationship | Top 1,000 (Davies/Spk) | No |
| 467 | el beso | — | n.m. | kiss | 1,000–2,000 (Sub10K \#1480) | No |
| 468 | el cabello | el pelo / cabello | n.m. | hair | 1,000–2,000 (Sub10K \#1595) | No |
| 469 | conocer | — | v. | to meet; to know (a person) | Top 500 (Sub10K \#431) | No |
| 470 | presentar | — | v. | to introduce (someone) | Top 1,000 (Davies/Spk) | No |
| 471 | enamorarse | — | v.prnl. | to fall in love | Beyond (Sub10K \#3028) | No |
| 472 | casarse | — | v.prnl. | to get married | Unverified (judgment) | No |
| 473 | divorciarse | — | v.prnl. | to get divorced | Unverified (judgment) | No |
| 474 | nacer | — | v. | to be born | Beyond (Sub10K \#3109) | No |
| 475 | crecer | — | v. | to grow up | Unverified (judgment) | No |
| 476 | morir | — | v. | to die | Top 500 (Sub10K \#386) | No |
| 477 | extrañar | echar de menos / extrañar | v. | to miss (someone) | Unverified (judgment) | No |
| 478 | preocuparse | — | v.prnl. | to worry | 500–1,000 (Sub10K \#503) | No |
| 479 | discutir | — | v. | to argue (also discuss) | Unverified (judgment) | No |
| 480 | perdonar | — | v. | to forgive | 1,000–2,000 (Sub10K \#1487) | No |
| 481 | recordar | — | v. | to remember | Top 1,000 (Davies/Spk) | No |
| 482 | olvidar | — | v. | to forget | 1,000–2,000 (Sub10K \#1202) | No |
| 483 | casado / casada | — | adj. | married | 1,000–2,000 (Sub10K \#1532) | No |
| 484 | soltero / soltera | — | adj. | single (unmarried) | Unverified (judgment) | No |
| 485 | embarazada | — | adj. | pregnant | 1,000–2,000 (Sub10K \#1598) | No |
| 486 | alto / alta | — | adj. | tall | Top 500 (Sub10K \#462) | No |
| 487 | bajo / baja | — | adj. | short (height) | Unverified (judgment) | No |
| 488 | delgado / delgada | delgado (PR also: flaco) | adj. | thin, slim | Unverified (judgment) | Yes |
| 489 | gordo / gorda | — | adj. | heavy, fat | Beyond (Sub10K \#3029) | No |
| 490 | joven | — | adj. | young | 500–1,000 (Sub10K \#548) | No |
| 491 | simpático / simpática | — | adj. | nice, likeable | Unverified (judgment) | No |
| 492 | alegre | — | adj. | cheerful, happy | Unverified (judgment) | No |
| 493 | tranquilo / tranquila | — | adj. | calm, easygoing | Unverified (judgment) | No |
| 494 | serio / seria | — | adj. | serious | Top 500 (Sub10K \#274) | No |
| 495 | nervioso / nerviosa | — | adj. | nervous | 1,000–2,000 (Sub10K \#1540) | No |
| 496 | enojado / enojada | enfadado / enojado (PR: molesto) | adj. | angry, upset | 2,000–3,000 (Sub10K \#2118) | Yes |
| 497 | llevarse bien / mal | — | phrase | to get along well / poorly | Unverified (judgment) | No |
| 498 | ~~salir con alguien~~ | — | phrase | ~~to date someone~~ **[EXCLUDED — Salim no-dating rule]** | Unverified (judgment) | No |
| 499 | pedir perdón | — | phrase | to apologize | Unverified (judgment) | No |
| 500 | tener miedo | — | phrase | to be afraid | Unverified (judgment) | No |

## Part 4. Verbs and Tenses

### Puerto Rican Past-Tense Calibration

In Peninsular Spanish—and therefore in Spain-oriented DELE/PCIC tables—the compound *pretérito perfecto* (*hoy he ido al banco*) commonly marks same-day completed events. In Puerto Rican and most Latin American speech, completed actions at any distance, including minutes ago, take the **pretérito indefinido** (*hoy fui al banco*). A2 active speaking drills should therefore anchor past narration on **pretérito indefinido** and **pretérito imperfecto**, leaving *pretérito perfecto* (*¿alguna vez has...?*) receptive-only until B1. All plural second-person forms use **ustedes** (no *vosotros*).

### All 116 New A2 Verbs (Dictionary Form by Situation)

| Situation | New Verbs (Dictionary Form) & Morphological Notes | Tenses Needed in Situation | | :--- | :--- | :--- | | **S1 Home & Routine (18)** | *rentar, mudarse, compartir, despertarse* (e>ie), *levantarse, bañarse, cepillarse, vestirse* (e>i; 3p pret. *vistió*), *acostarse* (o>ue), *limpiar, fregar* (e>ie), *lavar, barrer, mapear, botar, prender, apagar, arreglar* | Present (reflexives), *ir a + inf.*, basic regular preterite. | | **S2 Calendar & Weather (2)** | *llover* (o>ue; impersonal *llueve/llovió/llovía*), *durar* | Present, *ir a + inf.*, preterite + imperfect weather background. | | **S3 Eating & Food (9)** | *calentar* (e>ie), *cenar, cocinar, preparar, ordenar, pedir* (e>i; 3p pret. *pidió*), *probar* (o>ue), *servir* (e>i; 3p pret. *sirvió*), *traer* (1p *traigo*; irreg. pret. *traje/trajo*) | Present, polite request (*quisiera*), preterite. | | **S4 Shopping & Clothes (9)** | *probarse* (o>ue), *ponerse* (1p *pongo*; irreg. pret. *puse/puso*), *quitarse, llevar, costar* (o>ue), *cambiar, devolver* (o>ue), *escoger* (1p *escojo*), *gastar* | Present (reflexives + *quedar bien/mal*), preterite (purchases/returns). | | **S5 Getting Around (14)** | *guiar, parquear, doblar, cruzar* (1p pret. *crucé*), *seguir* (e>i; 1p *sigo*; 3p pret. *siguió*), *bajar, subir, parar, viajar, volar* (o>ue), *reservar, regresar, volver* (o>ue), *perderse* (e>ie) | Present, affirmative imperative (*dobla/doble, sigue/siga*), *estar + gerundio*, irregular preterite. | | **S6 Services & Banking (12)** | *sacar* (1p pret. *saqué*), *depositar, ahorrar, prestar, enviar* (*envío*), *mandar, recibir, firmar, llenar, textear, chequear, funcionar* | Present (formal *usted*), *tener que / hay que*, preterite, polite *¿podría...?* | | **S7 Friends & Free Time (14)** | *invitar, janguear, disfrutar, bailar, cantar, nadar, correr, jugar* (u>ue; 1p pret. *jugué*), *descansar, celebrar, reírse* (e>i; 3p pret. *rio*), *contar* (o>ue), *acompañar, encantar* (*gustar*-type) | Present (*gustar/encantar*), *ir a + inf.*, preterite + intro imperfect (*había, estaba, era*). | | **S8 Health & Care (9)** | *doler* (o>ue; *gustar*-type *duele/duelen*), *sentirse* (e>ie; 3p pret. *sintió*), *respirar, caerse* (1p *caigo*; 3p pret. *cayó*), *romperse, cuidar, mejorar, evitar, toser* | Present (*doler*), preterite (accidents/onset), imperfect (ongoing symptoms). | | **S9 Work & Money (15)** | *empezar* (e>ie; 1p pret. *empecé*), *terminar, ganar, cobrar, contratar, solicitar, bregar, resolver* (o>ue), *entregar* (1p pret. *entregué*), *atender* (e>ie), *asistir, explicar* (1p pret. *expliqué*), *contestar, aprender, vender* | Present, *tener que / deber*, preterite (milestones) + imperfect (past job routines). | | **S10 Love & Family (14)** | *conocer* (1p *conozco*), *presentar, enamorarse, casarse, divorciarse, nacer* (1p *nazco*), *crecer* (1p *crezco*), *morir* (o>ue; 3p pret. *murió*), *extrañar, preocuparse, discutir, perdonar, recordar* (o>ue), *olvidar* | Full **Preterite vs. Imperfect** narrative contrast, reciprocal reflexives, *ser vs. estar*. |

### 48 Standalone Verb Forms to Teach as Their Own SRS Items at A2

High-frequency irregular preterites, core imperfect states, and polite request forms cluster inside the top 2,500 spoken Spanish word forms and are typically stored and retrieved as distinct lexical entries by elementary learners. Teach these **48 forms** (drawn primarily from A1 core verbs plus key A2 verbs, matching the PCIC A2 irregular inventory) as standalone SRS items. The **34 Active** items form the core A2 speaking target; the **14 Receptive-first** items (the 7 *ellos/ustedes* forms plus 7 lower-frequency or late-A2 forms) enter listening and reading first.

| Group | Form | Infinitive | Person / Function | Spoken Freq. (Sub10K) | Speaking Tier | Unlock With |
| --- | --- | --- | --- | --- | --- | --- |
| *Irreg. Preterite (32)* | **fui** | ir / ser | yo (went / was) | Top 500 (\#455) | Active | S5 |
|  | **fuiste** | ir / ser | tú (went / were) | Unverified (judgment) | Active | S5 |
|  | **fue** | ir / ser | él/ella/Ud. (went / was; *se fue la luz*) | Top 500 (\#68) | Active | S1 |
|  | **fuimos** | ir / ser | nosotros (went / were) | Unverified (judgment) | Active | S7 |
|  | **fueron** | ir / ser | ellos/Uds. (went / were) | Top 500 (\#475) | Receptive-first | S7 |
|  | **hice** | hacer | yo (did / made) | Top 500 (\#306) | Active | S3 |
|  | **hiciste** | hacer | tú (did / made) | Top 500 (\#388) | Active | S7 |
|  | **hizo** | hacer | él/ella/Ud. (did / made) | Top 500 (\#241) | Active | S3 |
|  | **tuve** | tener | yo (had) | 500–1,000 (\#501) | Active | S5 |
|  | **tuvo** | tener | él/ella/Ud. (had) | 500–1,000 (\#676) | Active | S8 |
|  | **tuvieron** | tener | ellos/Uds. (had) | 2,000–3,000 (\#2391) | Receptive-first | S10 |
|  | **estuve** | estar | yo (was / spent time) | Unverified (judgment) | Active | S5 |
|  | **estuvo** | estar | él/ella/Ud. (was) | 500–1,000 (\#526) | Active | S7 |
|  | **estuvieron** | estar | ellos/Uds. (were) | Beyond (\#3019) | Receptive-first | S7 |
|  | **dije** | decir | yo (said / told) | Top 500 (\#182) | Active | S6 |
|  | **dijiste** | decir | tú (said / told) | Top 500 (\#325) | Active | S7 |
|  | **dijo** | decir | él/ella/Ud. (said / told) | Top 500 (\#156) | Active | S6 |
|  | **pude** | poder | yo (could / managed to) | Unverified (judgment) | Active | S6 |
|  | **pudo** | poder | él/ella/Ud. (could) | Unverified (judgment) | Active | S6 |
|  | **puse** | poner | yo (put) | 1,000–2,000 (\#1658) | Active | S4 |
|  | **puso** | poner | él/ella/Ud. (put / became) | 1,000–2,000 (\#1153) | Active | S8 |
|  | **vine** | venir | yo (came) | Unverified (judgment) | Active | S5 |
|  | **vino** | venir | él/ella/Ud. (came; homograph *vino* "wine") | Top 500 (\#492) | Active | S5 |
|  | **vinieron** | venir | ellos/Uds. (came) | 2,000–3,000 (\#2375) | Receptive-first | S7 |
|  | **supe** | saber | yo (found out) | 1,000–2,000 (\#1586) | Receptive-first | S9 |
|  | **supo** | saber | él/ella/Ud. (found out) | Beyond (\#3175) | Receptive-first | S10 |
|  | **quise** | querer | yo (tried / wanted) | Unverified (judgment) | Receptive-first | S9 |
|  | **quiso** | querer | él/ella/Ud. (wanted / refused) | 1,000–2,000 (\#1660) | Receptive-first | S10 |
|  | **trajo** | traer | él/ella/Ud. (brought) | 1,000–2,000 (\#1631) | Receptive-first | S3 |
|  | **vi** | ver | yo (saw) | Top 500 (\#313) | Active | S4 |
|  | **viste** | ver | tú (saw) | 500–1,000 (\#640) | Active | S7 |
|  | **dio** | dar | él/ella/Ud. (gave) | 500–1,000 (\#554) | Active | S5 |
| **Imperfect (14)** | **era** | ser | yo/él/ella/Ud. (was / used to be) | Top 500 (\#73) | Active | S7 |
|  | **eran** | ser | ellos/Uds. (were) | 500–1,000 (\#505) | Receptive-first | S10 |
|  | **estaba** | estar | yo/él/ella/Ud. (was — ongoing/location) | Top 500 (\#100) | Active | S7 |
|  | **estabas** | estar | tú (were) | Top 500 (\#480) | Active | S7 |
|  | **estaban** | estar | ellos/Uds. (were) | 500–1,000 (\#645) | Receptive-first | S7 |
|  | **tenía** | tener | yo/él/ella/Ud. (had / was \[age/symptom\]) | Top 500 (\#207) | Active | S8 |
|  | **había** | haber | impersonal (there was / there were) | Top 500 (\#202) | Active | S7 |
|  | **iba** | ir | yo/él/ella/Ud. (was going / used to go) | Top 500 (\#364) | Active | S8 |
|  | **iban** | ir | ellos/Uds. (were going) | 1,000–2,000 (\#1979) | Receptive-first | S10 |
|  | **podía** | poder | yo/él/ella/Ud. (could — ongoing) | 500–1,000 (\#514) | Active | S8 |
|  | **quería** | querer | yo/él/ella/Ud. (wanted) | Top 500 (\#235) | Active | S9 |
|  | **sabía** | saber | yo/él/ella/Ud. (knew) | Top 500 (\#303) | Active | S9 |
|  | **veía** | ver | yo/él/ella/Ud. (saw / used to see) | 1,000–2,000 (\#1987) | Receptive-first | S10 |
|  | **sentía** | sentir | yo/él/ella/Ud. (felt — ongoing) | 2,000–3,000 (\#2005) | Receptive-first | S8 |
| **Polite Requests (2)** | **podría** | poder | conditional (could I / could you?) | Top 500 (\#186) | Active | S6 |
|  | **quisiera** | querer | polite request (I would like...) | 500–1,000 (\#654) | Active | S3 |

## Part 5. Set Phrases and Verb-Plus-Noun Combinations

Formulaic multiword chunks account for over half of natural spoken discourse in English corpus analyses (58.6% in Erman & Warren, 2000), and teaching high-yield Spanish verb+noun combinations as single items accelerates A2 fluency. The table below consolidates all **44 set phrases** in the 500-item core list together with compositional verb+noun chunks built directly from the list's verbs and nouns, with Puerto Rican usage flagged.

| Situation | Fixed Phrase / Collocation | Meaning | Variety / Register | General Spanish Alternative | List Status |
| --- | --- | --- | --- | --- | --- |
| **S1 Home** | **se fue la luz** | the power went out | **PR** (everyday) | *se cortó la luz* | Core \#55 |
|  | **botar la basura** | to take out / throw away trash | **PR + LatAm** | *sacar / tirar la basura* | Chunk (\#44+\#28) |
|  | **prender la estufa / la luz** | to turn on the stove / light | **PR + LatAm** | *encender la cocina / luz* | Chunk (\#45+\#16/\#29) |
|  | **hacer la cama** | to make the bed | Pan-Hispanic | — | Core \#52 |
|  | **en buen estado / en mal estado** | in good / bad condition | Pan-Hispanic | — | Core \#53 |
|  | **quedarse dormido** *(PR idiom: se me pegó la frisa)* | to oversleep | Pan-Hispanic (*PR informal*) | — | Core \#54 |
| **S2 Time** | **por eso** | that's why, therefore | Pan-Hispanic | — | Core \#106 |
|  | **sin embargo** | however | Pan-Hispanic | — | Core \#107 |
|  | **a veces** | sometimes | Pan-Hispanic | — | Core \#108 |
|  | **el año pasado / el mes pasado** | last year / last month | Pan-Hispanic | — | Core \#109 |
| **S3 Food** | **hacer compra** | to go grocery shopping | **PR** (omits *la*) | *hacer la compra* | Core \#162 |
|  | **para llevar** *(spoken PR: pa' llevar)* | to go, takeout | Pan-Hispanic | — | Core \#163 |
|  | **¡buen provecho!** | enjoy your meal | Pan-Hispanic | — | Core \#134 |
|  | **pedir la cuenta** | to ask for the check | Pan-Hispanic | — | Chunk (\#156+\#140) |
|  | **dejar propina** | to leave a tip | Pan-Hispanic | — | Chunk (A1+\#141) |
| **S4 Shop** | **estar en especial** | to be on sale | **PR** | *estar en oferta / rebajas* | Core \#207 |
|  | **quedar bien / mal** | to fit well / poorly | Pan-Hispanic | — | Core \#208 |
|  | **solo estoy mirando** | I'm just looking | Pan-Hispanic | — | Core \#209 |
| **S5 Travel** | **coger pon / dar pon** | to catch / give a ride | **PR** | *pedir / dar un aventón* | Core \#257, \#258 |
|  | **coger la guagua** | to catch the bus | **PR + Caribbean** | *tomar el autobús* | Core \#260 |
|  | **echar gasolina** | to fill up with gas | **PR + LatAm** | *repostar / poner gasolina* | Core \#259 |
|  | **hacer la maleta** | to pack a suitcase | Pan-Hispanic | — | Core \#261 |
|  | **hacer una reserva** | to make a reservation | Pan-Hispanic | — | Chunk (A1+\#244) |
|  | **seguir derecho** | to go straight ahead | **PR + LatAm** | *seguir todo recto* | Chunk (\#238+\#250) |
| **S6 Services** | **hacer fila** | to stand in line | **PR + LatAm** | *hacer cola* | Core \#302 |
|  | **hacer diligencias** | to run errands | **PR + Caribbean** | *hacer recados / gestiones* | Core \#303 |
|  | **pagar con tarjeta / en efectivo** | to pay by card / in cash | Pan-Hispanic | — | Core \#304, \#305 |
|  | **sacar dinero** | to withdraw cash | Pan-Hispanic | — | Core \#306 |
|  | **dejar un mensaje** | to leave a message | Pan-Hispanic | — | Core \#307 |
| **S7 Social** | **tener ganas de (+ inf.)** | to feel like (doing) | Pan-Hispanic | — | Core \#350 |
|  | **pasarla bien** | to have a good time | **PR + LatAm** | *pasarlo bien* | Core \#351 |
|  | **cogerlo suave** | to take it easy, relax | **PR** | *tomárselo con calma* | Core \#352 |
|  | **ponerse de acuerdo** | to agree on a plan | Pan-Hispanic | — | Core \#353 |
|  | **a menudo** | often | Pan-Hispanic | — | Core \#354 |
|  | **¿qué tal?** | how's it going? | Pan-Hispanic | — | Core \#355 |
| **S8 Health** | **sacar cita** | to make an appointment | **PR + LatAm** | *pedir cita / pedir hora* | Core \#400 |
|  | **tener fiebre** | to have a fever | Pan-Hispanic | — | Core \#401 |
|  | **doler la cabeza / el estómago** | to have a headache / stomachache | Pan-Hispanic | — | Core \#402 |
|  | **ponerse enfermo** *(PR also: ponerse maluco)* | to get sick | Pan-Hispanic (*PR/LatAm*) | — | Core \#403 |
|  | **tomar la medicina** | to take medicine | Pan-Hispanic | — | Chunk (A1+\#379) |
| **S9 Work** | **buscar trabajo** | to look for a job | Pan-Hispanic | — | Core \#447 |
|  | **pedir permiso** | to ask for time off / permission | Pan-Hispanic | — | Core \#448 |
|  | **trabajar desde casa** | to work from home | Pan-Hispanic | *teletrabajar* | Core \#449 |
|  | **tiempo completo / medio tiempo** | full-time / part-time | **PR + LatAm** | *jornada completa / media jornada* | Core \#450, \#451 |
|  | **tener una reunión / entrevista** | to have a meeting / interview | Pan-Hispanic | — | Chunk (A1+\#418/\#417) |
|  | **bregar con (+ noun)** | to deal with / handle | **PR** | *encargarse de / lidiar con* | Chunk (\#433) |
| **S10 Family** | **llevarse bien / mal** | to get along well / poorly | Pan-Hispanic | — | Core \#497 |
|  | ~~**salir con alguien**~~ | ~~to date someone~~ **[EXCLUDED — Salim no-dating rule]** | Pan-Hispanic | — | Excluded (\#498) |
|  | **pedir perdón** | to apologize | Pan-Hispanic | *disculparse* | Core \#499 |
|  | **tener miedo (a/de)** | to be afraid (of) | Pan-Hispanic | — | Core \#500 |

In Puerto Rico, *coger* is completely neutral and high-frequency for transit, rides, and relaxing (*coger la guagua, coger pon, cogerlo suave*). Learners who later travel to Mexico or the Southern Cone should simply know that *tomar* or *agarrar* replaces *coger* in those varieties.

## Part 6. Small Words New at A2

These connecting, time, spatial, and degree words move a learner from isolated A1 phrases to connected A2 speech (PCIC *Nociones generales* and *Tácticas pragmáticas* A2). The first 25 are integrated directly into **S2** (and **S7** *a menudo*); the final 7 are high-frequency supplementary receptive markers verified in *Subtitles10K* and *Davies*.

| Word / Expression | Function | English Meaning | Spoken Freq. Band & Source | Core List ID |
| --- | --- | --- | --- | --- |
| **entonces** | Consequence / sequence | then, so | Top 500 (Sub10K \#108) | \#86 (S2) |
| **hasta** | Time / space limit | until, up to | Top 500 (Sub10K \#118) | \#100 (S2) |
| **antes** | Time sequence | before | Top 500 (Sub10K \#131) | \#93 (S2) |
| **después** | Time sequence | after, later | Top 500 (Sub10K \#174) | \#94 (S2) |
| **desde** | Time / space origin | since, from | Top 500 (Sub10K \#176) | \#99 (S2) |
| **luego** | Sequence | then, later | Top 500 (Sub10K \#216) | \#95 (S2) |
| **demasiado** | Excess degree | too much, too | Top 500 (Sub10K \#260) | \#103 (S2) |
| **todavía** | Continuity / aspect | still, yet | Top 500 (Davies \#211; Sub10K \#293) | \#88 (S2) |
| **casi** | Approximation | almost | Top 500 (Sub10K \#296) | \#89 (S2) |
| **mientras** | Simultaneity | while | Top 500 (Sub10K \#323) | \#87 (S2) |
| **pronto** | Imminent time | soon | Top 500 (Sub10K \#329) | \#96 (S2) |
| **cerca** | Proximity | near, close | Top 500 (Sub10K \#369) | \#104 (S2) |
| **durante** | Duration | during, for | Top 500 (Sub10K \#397) | \#101 (S2) |
| **aunque** | Concession | although, even though | Top 500 (Davies \#131; Sub10K \#438) | \#91 (S2) |
| **bastante** | Sufficiency | enough, quite | 500–1,000 (Sub10K \#515) | \#102 (S2) |
| **tampoco** | Negative addition | neither, not either | 500–1,000 (Sub10K \#524) | \#92 (S2) |
| **lejos** | Distance | far | 500–1,000 (Sub10K \#558) | \#105 (S2) |
| **anoche** | Specific past time | last night | 500–1,000 (Sub10K \#607) | \#98 (S2) |
| **además** | Addition | besides, also | 500–1,000 (Sub10K \#618) | \#90 (S2) |
| **temprano** | Relative time | early | 1,000–2,000 (Sub10K \#1070; Davies \#1578) | \#97 (S2) |
| **por eso** | Consequence | that's why, therefore | Unverified (judgment) | \#106 (S2) |
| **sin embargo** | Contrast | however | Unverified (judgment) | \#107 (S2) |
| **a veces** | Frequency | sometimes | Unverified (judgment) | \#108 (S2) |
| **el año pasado** | Past frame | last year | Unverified (judgment) | \#109 (S2) |
| **a menudo** | Frequency | often | Unverified (judgment) | \#354 (S7) |
| *sin* | *Exclusion (receptive A1/A2)* | *without* | *Top 500 (Sub10K \#119)* | *Check A1* |
| *ni* | *Negative pair (receptive)* | *neither / nor* | *Top 500 (Sub10K \#133)* | *Supp. A2* |
| *aún* | *Continuity (syn. todavía)* | *still, yet* | *Top 500 (Sub10K \#236)* | *Supp. A2* |
| *entre* | *Relation / space* | *between, among* | *Top 500 (Sub10K \#270)* | *Supp. A2* |
| *quizás / quizá* | *Uncertainty* | *maybe, perhaps* | *Top 500 (Sub10K \#249/\#288)* | *Supp. A2* |
| *apenas* | *Scarcity / immediacy* | *hardly, barely* | *Top 500 (Davies \#486; Sub10K \#1190)* | *Supp. A2* |
| *según* | *Attribution* | *according to* | *1,000–2,000 (Sub10K \#1038)* | *Supp. A2* |

## Part 7. What a Learner Must Say and Understand

Each situation provides 10 short player utterances (**Must Say**) and 10 short NPC utterances (**Must Understand**) in everyday Puerto Rican Spanish, using only assumed A1 words (including *guagua, chavos, china, habichuelas, mantecado, carro, nevera*) plus that situation's words (alongside already-unlocked S2 calendar/connector words or earlier prerequisite nouns where noted). No religious terms or pet names appear.

### S1. Home and Daily Routine

**Must Say (Player Output)**

- Quiero rentar un apartamento pequeño con un cuarto.
- ¿La renta incluye el agua y la luz?
- ¿El apartamento está amueblado o sin muebles?
- No tengo abanico ni aire acondicionado en el cuarto.
- Ayer por la noche se fue la luz en mi casa.
- Tengo que fregar y limpiar la cocina hoy.
- Voy a barrer y mapear la sala.
- ¿Dónde está el zafacón para botar la basura?
- Me despierto a las seis, me levanto y me baño.
- Me cepillo, me visto y hago la cama.

**Must Understand (NPC Input)**

- El apartamento tiene dos cuartos, balcón y marquesina para tu carro.
- La casa está en buen estado y tiene estufa y nevera.
- Soy la dueña; la renta se paga el día uno.
- Puedes compartir el apartamento con otra persona.
- Las llaves están en la primera gaveta de la cocina.
- El baño está limpio, pero el patio está un poco sucio.
- Prende el abanico porque hace mucho calor en el cuarto.
- Por favor, apaga la estufa y la luz.
- La lavadora está en el pasillo, al lado de la escalera.
- Lo siento, me quedé dormido y no arreglé la ventana.

### S2. Calendar, Weather and Everyday Connectors

**Must Say (Player Output)**

- Voy a mi casa el quince de marzo.
- En julio y agosto hace demasiado calor aquí.
- Voy a vivir en este pueblo desde enero hasta diciembre.
- Todavía está nublado y creo que va a llover pronto.
- Anoche llovió mucho; por eso hoy hay agua en la calle.
- Aunque hace viento, quiero caminar un rato.
- Salí temprano, pero casi llego tarde.
- Primero trabajo hasta el mediodía y después voy a casa.
- Yo tampoco salí el fin de semana pasado.
- ¿Cuánto dura la tormenta?

**Must Understand (NPC Input)**

- ¿Cuál es la fecha de hoy? Es cuatro de octubre.
- En septiembre y octubre a veces viene un huracán.
- El año pasado llovió durante casi todo noviembre.
- En febrero, abril y mayo el tiempo es mejor, sin embargo hoy hace calor.
- El verano aquí es largo; no tenemos invierno frío ni primavera.
- Mientras llueve, quédate en casa; luego salimos.
- Vive cerca de la ciudad, además su casa no está lejos del pueblo.
- La lluvia duró desde las tres hasta la medianoche.
- Antes de junio voy a salir de aquí; entonces hablamos después.
- Hace bastante viento hoy, ten cuidado.

### S3. Eating and Buying Food

**Must Say (Player Output)**

- Voy al supermercado a hacer compra para la semana.
- Quiero una libra de queso, seis huevos y cuatro guineos.
- ¿Tienen pescado fresco y verduras hoy?
- Quisiera ordenar arroz con habichuelas y ensalada.
- Para tomar, quiero un jugo de china sin azúcar, por favor.
- ¿Me puede traer un vaso de agua, una servilleta y un sorbeto?
- La sopa está muy rica, pero un poco salada.
- ¿Esta salsa es picante o dulce?
- Todo es para llevar, por favor.
- Mesero, la cuenta, por favor. Aquí está la propina.

**Must Understand (NPC Input)**

- Buenas tardes, aquí tiene el menú; ¿qué desea ordenar?
- Hoy preparamos pollo con papas, sopa y pescado fresco.
- El desayuno se sirve a las ocho y el almuerzo a las doce.
- ¿Quiere probar el postre? Tenemos bizcocho y mantecado.
- ¿Necesita cuchara, tenedor o cuchillo?
- En el colmado venden pan, aceite, sal, tomates y cerveza.
- Voy a calentar la comida para cenar a las siete.
- Le traje la botella de agua y dos tazas de café.
- ¿Quiere el refresco frío o caliente?
- ¡Buen provecho! Me dice si necesita algo más.

### S4. Shopping for Clothes and Everyday Things

**Must Say (Player Output)**

- Gracias, solo estoy mirando.
- Busco unos mahones cómodos y una camiseta blanca.
- ¿Tiene esta camisa en una talla más grande?
- ¿Dónde puedo probarme este traje?
- Me queda muy apretado; prefiero algo más largo.
- ¿Cuánto cuestan estos tenis y este par de medias?
- ¿Las chancletas están en especial hoy?
- Es muy caro; quiero algo más barato.
- Compré esta blusa ayer y quiero cambiarla o devolverla.
- Aquí tengo el recibo en mi cartera.

**Must Understand (NPC Input)**

- Bienvenido al centro comercial; ¿en qué le puedo ayudar?
- Los pantalones cortos están en especial hoy y mañana.
- Ese abrigo te queda muy bien y el precio es barato.
- Puedes escoger entre esa falda, la gorra o el cinturón.
- Lo siento, no tenemos espejuelos ni relojes aquí.
- Esas pantallas y la sortija son un buen regalo.
- Si no le queda bien, puede devolverlo con el recibo.
- ¿Quiere una bolsa para llevar su ropa?
- Tengo los chavos en el bolsillo de mis mahones.
- Compré un libro en la librería y gasté muy pocos chavos.

### S5. Getting Around and Driving

**Must Say (Player Output)**

- Perdone, me perdí; ¿dónde está la parada de la guagua?
- ¿Cómo llego al aeropuerto en carro?
- Hay mucho tapón en la carretera hoy.
- Necesito parar en la estación para echar gasolina.
- Tengo un problema con una goma de mi carro.
- ¿Dónde puedo parquear cerca de aquí?
- ¿Me puedes dar pon hasta la estación del tren?
- Quiero comprar un boleto de avión y reservar un hotel.
- Hoy voy a coger la guagua para regresar a casa.
- Ya hice la maleta y tengo mi pasaporte y mi licencia.

**Must Understand (NPC Input)**

- Sigue derecho dos cuadras y dobla a la izquierda en la luz del semáforo.
- Cruza la calle en la esquina; el parqueo está enfrente.
- El hotel está detrás del puente, a la derecha.
- Sube a esta guagua y baja en la tercera parada.
- No guíes rápido; hay un tapón más adelante.
- La salida para la carretera está atrás, cerca de la entrada.
- Si no tienes carro, puedes coger pon conmigo o tomar un taxi.
- Mi viaje en barco fue bueno, pero volví cansado.
- Mira el mapa antes de salir en bicicleta.
- El avión sale temprano, así que llega al aeropuerto con tiempo.

### S6. Town Services, Banking and Errands

**Must Say (Player Output)**

- Hoy tengo que hacer varias diligencias en el pueblo.
- Necesito sacar dinero del cajero automático.
- Quiero depositar estos dólares en el banco.
- ¿Puedo pagar con tarjeta o solo en efectivo?
- ¿Tiene cambio o menudo para veinte dólares?
- Quiero mandar este paquete y esta carta por correo.
- ¿Cuál es la dirección y el código postal?
- Llené el formulario; ¿dónde tengo que firmar?
- Mi celular no tiene internet y no funciona bien.
- Necesito llamar a la policía y a los bomberos, es urgente.

**Must Understand (NPC Input)**

- Tiene que hacer fila aquí; el banco está abierto hasta las cuatro.
- La oficina de correos está cerrada hoy.
- Le mandé una copia de la factura por correo electrónico.
- Chequee su celular; le envié un mensaje hoy por la mañana.
- Si nadie habla, puede dejar un mensaje en mi celular.
- La biblioteca es gratis para todas las personas del pueblo.
- No puedo prestarte chavos hoy porque estoy ahorrando.
- Recibí tu carta ayer y te voy a textear más tarde.
- ¿Me podría dar una copia de la factura?
- Firme en el formulario y tome una copia.

### S7. Friends, Neighbors and Free Time

**Must Say (Player Output)**

- Hola vecino, ¿qué tal? ¿Estás libre este fin de semana?
- Tengo ganas de ir a la playa o a la piscina.
- ¿Quieres acompañarme al cine esta noche?
- Vamos a janguear con el corillo en el bar.
- Te invito a celebrar mi cumpleaños en mi casa.
- Me encanta bailar, cantar y escuchar música.
- A veces corro en el parque y juego pelota con mis panas.
- La película estuvo muy chévere y muy divertida.
- Hoy estoy ocupado, mejor nos ponemos de acuerdo mañana.
- Cógelo suave y descansa este domingo.

**Must Understand (NPC Input)**

- ¡Qué bueno verte! Ayer la pasamos bien en el concierto.
- Mi deporte favorito es nadar en el mar o en el río.
- Fui a la montaña con unos amigos y nos reímos mucho.
- A menudo caminamos juntos por el parque por la tarde.
- Ese juego estuvo aburrido; no lo disfruté mucho.
- Cuéntame qué hiciste anoche en la fiesta.
- Había mucha gente en el bar, pero la música era genial.
- Te invité a la fiesta; ¿vienes con el corillo?
- Esa canción es mi favorita; siempre la cantamos juntos.
- Estaba cansado después del trabajo y solo quería descansar.

### S8. Health and Medical Care

**Must Say (Player Output)**

- No me siento bien; creo que me puse enfermo.
- Quiero sacar cita con el médico para hoy.
- Me duele mucho la cabeza y la garganta.
- Tengo fiebre desde anoche y tengo mucha tos.
- Creo que es solo un catarro o una alergia.
- Me caí y me rompí un brazo; tengo una herida en la pierna.
- Siento un dolor fuerte en el pecho y me cuesta respirar.
- Estoy muy débil y mareado; necesito ir a la sala de emergencia.
- Aquí está mi tarjeta del plan médico.
- Voy a la farmacia a buscar la medicina con esta receta.

**Must Understand (NPC Input)**

- ¿Dónde le duele exactamente? ¿En el estómago o en la espalda?
- Abre la boca, por favor; tienes la garganta roja.
- La enfermera va a ver sus ojos, nariz, boca y dientes.
- Tome una pastilla cada ocho horas después de comer.
- Tenía fiebre alta, por eso llamaron a una ambulancia.
- Para cuidar tu salud, haz ejercicio y come comida sana.
- Evita caminar mucho si te duele el pie.
- Tose mucho; vamos a ver si mejora en tres días.
- No es una enfermedad fuerte, pero necesita descansar.
- Con su plan médico la medicina en la farmacia es barata.

### S9. Work and Earning a Living

**Must Say (Player Output)**

- Estoy desempleado y estoy buscando trabajo en el pueblo.
- Quiero solicitar este empleo; aquí está mi resumé.
- Tengo tres años de experiencia atendiendo clientes.
- Soy una persona responsable, puntual y trabajadora.
- Estoy disponible para trabajar tiempo completo o medio tiempo.
- Mañana tengo una entrevista con el gerente de la empresa.
- ¿Cuál es el horario, el turno y el sueldo?
- Ya empecé el proyecto y hoy termino esta tarea.
- Quiero pedir permiso para tomar vacaciones en julio.
- Hoy voy a trabajar desde casa y bregar con los correos.

**Must Understand (NPC Input)**

- Bienvenido a la oficina; yo soy tu jefe y ellos son tus compañeros.
- Tenemos una reunión a las diez; todos los empleados deben asistir.
- ¿Me puedes explicar cómo resolviste el problema con el cliente?
- Tienes que entregar este contrato antes del viernes.
- Contesté el teléfono y vendí muchas cosas en el negocio.
- Vamos a contratar a una persona nueva para el turno de la tarde.
- Aquí se cobra los viernes y se gana un buen sueldo.
- Al principio trabajaba medio tiempo mientras aprendía la profesión.
- La gerente me dijo que el proyecto está muy bien.
- Gracias por bregar con las facturas de la empresa hoy.

### S10. Family and Marriage (no dating)

**Must Say (Player Output)**

- Te quiero presentar a mi prometido; nos conocimos en mayo y nos llevamos muy bien.
- Mis abuelos y mis tíos viven en el mismo pueblo.
- Tengo dos primos jóvenes y una sobrina bebé.
- Mi esposa es alta, delgada y tiene el cabello largo.
- Mi futuro esposo es muy simpático, alegre y tranquilo.
- Nos conocimos el año pasado y nos enamoramos rápido.
- Nos vamos a casar en diciembre; la boda es en la playa.
- Hoy celebramos nuestro aniversario de matrimonio.
- Perdóname, no quería discutir contigo ni verte enojado.
- Te extraño mucho y me preocupo por ti cuando viajas.

**Must Understand (NPC Input)**

- ¿Eres casado o soltero? ¿Tienes pareja?
- Mi hermana está embarazada; el bebé nace en agosto.
- Crecí con mis abuelos y nos llevamos muy bien.
- Mis suegros son un poco serios, pero muy buenas personas.
- Mi tío era bajo y un poco gordo; murió el año pasado.
- Sus padres se divorciaron cuando ella era joven.
- Me pongo nervioso cuando conozco a la familia de mi prometida.
- Nunca voy a olvidar nuestro primer beso ni nuestra boda.
- ¿Recuerdas cuando teníamos miedo de vivir juntos?
- Mis nietos están felices porque tienen una buena relación con todos.

## Part 8. Recommended Order of Situations and Dependencies

The sequence **S1 through S10** balances daily usefulness, spoken-frequency payoff, and grammatical progression so that every newly opened situation builds on vocabulary and verb structures already active in earlier zones.

| Unlock Order | Situation | Depends On | Why This Position (Usefulness, Frequency, Grammar Load) |
| --- | --- | --- | --- |
| **1** | **S1. Home and Daily Routine** | A1 only | Establishes the player's residence and daily loop; introduces reflexive pronouns (*levantarse, bañarse*) in present tense before past morphology begins. |
| **2** | **S2. Calendar, Weather and Connectors** | A1, S1 | Delivers the highest density of Top-500 spoken small words (*entonces, mientras, todavía, casi, antes, después, aunque*) plus all 12 months, unlocking dates and clause linking for S3–S10. |
| **3** | **S3. Eating and Buying Food** | A1, S1, S2 | Highest daily transactional frequency; adds stem-changing present verbs (*pedir, servir, probar*), polite *quisiera*, and initial regular preterites (*pedí, cociné*). |
| **4** | **S4. Shopping for Clothes and Things** | A1, S2, S3 | Reuses pricing and buying; pairs reflexive fitting verbs (*probarse, ponerse, quitarse*) with *gustar*-type *quedar bien/mal* and purchase/return preterites (*compré, cambié, vi, puse*). |
| **5** | **S5. Getting Around and Driving** | A1, S2, S4 | Opens town mobility; introduces affirmative commands for directions (*dobla, sigue, cruza*) and core irregular preterites (*fui, vine, estuve, dio*). |
| **6** | **S6. Town Services, Banking and Errands** | A1, S2, S3, S5 | Unlocks banking, mail, paperwork, and messaging; introduces formal *usted*, obligation (*tener que / hay que*), polite *podría*, and irregular preterites (*dije, pude*). |
| **7** | **S7. Friends, Neighbors and Free Time** | A1, S2, S3, S5 | Opens the social network and weekend narratives; introduces the **imperfect** via its highest-frequency states (*era, estaba, había*) alongside preterite outings. |
| **8** | **S8. Health and Medical Care** | A1, S1, S2, S6 | Combines *doler* (*gustar*-type), appointment and insurance logistics from S6, and the first functional **imperfect vs. preterite** split (ongoing *tenía fiebre / me sentía mal* vs. sudden *me caí / me rompí*). |
| **9** | **S9. Work and Earning a Living** | A1, S2, S6, S7 | Shifts to workplace register; uses imperfect for past job routines (*trabajaba, atendía*) and preterite for hiring and task milestones (*empecé, terminé, supe*). |
| **10** | **S10. Family and Marriage** | A1, S2, S7, S8, S9 | Richest biographical and emotional lexicon; integrates full **Preterite vs. Imperfect** storytelling, *ser vs. estar* (traits vs. states), and reciprocal reflexives (*nos conocimos, nos casamos, nos llevamos bien*). |

## Part 9. What Holds for Any Language vs. What Is Specific to Spanish

| Architectural Layer | CEFR-Universal (Holds for Any Language) | Specific to Spanish (and Puerto Rican Spanish for English Adults) |
| --- | --- | --- |
| **Situations** | The 10 daily-life domains map directly onto *Waystage 1990*'s 14 themes and the CEFR Action-Oriented Approach (home, time/weather, food, shopping, transport, services, social/leisure, health, work, family/relationships). | Everyday Puerto Rican lexical ecology: *se fue la luz, huracán, marquesina, abanico, plan médico, sala de emergencia, colmado, tapón, coger pon, janguear, bregar, resumé*, US *dólar*, and *libra* (rather than metric *kilo*). |
| **"Must Say / Understand" Lists** | Core A2 communicative functions—renting, ordering food, checking sizes and returns, giving directions, booking appointments, making/declining invitations, describing symptoms, job-interviewing, and narrating simple past events—come directly from CEFR A2/A2+ descriptors. | Spanish morphosyntactic patterns: *gustar*-type dative verbs (*me duele la cabeza, me queda apretado, me encanta*), reflexive routine and change-of-state verbs (*levantarse, probarse, ponerse enfermo, casarse*), *tener* for states (*tener fiebre, tener miedo*), and **ustedes** replacing *vosotros*. |
| **Unlock Order** | The progression from immediate personal survival (home, time, food, shopping) through town mobility and services to social life, health, work, and biography transfers across languages. | Mid-to-late sequencing (S4–S10) reflects Spanish grammar load: delaying S8–S10 until **pretérito indefinido vs. pretérito imperfecto** and **ser vs. estar** stabilize, and prioritizing *indefinido* over *pretérito perfecto* for Puerto Rican/Latin American past narration. |
| **Size & Skill Targets** | The \~1,000–1,200 core base-word A2 floor and the 50%–75% productive-to-receptive lag hold across European languages. | The **48 standalone irregular past/imperfect SRS items** reflect Spanish verbal inflectional richness; English-L1 learners also benefit from \~350–500 transparent Romance cognates while needing explicit guardrails for \~25 high-risk A2 false friends (*embarazada, sopa, librería, vaso, pie, carta, dirección, efectivo, asistir, atender, recordar, contestar, largo, sano, simpático, boda, disponible*). |

## Audit of Potential Missing PCIC A1 Words

Because 02-all-40-scenes was unavailable in the workspace, we could not run an automated diff against your \~500-word A1 course. Below are **60 high-priority items** that the Instituto Cervantes (*Nociones generales*, *Nociones específicas*, and *Las palabras del español*) places at **A1** and that \~500-word listening-first courses sometimes omit. Diff 02-all-40-scenes against this checklist and add any missing items to a brief A1-to-A2 bridge before opening S1:

- **Time, Days and Ordinals (14):** *lunes, martes, miércoles, jueves, viernes, sábado, domingo; ayer, hoy, mañana, siempre, nunca; primero, segundo* (plus *tercero*).
- **Core Numbers and Quantifiers (8):** *cero, veinte, treinta, cincuenta, cien, mil; alguno/algún, ninguno/ningún*.
- **Core Places, Objects and Food (12):** *escuela, calle, tienda, restaurante, hospital, baño, cocina, cama, mesa, silla, ropa, zapatos*.
- **Core People and Basic Descriptions (10):** *madre/mamá, padre/papá, hermano/a, hijo/a, amigo/a; grande, pequeño, viejo, nuevo, cansado*.
- **Core A1 Verbs and Function Words (10):** *abrir, cerrar, caminar, esperar, buscar, ayudar, necesitar, entender, escuchar; sin, también, aquí, allí* (note: *conocer, llevar, pedir, traer, volver, empezar, terminar* are already placed in the A2 tables above).
- **Core Polite Formulas and Personal Info (6):** *perdón / disculpe, por favor, de nada, mucho gusto; edad, nacionalidad / idioma*.

## Spreadsheet-Ready Master Word List (All 500 Core New A2 Items)

This flat table contains all 500 new core A2 items with every column requested in Part 2 for direct copy-paste into a spreadsheet. Abbreviations: Sub10K = Wiktionary Spanish Subtitles 27.4M (orthographic form rank); Davies = Davies *Frequency Dictionary of Spanish* (lemma rank); Davies/Spk = Davies-derived Top 1,000 lemma table; OpenSub = OpenSubtitles verified rank; Unverified (judgment) = absent from opened frequency excerpts (or only attested via a homograph or rare inflection).

| ID | Spanish (PR Everyday) | General Spanish (if diff.) | POS | English Meaning | Situation | Spoken-Frequency Band & Source | A2 Placement Basis | Cognate / False Friend | Picturable | PR Confirm |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | el apartamento | el piso / apartamento | n.m. | apartment | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 2 | el cuarto | el dormitorio / habitación | n.m. | bedroom | S1 Home & Routine | Top 500 (Sub10K \#494) | PCIC; Frequency | False friend (*quarter*) | Yes | No |
| 3 | la sala | el salón / sala de estar | n.f. | living room | S1 Home & Routine | Top 1,000 (Davies/Spk) | PCIC; Frequency | No | Yes | No |
| 4 | el pasillo | — | n.m. | hallway | S1 Home & Routine | 2,000–3,000 (Sub10K \#2467) | PCIC; Frequency | No | Yes | No |
| 5 | el balcón | el balcón / terraza | n.m. | balcony, front porch | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment | Cognate | Yes | Yes |
| 6 | la marquesina | el garaje | n.f. | carport, covered garage | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | False friend (*marquee*) | Yes | No |
| 7 | el patio | — | n.m. | yard, patio | S1 Home & Routine | Beyond (Sub10K \#3428) | PCIC; Waystage | Cognate | Yes | No |
| 8 | la ventana | — | n.f. | window | S1 Home & Routine | 1,000–2,000 (Sub10K \#1033) | PCIC; Frequency | No | Yes | No |
| 9 | la pared | — | n.f. | wall | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 10 | el techo | — | n.m. | ceiling, roof | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 11 | la escalera | — | n.f. | stairs, staircase | S1 Home & Routine | 2,000–3,000 (Sub10K \#2149) | PCIC; Frequency | No | Yes | No |
| 12 | la llave | — | n.f. | key | S1 Home & Routine | 1,000–2,000 (Sub10K \#1219) | PCIC; Waystage; Frequency | No | Yes | No |
| 13 | el sofá | — | n.m. | sofa, couch | S1 Home & Routine | Unverified (judgment) | PCIC | Cognate | Yes | No |
| 14 | el clóset | el armario | n.m. | closet | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment | Cognate (loan) | Yes | Yes |
| 15 | la gaveta | el cajón | n.f. | drawer | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | No | Yes | Yes |
| 16 | la estufa | la cocina | n.f. | stove | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment | Partial cognate | Yes | No |
| 17 | el fregadero | el fregadero / lavaplatos | n.m. | kitchen sink | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment | No | Yes | Yes |
| 18 | la lavadora | — | n.f. | washing machine | S1 Home & Routine | Unverified (judgment) | PCIC | No | Yes | No |
| 19 | el abanico | el ventilador | n.m. | electric fan | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | No | Yes | No |
| 20 | el aire acondicionado | — | n.m. | air conditioning | S1 Home & Routine | Unverified (judgment) | PCIC | Cognate | Yes | No |
| 21 | el zafacón | el cubo de basura | n.m. | trash can | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | No | Yes | No |
| 22 | la frisa | la manta / cobija | n.f. | blanket | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | No | Yes | Yes |
| 23 | la toalla | — | n.f. | towel | S1 Home & Routine | Beyond (Sub10K \#4310) | PCIC; Waystage | Partial cognate | Yes | No |
| 24 | el jabón | — | n.m. | soap | S1 Home & Routine | Beyond (Sub10K \#4963) | PCIC; Waystage | No | Yes | No |
| 25 | el cepillo de dientes | — | n.m. | toothbrush | S1 Home & Routine | Unverified (judgment) | PCIC | No | Yes | No |
| 26 | la renta | el alquiler | n.f. | rent | S1 Home & Routine | Beyond (Sub10K \#4291) | PCIC; Waystage | Cognate | No | Yes |
| 27 | el dueño / la dueña | el propietario / casero | n.m./f. | landlord, owner | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Partly | Yes |
| 28 | la basura | — | n.f. | trash, garbage | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 29 | la luz | — | n.f. | light, electricity | S1 Home & Routine | 500–1,000 (Sub10K \#504) | PCIC; Frequency | No | Partly | No |
| 30 | rentar | alquilar | v. | to rent | S1 Home & Routine | Beyond (Sub10K \#4291) | PCIC; Waystage | Cognate | No | Yes |
| 31 | mudarse | mudarse / cambiarse de casa | v.prnl. | to move house | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 32 | compartir | — | v. | to share | S1 Home & Routine | Unverified (judgment) | PCIC | No | Partly | No |
| 33 | despertarse | — | v.prnl. | to wake up | S1 Home & Routine | 1,000–2,000 (Sub10K \#1041) | PCIC; Waystage; Frequency | No | Yes | No |
| 34 | levantarse | — | v.prnl. | to get up | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 35 | bañarse | ducharse | v.prnl. | to shower, bathe | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | Partial cognate | Yes | No |
| 36 | cepillarse | — | v.prnl. | to brush (teeth/hair) | S1 Home & Routine | Unverified (judgment) | PCIC | No | Yes | No |
| 37 | vestirse | — | v.prnl. | to get dressed | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 38 | acostarse | — | v.prnl. | to go to bed, lie down | S1 Home & Routine | Beyond (Sub10K \#9294) | PCIC; Waystage | No | Yes | No |
| 39 | limpiar | — | v. | to clean | S1 Home & Routine | 2,000–3,000 (Sub10K \#2192) | PCIC; Waystage; Frequency | No | Yes | No |
| 40 | fregar | lavar los platos | v. | to wash dishes | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 41 | lavar | — | v. | to wash (clothes/hands) | S1 Home & Routine | Beyond (Sub10K \#4213) | PCIC; Waystage | No | Yes | No |
| 42 | barrer | — | v. | to sweep | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment | No | Yes | No |
| 43 | mapear | fregar el suelo / trapear | v. | to mop | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | Cognate (loan; false friend *map*) | Yes | No |
| 44 | botar | tirar | v. | to throw away | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | No | Yes | Yes |
| 45 | prender | encender | v. | to turn on (light/stove) | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment (PR) | No | Partly | Yes |
| 46 | apagar | — | v. | to turn off | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 47 | arreglar | — | v. | to fix, tidy up | S1 Home & Routine | 1,000–2,000 (Sub10K \#1531) | PCIC; Frequency | No | Partly | No |
| 48 | limpio / limpia | — | adj. | clean | S1 Home & Routine | 2,000–3,000 (Sub10K \#2192) | PCIC; Waystage; Frequency | No | Partly | No |
| 49 | sucio / sucia | — | adj. | dirty | S1 Home & Routine | 1,000–2,000 (Davies \#1854) | PCIC; Waystage; Frequency | No | Partly | No |
| 50 | amueblado / amueblada | — | adj. | furnished | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 51 | oscuro / oscura | — | adj. | dark | S1 Home & Routine | 500–1,000 (Davies \#802) | PCIC; Frequency | Partial cognate | Partly | No |
| 52 | hacer la cama | — | phrase | to make the bed | S1 Home & Routine | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 53 | en buen estado | — | phrase | in good condition | S1 Home & Routine | Unverified (judgment) | PCIC | No | No | No |
| 54 | quedarse dormido | — | phrase | to oversleep | S1 Home & Routine | Unverified (judgment) | PCIC; Judgment | No | Partly | No |
| 55 | se fue la luz | — | phrase | the power went out | S1 Home & Routine | Unverified (judgment) | Judgment (PR) | No | Partly | No |
| 56 | enero | — | n.m. | January | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1449) | PCIC; Waystage; User rule | Partial cognate | No | No |
| 57 | febrero | — | n.m. | February | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1722) | PCIC; Waystage; User rule | Cognate | No | No |
| 58 | marzo | — | n.m. | March | S2 Calendar & Connectors | 2,000–3,000 (Davies \#2002) | PCIC; Waystage; User rule | Cognate | No | No |
| 59 | abril | — | n.m. | April | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1922) | PCIC; Waystage; User rule | Cognate | No | No |
| 60 | mayo | — | n.m. | May | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1422) | PCIC; Waystage; User rule | Cognate | No | No |
| 61 | junio | — | n.m. | June | S2 Calendar & Connectors | 2,000–3,000 (Davies \#2349) | PCIC; Waystage; User rule | Cognate | No | No |
| 62 | julio | — | n.m. | July | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1559) | PCIC; Waystage; User rule | Cognate | No | No |
| 63 | agosto | — | n.m. | August | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1244) | PCIC; Waystage; User rule | Cognate | No | No |
| 64 | septiembre | — | n.m. | September | S2 Calendar & Connectors | 2,000–3,000 (Davies \#2574) | PCIC; Waystage; User rule | Cognate | No | No |
| 65 | octubre | — | n.m. | October | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1688) | PCIC; Waystage; User rule | Cognate | No | No |
| 66 | noviembre | — | n.m. | November | S2 Calendar & Connectors | 2,000–3,000 (Davies \#2148) | PCIC; Waystage; User rule | Cognate | No | No |
| 67 | diciembre | — | n.m. | December | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1341) | PCIC; Waystage; User rule | Cognate | No | No |
| 68 | el verano | — | n.m. | summer | S2 Calendar & Connectors | 500–1,000 (Davies \#893) | PCIC; Waystage; Frequency | No | Partly | No |
| 69 | el invierno | — | n.m. | winter | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1340) | PCIC; Waystage; Frequency | No | Partly | No |
| 70 | la primavera | — | n.f. | spring | S2 Calendar & Connectors | 2,000–3,000 (Davies \#2325) | PCIC; Waystage; Frequency | No | Partly | No |
| 71 | el otoño | — | n.m. | autumn, fall | S2 Calendar & Connectors | Beyond (Davies \#3357) | PCIC; Waystage | No | Partly | No |
| 72 | la fecha | — | n.f. | date | S2 Calendar & Connectors | 500–1,000 (Davies \#749) | PCIC; Waystage; Frequency | No | Partly | No |
| 73 | el mes | — | n.m. | month | S2 Calendar & Connectors | Top 500 (Davies \#210) | PCIC; Waystage; Frequency | No | Partly | No |
| 74 | el fin de semana | — | n.m. | weekend | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | No | No |
| 75 | el rato | — | n.m. | while, short time | S2 Calendar & Connectors | 1,000–2,000 (Sub10K \#1029) | PCIC; Frequency | False friend (*rat*) | No | No |
| 76 | el mediodía | — | n.m. | noon, midday | S2 Calendar & Connectors | 2,000–3,000 (Davies \#2618) | PCIC; Waystage; Frequency | No | Partly | No |
| 77 | la medianoche | — | n.f. | midnight | S2 Calendar & Connectors | 2,000–3,000 (Sub10K \#2397) | PCIC; Waystage; Frequency | No | Partly | No |
| 78 | la lluvia | — | n.f. | rain | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1217) | PCIC; Waystage; Frequency | No | Yes | No |
| 79 | llover | — | v. | to rain | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 80 | el viento | — | n.m. | wind | S2 Calendar & Connectors | 1,000–2,000 (Davies \#1216) | PCIC; Waystage; Frequency | No | Partly | No |
| 81 | la nube | — | n.f. | cloud | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 82 | la tormenta | — | n.f. | storm | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage | Partial cognate | Yes | No |
| 83 | el huracán | — | n.m. | hurricane | S2 Calendar & Connectors | Unverified (judgment) | Judgment (PR) | Cognate | Yes | No |
| 84 | nublado / nublada | — | adj. | cloudy | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 85 | durar | — | v. | to last | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 86 | entonces | — | adv./conj. | then, so | S2 Calendar & Connectors | Top 500 (Sub10K \#108) | PCIC; Frequency | No | No | No |
| 87 | mientras | — | conj. | while | S2 Calendar & Connectors | Top 500 (Sub10K \#323) | PCIC; Frequency | No | No | No |
| 88 | todavía | — | adv. | still, yet | S2 Calendar & Connectors | Top 500 (Davies \#211) | PCIC; Waystage; Frequency | No | No | No |
| 89 | casi | — | adv. | almost | S2 Calendar & Connectors | Top 500 (Sub10K \#296) | PCIC; Waystage; Frequency | No | No | No |
| 90 | además | — | adv. | besides, also | S2 Calendar & Connectors | 500–1,000 (Sub10K \#618) | PCIC; Frequency | No | No | No |
| 91 | aunque | — | conj. | although, even though | S2 Calendar & Connectors | Top 500 (Davies \#131) | PCIC; DELE A2; Frequency | No | No | No |
| 92 | tampoco | — | adv. | neither, not either | S2 Calendar & Connectors | 500–1,000 (Sub10K \#524) | PCIC; Waystage; Frequency | No | No | No |
| 93 | antes | — | adv. | before | S2 Calendar & Connectors | Top 500 (Sub10K \#131) | PCIC; Waystage; Frequency | No | No | No |
| 94 | después | — | adv. | after, later | S2 Calendar & Connectors | Top 500 (Sub10K \#174) | PCIC; Waystage; Frequency | No | No | No |
| 95 | luego | — | adv. | then, later | S2 Calendar & Connectors | Top 500 (Sub10K \#216) | PCIC; Waystage; Frequency | No | No | No |
| 96 | pronto | — | adv. | soon | S2 Calendar & Connectors | Top 500 (Sub10K \#329) | PCIC; Waystage; Frequency | No | No | No |
| 97 | temprano | — | adv. | early | S2 Calendar & Connectors | 1,000–2,000 (Sub10K \#1070) | PCIC; Waystage; Frequency | No | No | No |
| 98 | anoche | — | adv. | last night | S2 Calendar & Connectors | 500–1,000 (Sub10K \#607) | PCIC; Waystage; Frequency | No | No | No |
| 99 | desde | — | prep. | since, from | S2 Calendar & Connectors | Top 500 (Sub10K \#176) | PCIC; Waystage; Frequency | No | No | No |
| 100 | hasta | — | prep. | until, up to | S2 Calendar & Connectors | Top 500 (Sub10K \#118) | PCIC; Waystage; Frequency | No | No | No |
| 101 | durante | — | prep. | during, for | S2 Calendar & Connectors | Top 500 (Sub10K \#397) | PCIC; Waystage; Frequency | Partial cognate | No | No |
| 102 | bastante | — | adv./adj. | enough, quite | S2 Calendar & Connectors | 500–1,000 (Sub10K \#515) | PCIC; Waystage; Frequency | No | No | No |
| 103 | demasiado | — | adv./adj. | too much, too | S2 Calendar & Connectors | Top 500 (Sub10K \#260) | PCIC; Waystage; Frequency | No | No | No |
| 104 | cerca | — | adv. | near, close | S2 Calendar & Connectors | Top 500 (Sub10K \#369) | PCIC; Waystage; Frequency | No | Partly | No |
| 105 | lejos | — | adv. | far | S2 Calendar & Connectors | 500–1,000 (Sub10K \#558) | PCIC; Waystage; Frequency | No | Partly | No |
| 106 | por eso | — | phrase | that's why, therefore | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 107 | sin embargo | — | phrase | however | S2 Calendar & Connectors | Unverified (judgment) | PCIC | No | No | No |
| 108 | a veces | — | phrase | sometimes | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 109 | el año pasado | — | phrase | last year | S2 Calendar & Connectors | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | No | No |
| 110 | el desayuno | — | n.m. | breakfast | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Partly | No |
| 111 | el almuerzo | — | n.m. | lunch | S3 Eating & Food | 1,000–2,000 (Sub10K \#1982) | PCIC; Waystage; DELE A2 | No | Partly | No |
| 112 | la cena | — | n.f. | dinner | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Partly | No |
| 113 | el pescado | — | n.m. | fish (food) | S3 Eating & Food | 2,000–3,000 (Sub10K \#2481) | PCIC; Waystage; Frequency | No | Yes | No |
| 114 | el huevo | — | n.m. | egg | S3 Eating & Food | Beyond (Sub10K \#3171) | PCIC; Waystage | No | Yes | No |
| 115 | el queso | — | n.m. | cheese | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 116 | la verdura | la verdura / vegetales | n.f. | vegetable | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Yes | Yes |
| 117 | la ensalada | — | n.f. | salad | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 118 | la sopa | — | n.f. | soup | S3 Eating & Food | 2,000–3,000 (Sub10K \#2927) | PCIC; Waystage; Frequency | False friend (*soap*) | Yes | No |
| 119 | el guineo | el plátano / banana | n.m. | banana | S3 Eating & Food | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | No |
| 120 | salado / salada | — | adj. | salty | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Partial cognate | No | No |
| 121 | el tomate | — | n.m. | tomato | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 122 | calentar | — | v. | to heat up | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 123 | fresco / fresca | — | adj. | fresh | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Cognate | Partly | No |
| 124 | la papa | la patata / papa | n.f. | potato | S3 Eating & Food | Beyond (Sub10K \#3087) | PCIC; Waystage | False friend (*papa* dad) | Yes | No |
| 125 | el aceite | — | n.m. | cooking oil | S3 Eating & Food | Unverified (judgment) | PCIC | No | Yes | No |
| 126 | la sal | — | n.f. | salt | S3 Eating & Food | 2,000–3,000 (Davies \#2608) | PCIC; Waystage; Frequency | Partial cognate | Yes | No |
| 127 | el azúcar | — | n.m. | sugar | S3 Eating & Food | 2,000–3,000 (Sub10K \#2088) | PCIC; Waystage; Frequency | Partial cognate | Yes | No |
| 128 | la salsa | — | n.f. | sauce | S3 Eating & Food | Beyond (Sub10K \#3097) | PCIC | Cognate | Yes | No |
| 129 | el postre | — | n.m. | dessert | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 130 | el bizcocho | el pastel / tarta | n.m. | cake | S3 Eating & Food | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 131 | el jugo | el zumo / jugo | n.m. | juice | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 132 | el refresco | — | n.m. | soda, soft drink | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Partial cognate | Yes | No |
| 133 | la cerveza | — | n.f. | beer | S3 Eating & Food | 1,000–2,000 (Sub10K \#1174) | PCIC; Waystage; Frequency | No | Yes | No |
| 134 | ¡buen provecho! | — | phrase | enjoy your meal | S3 Eating & Food | Unverified (judgment) | PCIC; Judgment | No | No | No |
| 135 | el supermercado | — | n.m. | supermarket | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 136 | el colmado | la tienda de comestibles | n.m. | corner grocery store | S3 Eating & Food | Unverified (judgment) | Judgment (PR) | No | Yes | Yes |
| 137 | cenar | — | v. | to have dinner | S3 Eating & Food | 1,000–2,000 (Sub10K \#1125) | PCIC; Waystage; Frequency | No | Yes | No |
| 138 | el mesero / la mesera | el camarero / camarera | n.m./f. | waiter, waitress | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 139 | el menú | la carta / el menú | n.m. | menu | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Yes | No |
| 140 | la cuenta | — | n.f. | restaurant bill, check | S3 Eating & Food | Top 500 (Sub10K \#287) | PCIC; Waystage; Frequency | No | Partly | No |
| 141 | la propina | — | n.f. | tip | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 142 | el plato | — | n.m. | plate, dish | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Yes | No |
| 143 | el vaso | — | n.m. | drinking glass | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | False friend (*vase*) | Yes | No |
| 144 | la taza | — | n.f. | cup, mug | S3 Eating & Food | 2,000–3,000 (Sub10K \#2373) | PCIC; Waystage; Frequency | No | Yes | No |
| 145 | la cuchara | — | n.f. | spoon | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 146 | el tenedor | — | n.m. | fork | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 147 | el cuchillo | — | n.m. | knife | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 148 | la servilleta | — | n.f. | napkin | S3 Eating & Food | Unverified (judgment) | PCIC | No | Yes | No |
| 149 | el sorbeto | la pajita / popote | n.m. | drinking straw | S3 Eating & Food | Unverified (judgment) | Judgment (PR) | False friend (*sorbet*) | Yes | Yes |
| 150 | la botella | — | n.f. | bottle | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 151 | picante | — | adj. | spicy | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 152 | la libra | el kilo / medio kilo | n.f. | pound (weight) | S3 Eating & Food | Unverified (judgment) | Judgment (PR) | No | Partly | No |
| 153 | cocinar | — | v. | to cook | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 154 | preparar | — | v. | to prepare, make (food) | S3 Eating & Food | Beyond (Sub10K \#3168) | PCIC; Waystage | Cognate | Partly | No |
| 155 | ordenar | pedir | v. | to order (food) | S3 Eating & Food | Unverified (judgment) | PCIC (LatAm); Waystage | Cognate | No | Yes |
| 156 | pedir | — | v. | to ask for, order | S3 Eating & Food | 1,000–2,000 (Sub10K \#1482) | PCIC; Waystage; Frequency | No | No | No |
| 157 | probar | — | v. | to taste, try | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | False friend (*probe*) | Partly | No |
| 158 | servir | — | v. | to serve | S3 Eating & Food | Unverified (judgment) | PCIC | Cognate | Yes | No |
| 159 | traer | — | v. | to bring | S3 Eating & Food | 1,000–2,000 (Sub10K \#1631) | PCIC; Waystage; Frequency | No | Partly | No |
| 160 | rico / rica | — | adj. | delicious (food); rich | S3 Eating & Food | 1,000–2,000 (Sub10K \#1197) | PCIC; Frequency | Partial cognate | No | No |
| 161 | dulce | — | adj. | sweet | S3 Eating & Food | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 162 | hacer compra | hacer la compra | phrase | to go grocery shopping | S3 Eating & Food | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 163 | para llevar | — | phrase | to go, takeout | S3 Eating & Food | Unverified (judgment) | Waystage; Judgment | No | Partly | No |
| 164 | la camisa | — | n.f. | shirt | S4 Shopping & Clothes | 2,000–3,000 (Davies \#2443) | PCIC; Waystage; Frequency | No | Yes | No |
| 165 | la camiseta | la camiseta / playera | n.f. | T-shirt | S4 Shopping & Clothes | Unverified (judgment) | PCIC; DELE A2 | No | Yes | Yes |
| 166 | la blusa | — | n.f. | blouse | S4 Shopping & Clothes | Beyond (Davies \#5254) | PCIC | Cognate | Yes | No |
| 167 | los pantalones | — | n.m.pl. | pants, trousers | S4 Shopping & Clothes | 2,000–3,000 (Davies \#2489) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 168 | los mahones | los vaqueros / jeans | n.m.pl. | jeans | S4 Shopping & Clothes | Unverified (judgment) | Judgment (PR) | No | Yes | No |
| 169 | la falda | — | n.f. | skirt | S4 Shopping & Clothes | Beyond (Davies \#3143) | PCIC; Waystage | No | Yes | No |
| 170 | el traje | el vestido / traje | n.m. | dress (PR); suit | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 171 | el abrigo | — | n.m. | coat | S4 Shopping & Clothes | 2,000–3,000 (Davies \#2996) | PCIC; Waystage | No | Yes | No |
| 172 | los tenis | las zapatillas deportivas | n.m.pl. | sneakers | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Judgment (PR) | Cognate (loan) | Yes | No |
| 173 | las chancletas | las chanclas / sandalias | n.f.pl. | flip-flops, sandals | S4 Shopping & Clothes | Unverified (judgment) | Judgment (PR) | No | Yes | No |
| 174 | las medias | los calcetines | n.f.pl. | socks | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | No |
| 175 | la gorra | — | n.f. | cap | S4 Shopping & Clothes | Unverified (judgment) | PCIC; DELE A2 | No | Yes | No |
| 176 | el cinturón | — | n.m. | belt | S4 Shopping & Clothes | Beyond (Sub10K \#3086) | PCIC | No | Yes | No |
| 177 | la cartera | el bolso | n.f. | purse, handbag; wallet | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 178 | los espejuelos | las gafas / lentes | n.m.pl. | eyeglasses | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | No |
| 179 | las pantallas | los pendientes / aretes | n.f.pl. | earrings | S4 Shopping & Clothes | Unverified (judgment) | Judgment (PR) | Homonym (*screen*) | Yes | No |
| 180 | la sortija | el anillo | n.f. | ring | S4 Shopping & Clothes | Unverified (judgment) | Judgment (PR) | No | Yes | Yes |
| 181 | el reloj | — | n.m. | watch, clock | S4 Shopping & Clothes | 1,000–2,000 (Sub10K \#1471) | PCIC; Waystage; Frequency | No | Yes | No |
| 182 | el centro comercial | — | n.m. | shopping mall | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | Yes |
| 183 | la librería | — | n.f. | bookstore | S4 Shopping & Clothes | Beyond (Sub10K \#9214) | PCIC; Waystage | False friend (*library*) | Yes | No |
| 184 | la talla | la talla / el size | n.f. | clothing size | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage | No | No | Yes |
| 185 | el precio | — | n.m. | price | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Partly | No |
| 186 | el recibo | — | n.m. | receipt | S4 Shopping & Clothes | Unverified (judgment) | Waystage; DELE A2 | Cognate | Yes | No |
| 187 | el especial | la oferta / rebaja | n.m. | sale, store special | S4 Shopping & Clothes | Unverified (judgment) | Judgment (PR) | Cognate | Partly | Yes |
| 188 | la bolsa | — | n.f. | shopping bag | S4 Shopping & Clothes | 1,000–2,000 (Sub10K \#1142) | PCIC; Waystage; Frequency | No | Yes | No |
| 189 | el regalo | — | n.m. | gift, present | S4 Shopping & Clothes | Beyond (Sub10K \#3118) | PCIC; Waystage | No | Yes | No |
| 190 | el bolsillo | — | n.m. | pocket | S4 Shopping & Clothes | 2,000–3,000 (Sub10K \#2551) | PCIC; Frequency | No | Yes | No |
| 191 | el par | — | n.m. | pair (of shoes/socks) | S4 Shopping & Clothes | 500–1,000 (Sub10K \#547) | PCIC; Waystage; Frequency | Cognate | Partly | No |
| 192 | probarse | — | v.prnl. | to try on | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 193 | ponerse | — | v.prnl. | to put on (clothes) | S4 Shopping & Clothes | Beyond (Sub10K \#3075) | PCIC; Waystage | No | Yes | No |
| 194 | quitarse | — | v.prnl. | to take off (clothes) | S4 Shopping & Clothes | 2,000–3,000 (Sub10K \#2111) | PCIC; Waystage; Frequency | False friend (*quit*) | Yes | No |
| 195 | llevar | — | v. | to wear; to carry | S4 Shopping & Clothes | Top 500 (OpenSub \#38) | PCIC; Frequency | No | Partly | No |
| 196 | costar | — | v. | to cost | S4 Shopping & Clothes | 1,000–2,000 (OpenSub \#1832) | PCIC; Waystage; Frequency | Cognate | No | No |
| 197 | cambiar | — | v. | to exchange, change | S4 Shopping & Clothes | 2,000–3,000 (Sub10K \#2419) | PCIC; Waystage; Frequency | No | Partly | No |
| 198 | devolver | — | v. | to return (an item) | S4 Shopping & Clothes | Beyond (Sub10K \#4002) | PCIC; Waystage | No | Partly | No |
| 199 | escoger | elegir / escoger | v. | to choose, pick | S4 Shopping & Clothes | Beyond (Sub10K \#3974) | PCIC; Waystage | No | Partly | No |
| 200 | gastar | — | v. | to spend (money) | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 201 | barato / barata | — | adj. | cheap, inexpensive | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | No | No |
| 202 | caro / cara | — | adj. | expensive | S4 Shopping & Clothes | Beyond (Sub10K \#3079) | PCIC; Waystage; DELE A2 | No | No | No |
| 203 | cómodo / cómoda | — | adj. | comfortable | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 204 | apretado / apretada | — | adj. | tight (clothing) | S4 Shopping & Clothes | Unverified (judgment) | Judgment | No | Partly | No |
| 205 | largo / larga | — | adj. | long | S4 Shopping & Clothes | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | False friend (*large*) | Partly | No |
| 206 | corto / corta | — | adj. | short (length) | S4 Shopping & Clothes | 2,000–3,000 (Sub10K \#2038) | PCIC; Waystage; Frequency | No | Partly | No |
| 207 | estar en especial | estar en oferta | phrase | to be on sale | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Judgment (PR) | Partial cognate | Partly | Yes |
| 208 | quedar bien / mal | — | phrase | to fit well / poorly | S4 Shopping & Clothes | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 209 | solo estoy mirando | — | phrase | I'm just looking | S4 Shopping & Clothes | Unverified (judgment) | Waystage; Judgment | No | No | No |
| 210 | el tapón | el atasco / embotellamiento | n.m. | traffic jam | S5 Getting Around | Unverified (judgment) | Judgment (PR) | No | Yes | No |
| 211 | la luz del semáforo | el semáforo | n.f. | traffic light | S5 Getting Around | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 212 | la carretera | — | n.f. | highway, main road | S5 Getting Around | 2,000–3,000 (Sub10K \#2043) | PCIC; Waystage; Frequency | No | Yes | No |
| 213 | la esquina | — | n.f. | street corner | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 214 | la cuadra | la manzana / cuadra | n.f. | city block | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | No | Yes | Yes |
| 215 | el puente | — | n.m. | bridge | S5 Getting Around | 1,000–2,000 (Sub10K \#1213) | PCIC; Frequency | No | Yes | No |
| 216 | el parqueo | el aparcamiento / estacionamiento | n.m. | parking lot, parking space | S5 Getting Around | Unverified (judgment) | PCIC; Judgment (PR) | Cognate (loan) | Yes | No |
| 217 | la gasolina | — | n.f. | gasoline, gas | S5 Getting Around | 2,000–3,000 (Sub10K \#2554) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 218 | la goma | la rueda / llanta / neumático | n.f. | car tire | S5 Getting Around | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | No |
| 219 | la licencia | el carné de conducir | n.f. | driver's license | S5 Getting Around | Unverified (judgment) | Waystage; Judgment (PR) | Cognate | Yes | No |
| 220 | la parada | — | n.f. | bus stop | S5 Getting Around | 2,000–3,000 (Sub10K \#2383) | PCIC; Waystage; Frequency | No | Yes | No |
| 221 | la estación | — | n.f. | station (train/bus/gas) | S5 Getting Around | 1,000–2,000 (Sub10K \#1100) | PCIC; Waystage; DELE A2; Frequency | Cognate | Yes | No |
| 222 | el tren | — | n.m. | train | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Yes | No |
| 223 | el avión | — | n.m. | airplane | S5 Getting Around | 500–1,000 (Sub10K \#664) | PCIC; Waystage; DELE A2; Frequency | No | Yes | No |
| 224 | el aeropuerto | — | n.m. | airport | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Yes | No |
| 225 | el barco | — | n.m. | boat, ship | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 226 | la bicicleta | — | n.f. | bicycle | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 227 | el taxi | — | n.m. | taxi, cab | S5 Getting Around | 1,000–2,000 (Sub10K \#1144) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 228 | el boleto | el billete | n.m. | ticket (travel/event) | S5 Getting Around | Beyond (Sub10K \#4270) | PCIC (LatAm); Waystage | No | Yes | No |
| 229 | el pasaporte | — | n.m. | passport | S5 Getting Around | Beyond (Sub10K \#3002) | PCIC; Waystage | Cognate | Yes | No |
| 230 | la maleta | — | n.f. | suitcase | S5 Getting Around | Beyond (Sub10K \#3083) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 231 | el mapa | — | n.m. | map | S5 Getting Around | 1,000–2,000 (Sub10K \#1474) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 232 | el viaje | — | n.m. | trip, journey | S5 Getting Around | 500–1,000 (Sub10K \#657) | PCIC; Waystage; Frequency | Partial cognate | Partly | No |
| 233 | el hotel | — | n.m. | hotel | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 234 | guiar | conducir / manejar | v. | to drive | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; Judgment (PR) | Partial cognate | Yes | No |
| 235 | parquear | aparcar / estacionar | v. | to park | S5 Getting Around | Unverified (judgment) | PCIC; Judgment (PR) | Cognate (loan) | Yes | No |
| 236 | doblar | girar / doblar | v. | to turn (left/right) | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; Judgment (PR) | No | Yes | Yes |
| 237 | cruzar | — | v. | to cross (a street) | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | Partial cognate | Yes | No |
| 238 | seguir | — | v. | to continue, go straight | S5 Getting Around | Top 500 (Sub10K \#371) | PCIC; Waystage; Frequency | No | Partly | No |
| 239 | bajar | — | v. | to go down, get off (bus) | S5 Getting Around | 500–1,000 (Davies \#569) | PCIC; Waystage; Frequency | No | Yes | No |
| 240 | subir | — | v. | to go up, get on (bus) | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 241 | parar | — | v. | to stop | S5 Getting Around | 1,000–2,000 (Sub10K \#1123) | PCIC; Waystage; Frequency | No | Yes | No |
| 242 | viajar | — | v. | to travel | S5 Getting Around | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 243 | volar | — | v. | to fly | S5 Getting Around | 1,000–2,000 (Sub10K \#1131) | PCIC; Frequency | No | Yes | No |
| 244 | reservar | — | v. | to book, reserve | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | No | No |
| 245 | regresar | volver / regresar | v. | to return, go back | S5 Getting Around | 1,000–2,000 (Sub10K \#1215) | PCIC; Frequency | No | Partly | No |
| 246 | volver | — | v. | to come back, return | S5 Getting Around | Top 500 (Sub10K \#349) | PCIC; Waystage; Frequency | No | Partly | No |
| 247 | perderse | — | v.prnl. | to get lost | S5 Getting Around | 500–1,000 (Sub10K \#608) | PCIC; Waystage; Frequency | No | Partly | No |
| 248 | la izquierda | — | n.f. | left (side) | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 249 | la derecha | — | n.f. | right (side) | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 250 | derecho | todo recto / derecho | adv. | straight ahead | S5 Getting Around | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 251 | enfrente | — | adv. | across from, opposite | S5 Getting Around | 2,000–3,000 (Sub10K \#2203) | PCIC; Waystage; Frequency | No | Yes | No |
| 252 | detrás | — | adv. | behind | S5 Getting Around | 500–1,000 (Sub10K \#639) | PCIC; Waystage; Frequency | No | Yes | No |
| 253 | adelante | — | adv. | ahead, forward | S5 Getting Around | Top 500 (Sub10K \#359) | PCIC; Frequency | No | Yes | No |
| 254 | atrás | — | adv. | back, behind | S5 Getting Around | Top 500 (Sub10K \#396) | PCIC; Frequency | No | Yes | No |
| 255 | la salida | — | n.f. | exit, departure | S5 Getting Around | 1,000–2,000 (Sub10K \#1055) | PCIC; Waystage; Frequency | No | Yes | No |
| 256 | la entrada | — | n.f. | entrance, ticket | S5 Getting Around | 1,000–2,000 (Sub10K \#1172) | PCIC; Waystage; Frequency | Partial cognate | Yes | No |
| 257 | coger pon | pedir un aventón | phrase | to catch a ride | S5 Getting Around | Unverified (judgment) | Judgment (PR) | No | Partly | No |
| 258 | dar pon | llevar en coche / dar aventón | phrase | to give someone a ride | S5 Getting Around | Unverified (judgment) | Judgment (PR) | No | Partly | No |
| 259 | echar gasolina | repostar / poner gasolina | phrase | to fill up with gas | S5 Getting Around | Unverified (judgment) | Judgment (PR) | Partial cognate | Yes | No |
| 260 | coger la guagua | tomar el autobús | phrase | to catch the bus | S5 Getting Around | Unverified (judgment) | Waystage; Judgment (PR) | No | Yes | No |
| 261 | hacer la maleta | — | phrase | to pack a suitcase | S5 Getting Around | Unverified (judgment) | PCIC | No | Yes | No |
| 262 | el banco | — | n.m. | bank | S6 Services & Errands | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 263 | el cajero automático | el cajero automático (PR: ATH) | n.m. | ATM | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | Yes |
| 264 | la tarjeta | — | n.f. | bank, debit, or credit card | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 265 | el efectivo | — | n.m. | cash | S6 Services & Errands | 2,000–3,000 (Sub10K \#2097) | PCIC; Waystage; Frequency | False friend (*effective*) | Yes | No |
| 266 | el menudo | el cambio / suelto | n.m. | loose change, coins | S6 Services & Errands | Unverified (judgment) | Judgment (PR) | No | Yes | Yes |
| 267 | la moneda | — | n.f. | coin, currency | S6 Services & Errands | Beyond (Sub10K \#4312) | PCIC; Waystage | No | Yes | No |
| 268 | el dólar | — | n.m. | dollar | S6 Services & Errands | Top 500 (Sub10K \#498) | PCIC; Frequency | Cognate | Yes | No |
| 269 | el cambio | — | n.m. | change (money); exchange | S6 Services & Errands | 500–1,000 (Sub10K \#588) | PCIC; Waystage; Frequency | No | Partly | No |
| 270 | el correo | — | n.m. | post office, mail | S6 Services & Errands | 2,000–3,000 (Sub10K \#2407) | PCIC; Waystage; Frequency | No | Yes | No |
| 271 | el correo electrónico | — | n.m. | email | S6 Services & Errands | Unverified (judgment) | PCIC; DELE A2 | Partial cognate | Partly | No |
| 272 | el paquete | — | n.m. | package, parcel | S6 Services & Errands | 2,000–3,000 (Sub10K \#2410) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 273 | la carta | — | n.f. | letter | S6 Services & Errands | 1,000–2,000 (Sub10K \#1189) | PCIC; Waystage; Frequency | False friend (*card*) | Yes | No |
| 274 | la dirección | — | n.f. | address | S6 Services & Errands | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | False friend (*direction*) | No | No |
| 275 | el código postal | — | n.m. | zip code, postal code | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | Cognate | No | No |
| 276 | el celular | el móvil | n.m. | cell phone | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage; Judgment | Cognate | Yes | No |
| 277 | el mensaje | — | n.m. | message | S6 Services & Errands | Top 1,000 (Davies/Spk) | PCIC; Waystage; DELE A2; Frequency | Cognate | Partly | No |
| 278 | el internet | — | n.m. | internet | S6 Services & Errands | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | Partly | No |
| 279 | el formulario | — | n.m. | form (paperwork) | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 280 | la firma | — | n.f. | signature | S6 Services & Errands | 2,000–3,000 (Sub10K \#2172) | PCIC; Waystage; Frequency | False friend (*firm*) | Yes | No |
| 281 | la copia | — | n.f. | copy | S6 Services & Errands | 2,000–3,000 (Sub10K \#2411) | PCIC; Frequency | Cognate | Partly | No |
| 282 | la factura | — | n.f. | utility bill, invoice | S6 Services & Errands | Unverified (judgment) | PCIC | No | Yes | No |
| 283 | la policía | — | n.f. | police | S6 Services & Errands | Top 500 (Sub10K \#258) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 284 | el bombero / la bombera | — | n.m./f. | firefighter | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | False friend (*bomber*) | Yes | No |
| 285 | la biblioteca | — | n.f. | library | S6 Services & Errands | 2,000–3,000 (Sub10K \#2398) | PCIC; Waystage; Frequency | No | Yes | No |
| 286 | sacar | — | v. | to withdraw (money), take out | S6 Services & Errands | 1,000–2,000 (Sub10K \#1042) | PCIC; Frequency | No | Partly | No |
| 287 | depositar | — | v. | to deposit | S6 Services & Errands | Unverified (judgment) | Waystage; Judgment | Cognate | Partly | No |
| 288 | ahorrar | — | v. | to save (money) | S6 Services & Errands | Unverified (judgment) | Waystage; Judgment | No | No | No |
| 289 | prestar | — | v. | to lend | S6 Services & Errands | Beyond (Sub10K \#4370) | PCIC; Waystage | No | Partly | No |
| 290 | enviar | — | v. | to send | S6 Services & Errands | 2,000–3,000 (Sub10K \#2500) | PCIC; Waystage; Frequency | No | Partly | No |
| 291 | mandar | — | v. | to send (everyday spoken) | S6 Services & Errands | Beyond (Sub10K \#3106) | PCIC; Judgment | No | Partly | No |
| 292 | recibir | — | v. | to receive | S6 Services & Errands | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | Cognate | Partly | No |
| 293 | firmar | — | v. | to sign | S6 Services & Errands | 2,000–3,000 (Sub10K \#2945) | PCIC; Waystage; Frequency | No | Yes | No |
| 294 | llenar | — | v. | to fill out (a form), fill | S6 Services & Errands | Unverified (judgment) | Waystage; Judgment | No | Partly | No |
| 295 | textear | mandar un mensaje de texto | v. | to text | S6 Services & Errands | Unverified (judgment) | Judgment (PR) | Cognate (loan) | Yes | No |
| 296 | chequear | revisar / comprobar | v. | to check | S6 Services & Errands | Unverified (judgment) | Judgment (PR) | Cognate (loan) | Partly | No |
| 297 | funcionar | — | v. | to work, function (machine) | S6 Services & Errands | Beyond (Sub10K \#3150) | PCIC; Waystage | Cognate | No | No |
| 298 | abierto / abierta | — | adj. | open | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 299 | cerrado / cerrada | — | adj. | closed | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 300 | gratis | — | adj./adv. | free (no cost) | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | No | No |
| 301 | urgente | — | adj. | urgent | S6 Services & Errands | 2,000–3,000 (Sub10K \#2820) | PCIC; Frequency | Cognate | No | No |
| 302 | hacer fila | hacer cola | phrase | to stand in line | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage; Judgment (PR) | No | Yes | Yes |
| 303 | hacer diligencias | hacer recados / gestiones | phrase | to run errands | S6 Services & Errands | Unverified (judgment) | Judgment (PR) | False friend (*diligence*) | No | Yes |
| 304 | pagar con tarjeta | — | phrase | to pay by card | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 305 | pagar en efectivo | — | phrase | to pay in cash | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 306 | sacar dinero | — | phrase | to withdraw cash | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 307 | dejar un mensaje | — | phrase | to leave a message | S6 Services & Errands | Unverified (judgment) | PCIC; Waystage | Partial cognate | No | No |
| 308 | el vecino / la vecina | — | n.m./f. | neighbor | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Partly | No |
| 309 | el pana / la pana | el amigo cercano / colega | n.m./f. | close friend, buddy | S7 Friends & Free Time | Unverified (judgment) | Judgment (PR) | No | Partly | Yes |
| 310 | el corillo | el grupo de amigos | n.m. | group of friends, crew | S7 Friends & Free Time | Unverified (judgment) | Judgment (PR) | No | Partly | Yes |
| 311 | la fiesta | — | n.f. | party | S7 Friends & Free Time | Top 500 (Sub10K \#486) | PCIC; Waystage; Frequency | Cognate (loan) | Yes | No |
| 312 | el cumpleaños | — | n.m. | birthday | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 313 | la playa | — | n.f. | beach | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 314 | el mar | — | n.m. | sea, ocean | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1030) | PCIC; Waystage; Frequency | No | Yes | No |
| 315 | la piscina | — | n.f. | swimming pool | S7 Friends & Free Time | 2,000–3,000 (Sub10K \#2409) | PCIC; Waystage; Frequency | No | Yes | No |
| 316 | el parque | — | n.m. | park | S7 Friends & Free Time | 1,000–2,000 (Davies \#1354) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 317 | la montaña | — | n.f. | mountain | S7 Friends & Free Time | 2,000–3,000 (Sub10K \#2020) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 318 | el río | — | n.m. | river | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1071) | PCIC; Waystage; Frequency | No | Yes | No |
| 319 | el cine | — | n.m. | movie theater | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | Partial cognate | Yes | No |
| 320 | la película | — | n.f. | movie, film | S7 Friends & Free Time | 500–1,000 (Davies \#543) | PCIC; Waystage; Frequency | No | Yes | No |
| 321 | la música | — | n.f. | music | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | Cognate | Partly | No |
| 322 | la canción | — | n.f. | song | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1120) | PCIC; Frequency | No | Partly | No |
| 323 | el concierto | — | n.m. | concert | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 324 | el deporte | — | n.m. | sport | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | Partial cognate | Yes | No |
| 325 | el juego | el partido / juego | n.m. | game, match | S7 Friends & Free Time | Top 500 (Sub10K \#422) | PCIC; Waystage; Frequency | No | Yes | Yes |
| 326 | la pelota | la pelota / el béisbol | n.f. | ball; baseball (PR) | S7 Friends & Free Time | Unverified (judgment) | PCIC; Judgment (PR) | No | Yes | Yes |
| 327 | el bar | — | n.m. | bar | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1067) | PCIC; Frequency | Cognate | Yes | No |
| 328 | invitar | — | v. | to invite; to treat | S7 Friends & Free Time | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | Cognate | Partly | No |
| 329 | janguear | salir / pasar el rato | v. | to hang out | S7 Friends & Free Time | Unverified (judgment) | Judgment (PR) | Cognate (loan) | Partly | No |
| 330 | disfrutar | — | v. | to enjoy | S7 Friends & Free Time | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | No | Partly | No |
| 331 | bailar | — | v. | to dance | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1114) | PCIC; Waystage; Frequency | No | Yes | No |
| 332 | cantar | — | v. | to sing | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1990) | PCIC; Waystage; Frequency | No | Yes | No |
| 333 | nadar | — | v. | to swim | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 334 | correr | — | v. | to run | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1549) | PCIC; DELE A2; Frequency | No | Yes | No |
| 335 | jugar | — | v. | to play (sport/game) | S7 Friends & Free Time | 500–1,000 (Sub10K \#542) | PCIC; Waystage; Frequency | No | Yes | No |
| 336 | descansar | — | v. | to rest | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 337 | celebrar | — | v. | to celebrate | S7 Friends & Free Time | Beyond (Sub10K \#3135) | PCIC; Waystage | Cognate | Partly | No |
| 338 | reírse | — | v.prnl. | to laugh | S7 Friends & Free Time | Unverified (judgment) | PCIC | No | Yes | No |
| 339 | contar | — | v. | to tell (a story); to count | S7 Friends & Free Time | Top 500 (Davies \#155) | PCIC; Frequency | Partial cognate | No | No |
| 340 | acompañar | — | v. | to go with, accompany | S7 Friends & Free Time | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | Partly | No |
| 341 | encantar | — | v. | to love (things/activities) | S7 Friends & Free Time | Unverified (judgment) | PCIC; DELE A2 | No | No | No |
| 342 | chévere | genial / estupendo | adj. | cool, great, nice | S7 Friends & Free Time | Unverified (judgment) | Judgment (PR) | No | No | No |
| 343 | divertido / divertida | — | adj. | fun, funny | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 344 | aburrido / aburrida | — | adj. | bored, boring | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 345 | genial | — | adj. | great, awesome | S7 Friends & Free Time | Top 500 (Sub10K \#416) | PCIC; Frequency | False friend (*genial*) | No | No |
| 346 | libre | — | adj. | free (available) | S7 Friends & Free Time | 500–1,000 (Sub10K \#634) | PCIC; Waystage; Frequency | No | No | No |
| 347 | ocupado / ocupada | — | adj. | busy | S7 Friends & Free Time | 1,000–2,000 (Sub10K \#1145) | PCIC; Waystage; Frequency | Partial cognate | No | No |
| 348 | juntos / juntas | — | adj. | together | S7 Friends & Free Time | Top 500 (Sub10K \#365) | PCIC; Waystage; Frequency | No | Partly | No |
| 349 | favorito / favorita | — | adj. | favorite | S7 Friends & Free Time | 2,000–3,000 (Sub10K \#2915) | PCIC; Frequency | Cognate | No | No |
| 350 | tener ganas de | — | phrase | to feel like (doing) | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 351 | pasarla bien | pasarlo bien | phrase | to have a good time | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | No | Yes |
| 352 | cogerlo suave | tomárselo con calma | phrase | to take it easy | S7 Friends & Free Time | Unverified (judgment) | Judgment (PR) | No | No | Yes |
| 353 | ponerse de acuerdo | — | phrase | to agree on a plan | S7 Friends & Free Time | Unverified (judgment) | PCIC; DELE A2 | No | No | No |
| 354 | a menudo | — | phrase | often | S7 Friends & Free Time | Unverified (judgment) | PCIC | No | No | No |
| 355 | ¿qué tal? | — | phrase | how's it going? | S7 Friends & Free Time | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 356 | el cuerpo | — | n.m. | body | S8 Health & Care | Top 500 (Sub10K \#444) | PCIC; Waystage; Frequency | No | Yes | No |
| 357 | la cabeza | — | n.f. | head | S8 Health & Care | Top 500 (Sub10K \#263) | PCIC; Waystage; Frequency | No | Yes | No |
| 358 | la cara | — | n.f. | face | S8 Health & Care | Top 500 (Sub10K \#414) | PCIC; Frequency | No | Yes | No |
| 359 | el ojo | — | n.m. | eye | S8 Health & Care | Top 500 (Sub10K \#389) | PCIC; Waystage; Frequency | No | Yes | No |
| 360 | la nariz | — | n.f. | nose | S8 Health & Care | 1,000–2,000 (Sub10K \#1483) | PCIC; Frequency | No | Yes | No |
| 361 | la boca | — | n.f. | mouth | S8 Health & Care | 500–1,000 (Sub10K \#689) | PCIC; Frequency | No | Yes | No |
| 362 | el diente | — | n.m. | tooth | S8 Health & Care | 1,000–2,000 (Sub10K \#1581) | PCIC; Waystage; Frequency | Partial cognate | Yes | No |
| 363 | la garganta | — | n.f. | throat | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 364 | la espalda | — | n.f. | back (body) | S8 Health & Care | 1,000–2,000 (Sub10K \#1186) | PCIC; Waystage; Frequency | No | Yes | No |
| 365 | el estómago | — | n.m. | stomach | S8 Health & Care | 2,000–3,000 (Sub10K \#2057) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 366 | el brazo | — | n.m. | arm | S8 Health & Care | 1,000–2,000 (Sub10K \#1085) | PCIC; Waystage; Frequency | No | Yes | No |
| 367 | la pierna | — | n.f. | leg | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 368 | el pie | — | n.m. | foot | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | False friend (*pie*) | Yes | No |
| 369 | la salud | — | n.f. | health | S8 Health & Care | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | No | No | No |
| 370 | el dolor | — | n.m. | pain, ache | S8 Health & Care | 500–1,000 (Sub10K \#690) | PCIC; Waystage; DELE A2; Frequency | No | Partly | No |
| 371 | la fiebre | — | n.f. | fever | S8 Health & Care | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Partly | No |
| 372 | la tos | — | n.f. | cough | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 373 | el catarro | el resfriado / constipado | n.m. | head cold | S8 Health & Care | Unverified (judgment) | PCIC; DELE A2; Judgment (PR) | No | Partly | Yes |
| 374 | la alergia | — | n.f. | allergy | S8 Health & Care | Unverified (judgment) | PCIC | Cognate | No | No |
| 375 | la herida | — | n.f. | wound, cut, injury | S8 Health & Care | 1,000–2,000 (Sub10K \#1634) | PCIC; Waystage; Frequency | No | Yes | No |
| 376 | la enfermedad | — | n.f. | illness, disease | S8 Health & Care | Top 1,000 (Davies/Spk) | PCIC; Frequency | No | No | No |
| 377 | la farmacia | — | n.f. | pharmacy | S8 Health & Care | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Yes | No |
| 378 | la receta | — | n.f. | prescription (also cooking recipe) | S8 Health & Care | Beyond (Sub10K \#4971) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 379 | la medicina | el medicamento / medicina | n.f. | medicine | S8 Health & Care | Unverified (judgment) | PCIC; Waystage; DELE A2 | Cognate | Yes | No |
| 380 | la pastilla | — | n.f. | pill, tablet | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 381 | la cita | — | n.f. | appointment (also date) | S8 Health & Care | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | No | No |
| 382 | el plan médico | el seguro médico | n.m. | health insurance | S8 Health & Care | Unverified (judgment) | Judgment (PR) | Partial cognate | No | No |
| 383 | la sala de emergencia | urgencias | n.f. | emergency room | S8 Health & Care | Unverified (judgment) | PCIC; Waystage; Judgment (PR) | Partial cognate | Yes | No |
| 384 | la ambulancia | — | n.f. | ambulance | S8 Health & Care | 2,000–3,000 (Sub10K \#2191) | PCIC; Frequency | Cognate | Yes | No |
| 385 | el enfermero / la enfermera | — | n.m./f. | nurse | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 386 | doler | — | v. | to hurt, ache | S8 Health & Care | 1,000–2,000 (Sub10K \#1062) | PCIC; Waystage; Frequency | No | Partly | No |
| 387 | sentirse | — | v.prnl. | to feel (physically/emotionally) | S8 Health & Care | Top 500 (Sub10K \#109) | PCIC; Waystage; Frequency | No | No | No |
| 388 | respirar | — | v. | to breathe | S8 Health & Care | 1,000–2,000 (Sub10K \#1989) | PCIC; Frequency | Partial cognate | Partly | No |
| 389 | caerse | — | v.prnl. | to fall down | S8 Health & Care | 1,000–2,000 (Sub10K \#1964) | PCIC; Frequency | No | Yes | No |
| 390 | romperse | — | v.prnl. | to break (bone/object) | S8 Health & Care | 2,000–3,000 (Sub10K \#2198) | PCIC; Frequency | No | Yes | No |
| 391 | cuidar | — | v. | to take care of | S8 Health & Care | 2,000–3,000 (Sub10K \#2466) | PCIC; Frequency | No | Partly | No |
| 392 | mejorar | — | v. | to get better, improve | S8 Health & Care | Top 1,000 (Davies/Spk) | PCIC; Frequency | No | No | No |
| 393 | evitar | — | v. | to avoid | S8 Health & Care | 1,000–2,000 (Sub10K \#1548) | PCIC; Frequency | No | No | No |
| 394 | enfermo / enferma | — | adj. | sick, ill | S8 Health & Care | 500–1,000 (Davies \#698) | PCIC; Waystage; Frequency | No | Partly | No |
| 395 | sano / sana | — | adj. | healthy | S8 Health & Care | Beyond (Sub10K \#4009) | PCIC; Waystage | False friend (*sane*) | No | No |
| 396 | débil | — | adj. | weak | S8 Health & Care | 1,000–2,000 (Sub10K \#1635) | PCIC; Frequency | No | Partly | No |
| 397 | fuerte | — | adj. | strong, severe (pain) | S8 Health & Care | Top 500 (Sub10K \#446) | PCIC; Waystage; Frequency | No | Partly | No |
| 398 | mareado / mareada | — | adj. | dizzy | S8 Health & Care | Unverified (judgment) | Waystage; Judgment | No | Partly | No |
| 399 | el ejercicio | — | n.m. | exercise | S8 Health & Care | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 400 | sacar cita | pedir cita | phrase | to make an appointment | S8 Health & Care | Unverified (judgment) | PCIC; Waystage; Judgment (PR) | No | No | Yes |
| 401 | tener fiebre | — | phrase | to have a fever | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | Partial cognate | Partly | No |
| 402 | doler la cabeza | — | phrase | to have a headache | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 403 | ponerse enfermo | ponerse enfermo (PR: maluco) | phrase | to get sick | S8 Health & Care | Unverified (judgment) | PCIC | No | Partly | Yes |
| 404 | el pecho | — | n.m. | chest | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 405 | toser | — | v. | to cough | S8 Health & Care | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 406 | el jefe / la jefa | — | n.m./f. | boss | S9 Work & Money | Top 500 (Sub10K \#374) | PCIC; Waystage; Frequency | No | Partly | No |
| 407 | el compañero / la compañera | — | n.m./f. | coworker, colleague | S9 Work & Money | 1,000–2,000 (Sub10K \#1184) | PCIC; Waystage; Frequency | Partial cognate | Partly | No |
| 408 | el cliente / la clienta | — | n.m./f. | customer, client | S9 Work & Money | 1,000–2,000 (Sub10K \#1494) | PCIC; Frequency | Cognate | Partly | No |
| 409 | el gerente / la gerente | — | n.m./f. | manager | S9 Work & Money | Beyond (Sub10K \#4012) | PCIC; Judgment | No | Partly | No |
| 410 | el empleado / la empleada | — | n.m./f. | employee | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Cognate | Partly | No |
| 411 | la oficina | — | n.f. | office | S9 Work & Money | 500–1,000 (Sub10K \#632) | PCIC; Waystage; Frequency | Cognate | Yes | No |
| 412 | la empresa | — | n.f. | company, business | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | No | Partly | No |
| 413 | el negocio | — | n.m. | business, shop | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 414 | el empleo | — | n.m. | job, employment | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | No | No |
| 415 | la profesión | — | n.f. | profession, occupation | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Cognate | No | No |
| 416 | el resumé | el currículum | n.m. | résumé, CV | S9 Work & Money | Unverified (judgment) | PCIC; Judgment (PR) | Cognate (loan) | Yes | No |
| 417 | la entrevista | — | n.f. | job interview | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 418 | la reunión | — | n.f. | meeting | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | Partial cognate | Yes | No |
| 419 | el horario | — | n.m. | schedule, working hours | S9 Work & Money | 2,000–3,000 (Davies \#2095) | PCIC; Waystage; DELE A2; Frequency | No | Partly | No |
| 420 | el turno | — | n.m. | work shift; turn | S9 Work & Money | Unverified (judgment) | PCIC; Judgment | Cognate | No | No |
| 421 | el sueldo | el sueldo / salario | n.m. | salary, pay | S9 Work & Money | Beyond (Sub10K \#4263) | PCIC; Waystage | No | Partly | No |
| 422 | el contrato | — | n.m. | contract | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Cognate | Yes | No |
| 423 | la tarea | — | n.f. | task, assignment | S9 Work & Money | 2,000–3,000 (Sub10K \#2106) | PCIC; Frequency | No | No | No |
| 424 | el proyecto | — | n.m. | project | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | No | No |
| 425 | la experiencia | — | n.f. | work experience | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Cognate | No | No |
| 426 | las vacaciones | — | n.f.pl. | vacation, time off | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Cognate | Partly | No |
| 427 | empezar | — | v. | to start, begin | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | No | No | No |
| 428 | terminar | — | v. | to finish, end | S9 Work & Money | 1,000–2,000 (Sub10K \#1485) | PCIC; Waystage; Frequency | Partial cognate | No | No |
| 429 | ganar | — | v. | to earn (money); to win | S9 Work & Money | 1,000–2,000 (Sub10K \#1607) | PCIC; Waystage; Frequency | No | No | No |
| 430 | cobrar | — | v. | to get paid; to charge | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 431 | contratar | — | v. | to hire | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Cognate | No | No |
| 432 | solicitar | — | v. | to apply for, request | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | False friend (*solicit*) | No | No |
| 433 | bregar | encargarse de / lidiar con | v. | to handle, deal with, work on | S9 Work & Money | Unverified (judgment) | Judgment (PR) | No | No | Yes |
| 434 | resolver | — | v. | to solve, sort out | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | No | No |
| 435 | entregar | — | v. | to hand in, deliver | S9 Work & Money | Unverified (judgment) | PCIC; Judgment | No | Partly | No |
| 436 | atender | — | v. | to serve, assist (customers) | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | False friend (*attend*) | Partly | No |
| 437 | asistir | — | v. | to attend (a meeting) | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | False friend (*assist*) | No | No |
| 438 | explicar | — | v. | to explain | S9 Work & Money | Beyond (Sub10K \#3513) | PCIC; Waystage | Cognate | No | No |
| 439 | contestar | — | v. | to answer (phone/email) | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | False friend (*contest*) | Partly | No |
| 440 | aprender | — | v. | to learn | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | No | No | No |
| 441 | vender | — | v. | to sell | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 442 | responsable | — | adj. | responsible, reliable | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | No | No |
| 443 | trabajador / trabajadora | — | adj. | hardworking | S9 Work & Money | Unverified (judgment) | PCIC | No | No | No |
| 444 | puntual | — | adj. | punctual, on time | S9 Work & Money | Unverified (judgment) | PCIC | Cognate | No | No |
| 445 | disponible | — | adj. | available | S9 Work & Money | Top 1,000 (Davies/Spk) | PCIC; Frequency | False friend (*disposable*) | No | No |
| 446 | desempleado / desempleada | — | adj. | unemployed | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | Partial cognate | No | No |
| 447 | buscar trabajo | — | phrase | to look for a job | S9 Work & Money | Unverified (judgment) | PCIC; Waystage | No | No | No |
| 448 | pedir permiso | — | phrase | to ask for time off / permission | S9 Work & Money | Unverified (judgment) | PCIC; Judgment | Partial cognate | No | No |
| 449 | trabajar desde casa | teletrabajar / trabajar desde casa | phrase | to work from home | S9 Work & Money | Unverified (judgment) | PCIC; Judgment | No | Yes | No |
| 450 | tiempo completo | — | phrase | full-time | S9 Work & Money | Unverified (judgment) | Waystage; Judgment | Partial cognate | No | No |
| 451 | medio tiempo | media jornada / medio tiempo | phrase | part-time | S9 Work & Money | Unverified (judgment) | Waystage; Judgment | No | No | Yes |
| 452 | la pareja | — | n.f. | partner, couple | S10 Love & Family | 1,000–2,000 (Sub10K \#1477) | PCIC; Waystage; Frequency | No | Yes | No |
| 453 | el novio / la novia | — | n.m./f. | fiancé(e); groom / bride *(scoped — no dating)* | S10 Family & Marriage | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | Yes | No |
| 454 | el esposo / la esposa | el marido / mujer / esposo | n.m./f. | husband, wife | S10 Love & Family | Top 500 (Sub10K \#328) | PCIC; Waystage; Frequency | Partial cognate | Yes | No |
| 455 | la boda | — | n.f. | wedding | S10 Love & Family | Beyond (Sub10K \#4052) | PCIC; Waystage | False friend (*body*) | Yes | No |
| 456 | el matrimonio | — | n.m. | marriage | S10 Love & Family | Unverified (judgment) | PCIC; Waystage | Cognate | Partly | No |
| 457 | el aniversario | — | n.m. | anniversary | S10 Love & Family | Beyond (Sub10K \#4229) | PCIC; Judgment | Cognate | Partly | No |
| 458 | el bebé | — | n.m. | baby | S10 Love & Family | 500–1,000 (Sub10K \#556) | PCIC; Frequency | Cognate | Yes | No |
| 459 | el abuelo / la abuela | — | n.m./f. | grandfather, grandmother | S10 Love & Family | 1,000–2,000 (Sub10K \#1107) | PCIC; Waystage; Frequency | No | Yes | No |
| 460 | el nieto / la nieta | — | n.m./f. | grandson, granddaughter | S10 Love & Family | Unverified (judgment) | PCIC | No | Partly | No |
| 461 | el tío / la tía | — | n.m./f. | uncle, aunt | S10 Love & Family | Top 500 (Sub10K \#499) | PCIC; Waystage; Frequency | No | Partly | No |
| 462 | el primo / la prima | — | n.m./f. | cousin | S10 Love & Family | Unverified (judgment) | PCIC; Waystage | False friend (*prime*) | Partly | No |
| 463 | el sobrino / la sobrina | — | n.m./f. | nephew, niece | S10 Love & Family | Beyond (Sub10K \#3459) | PCIC | No | Partly | No |
| 464 | el suegro / la suegra | — | n.m./f. | father-in-law, mother-in-law | S10 Love & Family | Beyond (Sub10K \#9300) | PCIC; Judgment | No | Partly | No |
| 465 | el amor | — | n.m. | love | S10 Love & Family | Top 500 (Sub10K \#279) | PCIC; Frequency | No | Partly | No |
| 466 | la relación | — | n.f. | relationship | S10 Love & Family | Top 1,000 (Davies/Spk) | PCIC; Frequency | Cognate | No | No |
| 467 | el beso | — | n.m. | kiss | S10 Love & Family | 1,000–2,000 (Sub10K \#1480) | PCIC; Frequency | No | Yes | No |
| 468 | el cabello | el pelo / cabello | n.m. | hair | S10 Love & Family | 1,000–2,000 (Sub10K \#1595) | PCIC (LatAm); Frequency | No | Yes | No |
| 469 | conocer | — | v. | to meet; to know (a person) | S10 Love & Family | Top 500 (Sub10K \#431) | PCIC; Waystage; Frequency | No | Partly | No |
| 470 | presentar | — | v. | to introduce (someone) | S10 Love & Family | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | Partial cognate | Partly | No |
| 471 | enamorarse | — | v.prnl. | to fall in love | S10 Love & Family | Beyond (Sub10K \#3028) | PCIC; Judgment | No | Partly | No |
| 472 | casarse | — | v.prnl. | to get married | S10 Love & Family | Unverified (judgment) | PCIC; Waystage | No | Yes | No |
| 473 | divorciarse | — | v.prnl. | to get divorced | S10 Love & Family | Unverified (judgment) | PCIC; Waystage | Cognate | No | No |
| 474 | nacer | — | v. | to be born | S10 Love & Family | Beyond (Sub10K \#3109) | PCIC; Waystage | No | Partly | No |
| 475 | crecer | — | v. | to grow up | S10 Love & Family | Unverified (judgment) | PCIC; Waystage | No | Partly | No |
| 476 | morir | — | v. | to die | S10 Love & Family | Top 500 (Sub10K \#386) | PCIC; Frequency | No | No | No |
| 477 | extrañar | echar de menos / extrañar | v. | to miss (someone) | S10 Love & Family | Unverified (judgment) | PCIC; Judgment | False friend (*strange*) | No | No |
| 478 | preocuparse | — | v.prnl. | to worry | S10 Love & Family | 500–1,000 (Sub10K \#503) | PCIC; Frequency | Partial cognate | No | No |
| 479 | discutir | — | v. | to argue (also discuss) | S10 Love & Family | Unverified (judgment) | PCIC | Partial false friend (*argue*) | Partly | No |
| 480 | perdonar | — | v. | to forgive | S10 Love & Family | 1,000–2,000 (Sub10K \#1487) | PCIC; Frequency | Cognate | No | No |
| 481 | recordar | — | v. | to remember | S10 Love & Family | Top 1,000 (Davies/Spk) | PCIC; Waystage; Frequency | False friend (*record*) | No | No |
| 482 | olvidar | — | v. | to forget | S10 Love & Family | 1,000–2,000 (Sub10K \#1202) | PCIC; Waystage; Frequency | No | No | No |
| 483 | casado / casada | — | adj. | married | S10 Love & Family | 1,000–2,000 (Sub10K \#1532) | PCIC; Waystage; DELE A2; Frequency | No | Partly | No |
| 484 | soltero / soltera | — | adj. | single (unmarried) | S10 Love & Family | Unverified (judgment) | PCIC; Waystage; DELE A2 | No | No | No |
| 485 | embarazada | — | adj. | pregnant | S10 Love & Family | 1,000–2,000 (Sub10K \#1598) | PCIC; Frequency | False friend (*embarrassed*) | Yes | No |
| 486 | alto / alta | — | adj. | tall | S10 Love & Family | Top 500 (Sub10K \#462) | PCIC; DELE A2; Frequency | No | Yes | No |
| 487 | bajo / baja | — | adj. | short (height) | S10 Love & Family | Unverified (judgment) | PCIC; DELE A2 | No | Yes | No |
| 488 | delgado / delgada | delgado (PR: flaco) | adj. | thin, slim | S10 Love & Family | Unverified (judgment) | PCIC; DELE A2 | No | Yes | Yes |
| 489 | gordo / gorda | — | adj. | heavy, fat | S10 Love & Family | Beyond (Sub10K \#3029) | PCIC; DELE A2 | No | Yes | No |
| 490 | joven | — | adj. | young | S10 Love & Family | 500–1,000 (Sub10K \#548) | PCIC; DELE A2; Frequency | No | Yes | No |
| 491 | simpático / simpática | — | adj. | nice, likeable | S10 Love & Family | Unverified (judgment) | PCIC; Waystage | False friend (*sympathetic*) | No | No |
| 492 | alegre | — | adj. | cheerful, happy | S10 Love & Family | Unverified (judgment) | PCIC | No | Partly | No |
| 493 | tranquilo / tranquila | — | adj. | calm, easygoing | S10 Love & Family | Unverified (judgment) | PCIC | Cognate | No | No |
| 494 | serio / seria | — | adj. | serious | S10 Love & Family | Top 500 (Sub10K \#274) | PCIC; Frequency | Cognate | No | No |
| 495 | nervioso / nerviosa | — | adj. | nervous | S10 Love & Family | 1,000–2,000 (Sub10K \#1540) | PCIC; Frequency | Cognate | Partly | No |
| 496 | enojado / enojada | enfadado / enojado (PR: molesto) | adj. | angry, upset | S10 Love & Family | 2,000–3,000 (Sub10K \#2118) | PCIC; Frequency | No | Partly | Yes |
| 497 | llevarse bien / mal | — | phrase | to get along well / poorly | S10 Love & Family | Unverified (judgment) | PCIC; Judgment | No | No | No |
| 498 | ~~salir con alguien~~ | — | phrase | ~~to date someone~~ **[EXCLUDED — Salim no-dating rule]** | S10 Family & Marriage | Unverified (judgment) | Excluded | No | Partly | No |
| 499 | pedir perdón | — | phrase | to apologize | S10 Love & Family | Unverified (judgment) | PCIC (Funciones A2) | Partial cognate | No | No |
| 500 | tener miedo | — | phrase | to be afraid | S10 Love & Family | Unverified (judgment) | PCIC | No | Partly | No |

## Sources Used, Sources Unavailable, and Substitutes

### Sources That Could Not Be Opened (and Substitutes Used)

- **Attached files 02-all-40-scenes and Spanish A1-B2 Vocabulary Lists:** Not present in the workspace. Substituted an explicit PCIC A1 core baseline exclusion plus the 7 Puerto Rican A1 words cited in your query, and provided the 60-item **PCIC A1 Gap-Audit Checklist** above for quick diffing.
- **Direct cvc.cervantes.es PCIC A1–A2 inventory HTML pages (02\_gramatica\_inventario\_a1-a2.htm, 09\_nociones\_especificas\_inventario\_a1-a2.htm):** Returned server access errors. Substituted the official UNED + Instituto Cervantes lexical portal *Las palabras del español (A1–A2)* built directly on PCIC *Nociones específicas*, alongside PCIC index extracts and academic citations of PCIC A2 grammar, functions, and general notions.
- **SUBTLEX-ESP raw table (osf.io/xp6sz), CORPES XXI oral frequency downloads, hermitdave/FrequencyWords raw GitHub file, and the complete 5,000-entry Davies database:** Raw downloadable tables could not be fetched directly. Substituted Wiktionary's 27.4M-word *Spanish Subtitles Frequency List (Subtitles10K)*, verified Davies preview/thematic rank excerpts (including all 12 months, seasons, weather, food, and clothing), OpenSubtitles verified ranks, and verified Davies/Speakada Top-1,000 lemma entries. Every item outside these opened excerpts is explicitly labeled Unverified (judgment).
- **Waystage 1990 full appendix word list (Waystage\_CUP.pdf):** Full appendix pages were not extractable from the PDF. Substituted *Waystage 1990* preface and chapter specifications, the 14 *Waystage* thematic areas, *Breakthrough*/*Threshold* extracts, and CEFR Companion Volume (2020) A2/A2+ descriptors.
- **PRESEEA San Juan raw interview transcripts:** Not openly downloadable as a frequency list. Substituted *Tesoro lexicográfico del español de Puerto Rico* (*Tesoro.pr*), ASALE *Diccionario de americanismos* (*DAMER*), and Puerto Rican hospital, insurance, and news texts.

### Accessed Sources and What Was Taken From Each

| Source & Link | What Was Taken From It |
| --- | --- |
| **Instituto Cervantes / UNED —** ***Las palabras del español (Niveles A1–A2)*** (https://aprendevocabularioespanol.org/paginas\_contenidos/A1\_A2/indice.html) | Core PCIC A1–A2 lexical sets, verb-noun expressions, and Latin American regional variants (*rentar, mesero, ordenar, bañarse, cabello, espejuelos, boleto, emergencias, ponerse maluco*, and Puerto Rican taboo note on *araña*). |
| *Instituto Cervantes — Plan Curricular (PCIC) Índice* (https://cvc\[span\_11\](start\_span)\[span\_11\](end\_span)\[span\_13\](start\_span)\[span\_13\](end\_span)\[span\_15\](start\_span)\[span\_15\](end\_span).cervantes.es/ENSENANZA/biblioteca\_ele/plan\_curricular/indice.htm) | Complete 20-theme *Nociones específicas* taxonomy, *Gramática* A1–A2 structure, *Funciones* A1–A2 inventory, and *Nociones generales* categories. |
| **Instituto Cervantes —** ***Guía del examen DELE A2*** (https://honlapberles.hu/pages/gutenberg/contents/static/28/doc/guia\_examen\_dele\_a2\_0.pdf and 2020 revision summaries) | DELE A2 thematic spheres (personal, public, educational, professional), exam tasks, high-yield A2 grammar checklist, and Hispanic norm acceptance policy. |
| **Council of Europe —** ***Waystage 1990*** **&** ***CEFR Companion Volume (2020)*** (https://ealta.eu/documents/re\[span\_21\](start\_span)\[span\_21\](end\_span)sources/Waystage\_CUP.pdf; https://r\[span\_23\](start\_span)\[span\_23\](end\_span)m.coe.int/common-european-framework-of-reference-for-languages-learning-teaching/16809ea0d4) | The 14 *Waystage* thematic domains, \~1,000-word A2 curricular scale, and CEFR A2/A2+ descriptors for oral comprehension, transactions, and vocabulary control. |
| **Milton (2010); Milton & Alexiou (2009); Finlayson et al. (2024)** (https://eurosla.org/monographs/EM01/211-232Milton.pdf; https://eprints.whiterose.ac.uk/id/eprint/217354/17/finlayson-et-al-2024-creating-and-evaluating-corpus-informed-word-lists-for-adolescent-beginner-to-low-intermediate.pdf) | Reconciliation of word-family vs. lemma counts, X\_Lex A2/B1 scores across English, French, and Greek (clarifying the 2,400 figure), aural vs. orthographic prediction of speaking, and lexical storage of irregular inflections. |
| **Yilmaz & Kavanoz (2025); Latent-Trait Meaning-Recall Study (2024); Webb (2008)** (https://dialnet.unirioja.es/descarga/articulo/10259010.pdf; https://www.researchgate.net/publication/386547231\_How\_Many\_L2\_Word\_Meanings\_Can\_Learners\_Recall\_A\_Latent\_Trait\_Approach\_to\_Vocabulary\_Size\_Estimation) | Empirical productive-to-receptive ratios (47.3% at A2, 62% meaning-recall to meaning-recognition ratio, 77% strict scoring) grounding the 60%–70% speaking target. |
| **Wiktionary** ***Spanish Subtitles Frequency List (Subtitles10K)*** **& OpenSubtitles Verified Lists** (https://en.wiktionary.org/wiki/Wiktionary:Frequency\_lists/Spanish/Subtitles10K; https://www.linguafolks.com/articles/most-common-words/es; https://learnwithspark.io/learn/how-many-words-do-you-need-to-speak-spanish) | Spoken subtitle frequency ranks (27.4M words) for A2 nouns, verbs, adjectives, Part 4 standalone past/imperfect verb forms, Part 6 small words, and form-to-lemma ratio illustration. |
| **Mark Davies —** ***A Frequency Dictionary of Spanish*** **(1st & 2nd ed. excerpts)** (https://api.pageplace.de/preview/DT0400.9781134874460\_A31962420/preview-9781134874460\_A31962420.pdf; https://epdf.pub/frequency-dictonary-of-spanish.html; https://speakada.com/1000-most-common-spanish-words/) | Exact lemma ranks for all 12 months, seasons, weather, time words, selected food/clothing/health/motion lemmas, and verified Top-1,000 lemma membership. |
| **ACAPLE —** ***Tesoro lexicográfico del español de Puerto Rico*** (https://tesoro.pr/) | Verification of everyday Puerto Rican usage: *estufa, gaveta, marquesina, zafacón, frisa, mapear, rentar, prender, tapón, luz (semáforo), goma, licencia, guiar, parqueo, coger/dar pon, tenis, chancletas, medias, traje, sortija, espejuelos, pana, janguear, chévere, diligencia, plan médico, resumé*. |
| **ASALE —** ***Diccionario de americanismos (DAMER)*** (https://www.asale.org/damer/) | Regional verification (PR. markings) for *abanico, bregar, cartera, chévere, corillo, espejuelos, frisa, guineo, mahón, mapear, marquesina, pantalla, parquear*, and *fregar* regional polysemy. |
| **Puerto Rican Public Health & Media Texts** (https://www.asem.pr.gov/servicios-medicos; https://prwch.com/; https://www.lexjuris.com/lexlex/Leyes2021/lexl2021010.htm; https://www.primerahora.com/opinion/prof-gabriel-paizy/columnas/el-lexico-puertorriqueno/) | Contemporary island institutional and press usage for *sala de emergencia, plan médico, hacer compra, clóset*, and *zafacón*. |
| **English–Spanish False-Friend Reference Guides** (https://getnivelo.com/levels/spanish-false-friends; http://www.getbrit.es/biblioteca/archivos/documentosweb/false\_friends\_list\_get\_brit.pdf; https://www.berlitz.com/blog/false-cognates-spanish-english) | Cross-check of high-risk A2 false friends (*embarazada, sopa, librería, vaso, pie, carta, dirección, efectivo, asistir, atender, recordar, contestar, largo, sano, simpático, boda, quitar, bombero*). |

#### Works cited

1. (PDF) Vocabulary Size and the Common European Framework of, https://www.researchgate.net/publication/304616109\_Vocabulary\_Size\_and\_the\_Common\_European\_Framework\_of\_Reference\_for\_Languages 2. Intentional and incidental second language vocabulary learning, https://dare.uva.nl/document/2/165045 3. How Many Words Do You Need at Each CEFR Level?, https://iread.education/resources/cefr-reading-levels/words-needed-per-cefr-level 4. The development of vocabulary breadth across the CEFR levels, https://eurosla.org/monographs/EM01/211-232Milton.pdf 5. Measuring the effect of receptive and productive vocabulary size on, https://dialnet.unirioja.es/descarga/articulo/10259010.pdf 6. Receptive and Productive Vocabulary Sizes of L2 Learners - Scribd, https://www.scribd.com/document/989896109/Receptive-and-Productive-Vocabulary-Sizes-of-L2-Learners 7. (PDF) How many L2 word meanings can learners recall? A latent, https://www.researchgate.net/publication/386547231\_How\_Many\_L2\_Word\_Meanings\_Can\_Learners\_Recall\_A\_Latent\_Trait\_Approach\_to\_Vocabulary\_Size\_Estimation 8. CVC. Plan Curricular del Instituto Cervantes. Índice., https://cvc.cervantes.es/ENSENANZA/biblioteca\_ele/plan\_curricular/indice.htm 9. (PDF) Diccionario de frecuencias léxicas derivado del CORPES, https://www.researchgate.net/publication/390023224\_Diccionario\_de\_frecuencias\_lexicas\_derivado\_del\_CORPES 10. A Frequency Dictionary of Spanish, https://api.pageplace.de/preview/DT0400.9781134874460\_A31962420/preview-9781134874460\_A31962420.pdf 11. frequency dictonary of spanish - PDF Free Download - EPDF, https://epdf.pub/frequency-dictonary-of-spanish.html 12. A Frequency Dictionary of Spanish - EPDF, https://epdf.pub/download/frequency-dictonary-of-spanish.html 13. How Many Words Do You Need to Speak Spanish? - Spark, https://learnwithspark.io/learn/how-many-words-do-you-need-to-speak-spanish 14. Sobre el Tesoro - Tesoro lexicográfico del español de Puerto Rico, https://tesoro.pr/sobre-el-tesoro 15. Diccionario de americanismos | Obra académica, https://www.asale.org/obras-academicas/diccionarios/diccionario-de-americanismos 16. 12.3 pretérito perfecto simple - marcoELE, https://marcoele.com/elefante/12.3.indefinido.pdf 17. Sobre el significado del “pretérito perfecto” español y el estudio de, https://www.nebrija.com/revista-linguistica/files/articulosPDF/articulo\_5511af35e96cd.pdf 18. Creating and evaluating corpus-informed word lists for adolescent, https://eprints.whiterose.ac.uk/id/eprint/217354/17/finlayson-et-al-2024-creating-and-evaluating-corpus-informed-word-lists-for-adolescent-beginner-to-low-intermediate.pdf 19. How Many Words Do You Need to Speak a Language? - LearnScreen, https://learnscreen.app/how-many-words-to-speak-a-language 20. Vocabulary size and the common European framework of reference, https://www.researchgate.net/publication/312063998\_Vocabulary\_size\_and\_the\_common\_European\_framework\_of\_reference\_for\_languages 21. Vocab in FL Curriculum | PDF | Vocabulary | Language Education, https://www.scribd.com/document/708463893/Vocab-in-FL-Curriculum 22. Common European Languages Framework (CEFR) and Vocabulary, https://ikindalikelanguages.com/blog/common-european-languages-framework-cefrand-vocabulary-size/ 23. (PDF) Measuring the effect of receptive and productive vocabulary, https://www.researchgate.net/publication/393254099\_Measuring\_the\_effect\_of\_receptive\_and\_productive\_vocabulary\_size\_on\_foreign\_language\_skills 24. receptive and productive use of academic vocabulary, https://journals.co.za/doi/pdf/10.5774/45-0-215 25. Vocabulary and The Four Skills - Pedagogy, Practice, and ... - Scribd, https://www.scribd.com/document/739385533/Vocabulary-and-the-Four-Skills-Pedagogy-Practice-And-Implications-for-Teaching-Vocabulary-2021 26. Learning objectives - Ankara Medipol Üniversitesi, https://ankaramedipol.edu.tr/sites/default/files/document/Prep%20School%20Learning%20Objectives-ENG.docx 27. 4MINDS - Express Publishing, https://www.expresspublishing.co.uk/files/CEFR\_4MindsA2plus-1.pdf 28. Common European Framework of Reference for Languages, https://rm.coe.int/common-european-framework-of-reference-for-languages-learning-teaching/16802fc1bf 29. First European Survey on Language Competences - ResearchGate, https://www.researchgate.net/profile/Karen-Ashton/publication/262877302\_First\_European\_Survey\_on\_Language\_Competences\_Technical\_Report/links/0c960539141a79baad000000/First-European-Survey-on-Language-Competences-Technical-Report.pdf 30. DELE A2 Study Pack & Resources Guide | PDF | Grammar - Scribd, https://www.scribd.com/document/974045074/DELE-A2-Complete-Pack 31. Guía del examen DELE A2 - Honlap, https://honlapberles.hu/pages/gutenberg/contents/static/28/doc/guia\_examen\_dele\_a2\_0.pdf 32. Plan Curricular del Instituto Cervantes | PDF | Adverbio - Scribd, https://es.scribd.com/document/829105559/CVC-Plan-Curricular-del-Instituto-Cervantes-Plan-general-de-la-obra 33. Objetivos del Plan Curricular A1 | PDF | Aprendizaje - Scribd, https://es.scribd.com/document/580800984/Plan-Curricular-Del-Instituto-Cervantes-A1 34. 1000 Most Common Spanish Words List and How to Use It | Speakada, https://speakada.com/1000-most-common-spanish-words/ 35. El pretérito perfecto compuesto con valor aorístico en el habla, https://www.orillas.net/orillas/index.php/orillas/article/download/236/227 36. La nueva BNCC y la enseñanza del español, https://www.libreria.educacion.gob.es/ebook/176953/free\_download/ 37. Verbos en Pretérito Indefinido: Guía Completa | PDF - Scribd, https://es.scribd.com/document/925291980/08 38. Gramática Española: Nivel Inicial y Elemental | PDF | Adjetivo | Verbo, https://es.scribd.com/document/509952508/Gramatica-Espanol-total 39. Introducción al Español A1 | PDF | Género gramatical | Adjetivo, https://es.scribd.com/document/522367051/grama-tica-enclave-ele-a1-a2 40. thesis the productive and receptive knowledge of collocations by, https://api.mountainscholar.org/server/api/core/bitstreams/657201d0-eff4-4092-989f-868b13b1c2f4/content 41. coger pon. - Tesoro lexicográfico del español de Puerto Rico, https://tesoro.pr/lema/coger-pon 42. Dominican slang: 300 phrases to sound more fluent - Verbamor, https://verbamor.com/free-tools/dominican-slang 43. Plan Curricular A1-A2 Instituto Cervantes | PDF | Color - Scribd, https://es.scribd.com/document/905573366/CVC-Plan-Curricular-Del-Instituto-Cervantes-8-Nociones-Generales-Inventario-A1-A2 44. plan de enseñanza de español como lengua extranjera del instituto, https://www.usj.es/sites/default/files/archivos/PLAN%20DE%20ENSE%C3%91ANZA%20DE%20ESPA%C3%91OL%20ILM%20USJ%202025-2026.pdf 45. EL CASO DEL MCER Y DEL PCIC - marcoELE, https://marcoele.com/descargas/25/torre-marcadores.pdf 46. Plan Curricular Del Instituto Cervantes. Niveles de Referencia para, https://es.scribd.com/doc/188843717/Plan-curricular-del-Instituto-Cervantes-Niveles-de-referencia-para-el-espanol 47. Waystage 1990: Council of Europe Conseil de l'Europe - EALTA, https://ealta.eu/documents/resources/Waystage\_CUP.pdf 48. EALTA - Breakthrough specification, https://ealta.eu/documents/resources/Breakthrough%20specification.pdf 49. Corpus para el estudio del español en su variación geográfica y, https://www.researchgate.net/publication/282614039\_Corpus\_para\_el\_estudio\_del\_espanol\_en\_su\_variacion\_geografica\_y\_social\_El\_corpus\_PRESEEA 50. Proyecto para el Estudio Sociolingüístico del Español de España y, https://preseeapuertorico.wordpress.com/introduccion/ 51. Edición del 2 de abril de 2020 by El Vocero de Puerto Rico - Issuu, https://issuu.com/vocero.com/docs/v04022020/1 52. ASEM - Administración de Servicios Médicos de Puerto Rico, https://www.asem.pr.gov/servicios-medicos 53. Puerto Rico Children's Hospital, https://prwch.com/

