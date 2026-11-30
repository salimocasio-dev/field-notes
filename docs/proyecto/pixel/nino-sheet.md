# Coquí, the kid: character sheet (#388)

## 1. What this is

**Status: waiting for Salim's approval. #389 starts after it.**

The learner's character stops being a frog and becomes a boy of about five, still called Coquí. This page is the written sheet. The drawing is [`nino.js`](nino.js), the reference #389 ports into `coqui_pixel`. The sheet page [`nino-sheet.html`](nino-sheet.html) draws everything: open the file in a browser, or serve the repo over http. `?still=1` stops the animation; `?cards=1&still=1` shows only the cards, unlabeled and shuffled.

![The whole sheet](nino-sheet.png)

![The 57 cards, no labels](nino-cards.png)

## 2. Why a boy

The recorded lines make Coquí masculine, and no recording changes:

| line | story |
| --- | --- |
| "Y Coquí está muy cansado." (`c23_fin_coqui`) | el-bebe-duerme |
| "Carmen dice: ¡Coquí está mojado!" (`c74_ca_coqui_mojado`) | puedo |
| "Tú estás lleno." (`c34_no_lleno`) | buen-provecho |
| "¿Estás sucio?" (`c99_ab_y_tu`) | limpio-y-sucio |

## 3. The look

- Same style and scale as Carmen and Luis (`mkPersona`): the same primitives and outline, the same face construction and head size.
- Buffer 48 × 48 (`NINO.W`, `NINO.H`). **Anchor: bottom centre, column 24.** Standing, the lowest outline pixel is on row 47. A jump lifts the body in the buffer; the shadow is the scene's job.
- Standing height 38 px with the curls (Carmen and Luis measure 41, today's frog 24). Torso 6 rows, legs 5. Face `ell(24, 20.4, 6, 6.4)`.
- His silhouette mark is a mop of five small round curls.

| colour | constant | hex |
| --- | --- | --- |
| skin (`PIEL.c`) | `NINO_PIEL` | #8A5A38 #AE7A50 #CC9868 #E2B484 #F2CEA4 |
| hair (`PELO.castano`) | `NINO_PELO` | #2A1608 #44260E #643A1A |
| tee (`RP.teal`) | `NINO_CAMISA` | #1A6E70 #249094 #34B0B0 #5CCCC8 #98E6DE |
| shorts (navy) | `NINO_PANTALON` | #14244A #1E3466 #2A4A8A #3A62AA #5A82C8 |
| shoes (`RP.red[1]`) | `NINO_ZAPATO` | #A82A26, 1 px white toe #F2F2F8 |

| Coquí | Carmen | Luis |
| --- | --- | --- |
| 38 px; torso 6, legs 5 | 41 px; torso 7, legs 7 | 41 px; torso 7, legs 7 |
| skin `PIEL.c` | skin `PIEL.a` | skin `PIEL.b` |
| dark brown curls, bumpy top | brown braids, yellow ribbons | short black hair |
| teal tee, short sleeves | pink dress | green shirt |
| navy shorts, knees showing | (dress) | blue long trousers |
| red shoes, white toe | white shoes | white shoes |

## 4. How poses are made, and how #389 ports them

A pose is data: `NINO_POSES[name] = {vista, card?, solo?, frames}`. `vista` is `frente`, `lado` (faces right; the game flips it) or `espalda`. Every joint is in buffer pixels:

- `head:[dx,dy]`, `tilt`, `inclina` (a bowed head: more crown, the face that many px lower), `look:[ex,ey]`, `face`, `torso:[neck x,y, hip x,y]`
- `armL`, `armR`: shoulder, elbow, hand. `legL`, `legR`: hip, knee, foot. L/R are the picture's left/right; in `lado`, L is the far (darker) side.
- `extra`: `[[name, numbers…]]`, props and marks drawn as pixels, never letters.
- Also: `rot` (-90, lying), `giro` (face shifted aside), `ojos` (replaces the face's eyes), `manos` (hand kinds), `pies` (tiptoe), `detras` / `abraza` / `delante` / `sentado` (drawing order and seats).

Calls: `mkNino(pose, f, o)` with `o = {open, blink, lleva, capa}`; `ninoAnchors(pose, f)` gives `{manoD, manoI, cabeza, cuello}` (right hand = the picture's right) so scenes draw held things, hats, scarves, cameras and lanterns; `mkNinoCard(word)`; `mkNinoCara(expr)`; `mkNinoMano(kind)`. Overlays (`o.capa`, front poses): `barro`, `espuma`, `mojado`, `toalla`. Faces: normal, sonrisa, abierta, ojos_cerrados, ceno, triste, bostezo, lengua, asombro, cansado, agrio, rojo, three more for `por_favor`, `frio` and `contento`: suplica, frio, risa; and two for `quieto` and `momento`: labios, cejas.

**Port (#389):** line for line. `nino.js` uses only the engine’s `Buf`, `RP` and `bay` (and `OUT`, through `outline()`): no randomness, no time, no other DOM. Follow page 12, section 6 (`Math.round`, `Math.floor`, `Math.hypot`). Limbs, things and hair curls are drawn on their own layer and pasted with a 1 px inner line (`ninoPegar`), then `outline()` runs once.

**Marks added so a pose reads from one frame** (beyond the pose table; Salim may veto any): `salta` 3 lines under his feet, `ven` a curved arrow from the hand back to his body, `saca` 2 upward arcs over the ball, `pone` 2 downward arcs over the box, `otra` a ring with an arrowhead ("again") over his head, `tu` 3 strokes bursting from the fingertip, `cuidado` 3 alarm strokes, `habla` 3 voice strokes (frame 0), `recibe` the ball’s trail, `picante` 3 fanning strokes, `jalado` dust at his heels.

## 5. Every frog act today → the kid

The 497 acts that change the frog, each with its kid pose, are in [`nino-acts.json`](nino-acts.json) (scene, act, quien, beats, stories, what the frog does, code, states, kid). The 42 that no state lists carry `"kid_note": "assigned from what"`. The state counts are rule-based and approximate; one act can be in several states. `campo.salta` is also given `salta`, from what it does (its state list says only bounce).

| frog state today | acts | beats | kid | note |
| --- | --- | --- | --- | --- |
| placed at the start place (no animation) | 20 | 27 | reposo |  |
| hop to a named place | 230 | 874 | camina (corre for long or hurried moves) | which one, and the speed, is #390’s |
| little bounce / hop in place | 202 | 635 | brinco | the chirp sound itself is #389/#390’s, not a pose |
| high jump (dy about -12 or more) | 13 | 35 | salta | a kid jumps about 10 px at most; the campo jumps of 40–46 px change in that place’s story |
| celebration hop (fin / final) | 16 | 46 | salta, face sonrisa |  |
| size changes | 18 | 40 | agachado | where he ducks or peeks. Drawing him smaller for distance is not in this sheet: open point for #389/#403; those moves keep the walking pose |
| hidden / appears (vis) | 45 | 141 | camina / corre |  |
| fades out (al) | 3 | 4 | reposo | the engine fades him |
| speech bubble over his head (bub) | 28 | 70 | habla |  |
| thought cloud (piensa) | 18 | 47 | piensa | the cloud is the scene’s |
| eating / drinking (mouth chatters, hace come/bebe) | 49 | 109 | come / bebe |  |
| singing / music note | 17 | 55 | canta |  |
| croak (SFX.coqui sound with bounce) | 27 | 45 | brinco |  |
| holding something in hand / at side | 123 | 496 | lleva |  |
| carrying a thing on his head / over his head | 32 | 138 | sobre_cabeza (carga when it fits in his arms) |  |
| tired / yawn / tongue-out sign / sweat | 9 | 23 | cansado | yawn: face bostezo; tongue: sed |
| belly swell / falls on back / sour face (comer) | 21 | 81 | lleno / boca_arriba / face agrio |  |
| wet: rain or water drops on him | 3 | 11 | capa mojado |  |
| eyes wide, looking aside (ojos) | 4 | 11 | reposo, face asombro | with a look offset |
| eyes covered by wings/hands | 6 | 16 | tapa_ojos |  |
| asleep sprite | 2 | 7 | duerme |  |
| costume / accessory drawn on him (towel, hat, necklace, napkin, camera, lantern) | 36 | 142 | anchors; towel: capa toalla | the scene draws the hat, necklace, napkin, camera or lantern at the anchors |
| shakes sideways / nudges forward (dx) | 19 | 54 | no (a refusal shake) / coge (a lunge at a thing) | picked by what the act does |
| tilted / dragged by the leash (arrastra) | 1 | 7 | jalado |  |
| fire / steam from his mouth (fuego, vapor) | 4 | 4 | picante |  |
| peeks up / legs only / hides in the little house | 4 | 7 | agachado |  |
| ducks / sinks (dy positive) | 4 | 13 | agachado |  |
| rides something (horse, bike rack, clock hand, boat, bus) | 19 | 73 | sentado_lado (bus seat: sentado) |  |
| shows fingers / counting finger | 2 | 4 | cuenta |  |
| pushes / nudges / throws / catches | 21 | 88 | da (push) / tira / recibe | picked by what the act does |

In all 497 acts and 1576 frog beats.

Set by the engine, not by an act:

| frog today | kid |
| --- | --- |
| idle; touch | reposo; touch: brinco |
| blink | reposo with `blink`, same timing |
| talking mouth, spoken-line bubble | habla, or `open` on the current pose |
| bounce on a right answer or a pick | brinco |
| answer bubble with a mini frog (voice answers) | cabeza, mouth frames |
| sí / no bubble with a nodding or shaking mini frog | cabeza nod / turn frames |
| map marker (3D frog) | not in this sheet: #392 |

Story poses on the page: reposo, habla, camina, corre, brinco, agachado, lleva, carga, sobre_cabeza, piensa, espalda, sentado, sentado_lado, boca_arriba, tapa_ojos, picante, jalado, cuenta (frames 0–4 = 1–5 fingers), cabeza.

## 6. Word poses

| key | word | what shows | vista | stories using it as an answer option |
| --- | --- | --- | --- | --- |
| camina | walk | mid-stride, arms swing opposite, upright; 4 frames | lado | h-camino, uno-dos-tres |
| corre | run | lean 15°, front knee high, back foot off the ground, arms pumping; 4 frames | lado | h-camino, h-campo, rapido-despacio, uno-dos-tres |
| rapido | quickly | lean 30°, both feet off, arms straight back, 3 speed lines, dust | lado | rapido-despacio |
| despacio | slowly | tiptoe, one foot lifted high, arms out for balance | lado | rapido-despacio |
| espera | wait | one palm raised toward the viewer | frente | cuidado, h-camino, uno-dos-tres |
| si | yes | head nodded 1 px, eyes closed happy, ticks above; 2 frames | frente | algo-mas, cual, el-bizcocho, la-bola, la-foto, no-hay-leche |
| no | no | face 1 px aside, frown, ticks both sides; 3 frames | frente | algo-mas, cual, el-bizcocho, la-bola, la-foto, no-hay-leche |
| da | give | both arms out, a small box | lado | otra-vez, para-ti |
| coge | take | bent over, one hand down to a ball, other arm back | lado | h-campo, la-bola |
| dame | give me | both hands cupped, palms up, toward the viewer | frente | la-bola, otra-vez |
| come | eat | bread at the mouth, mouth open | frente | la-piragua, que-bueno |
| bebe | drink | cup tipped at the mouth, head back, hand on hip | frente | h-mesa, h-sala, la-familia, la-piragua |
| sienta | sit | on a small wooden stool, thighs toward us, hands on knees, feet on the ground | frente | — |
| senala | point | arm out at shoulder height, index finger | lado | — |
| hola | wave / hello | open hand beside the head, wave ticks, smile | frente | hasta-manana |
| mira | look | hand flat over the eyebrows, leaning forward | lado | que-es-esto |
| escucha | listen | hand behind the ear, head tilted, 2 sound arcs | frente | el-telefono |
| salta | jump | feet off the ground, knees tucked, arms in a V | frente | h-campo |
| baila | dance | one arm up, hand on hip, one leg kicked out | frente | que-bueno, quieres-bailar |
| canta | sing | mouth wide, hand on chest, other arm out, a note | frente | el-bebe-duerme, que-bueno, quieres-bailar |
| duerme | sleep | lying on a pillow, eyes closed | lado | el-bebe-duerme |
| despierta | wake up | sitting, both arms stretched high, yawning | frente | a-las-siete |
| levanta | get up | standing up out of a low bed behind him (mattress and pillow): one foot on the floor, the other still on the mattress, body upright, arms out for balance, eyes open, small smile | lado | a-las-siete |
| sube | go up | one foot high on a step, arms forward and up | lado | se-monta-y-se-baja |
| baja | go down | stepping down, arms back | lado | se-monta-y-se-baja |
| cansado | tired | shoulders low, head down, sweat drop, half-closed eyes | frente | el-bebe-duerme, por-que-no-bailas |
| contento | happy | both fists pumped up beside the head, huge open smile, 2 sparkles, feet on the ground | frente | el-bebe-duerme |
| triste | sad | head down, hands low together, a tear, frown | frente | el-bebe-duerme |
| hambre | hungry | hands on belly, mouth open, eyes up, 2 rumble lines | frente | por-que-no-bailas, tengo-hambre |
| sed | thirsty | tongue out, hand at the throat, sweat drop | frente | por-que-no-bailas, tengo-hambre |
| lleno | full | standing side on, leaning back, a round belly sticking out, one hand on top of it and one under it, eyes closed, smile | lado | buen-provecho, jugo-de-china |
| frio | cold | hugging himself, knees together, shiver lines | frente | cuidado, esta-lloviendo |
| lee | read | open book held at the chest, eyes down | frente | lee-y-escribe |
| escribe | write | bent over, pencil to paper | lado | lee-y-escribe |
| lava | wash | hands rubbing in front, 3 bubbles | frente | se-bana |
| habla | talk | mouth open, one open hand out; 2 frames | frente | el-telefono |
| ven | come here | side on, leaning forward a little, one arm reaching out ahead, palm up, fingers curled back towards his chest, a curved arrow from the hand back to his body, smile | lado | hasta-manana, que-es-esto |
| vamos | let's go | stepping, arm pointing forward and up | lado | hasta-manana |
| cuidado | careful! | both arms raised, eyes wide | frente | cuidado |
| tira | throw | arm back over the head with a ball, front leg forward | lado | h-campo, la-bola, otra-vez |
| recibe | catch | both hands out, cupped, a ball arriving | frente | para-ti |
| pone | put down | bending, a box set down at knee height, 2 short downward arcs over it | lado | se-pone-y-se-quita |
| quita | take away | leaning back, pulling a cloth | lado | se-pone-y-se-quita |
| aguanta | hold on | hugging a big box, knees bent | frente | otra-vez |
| descansa | rest | on the ground leaning back, hands behind the head, elbows out, legs straight and crossed at the ankles, eyes closed, smile | lado | se-acuesta |
| yo | me | index finger on the middle of his chest, elbow out, the other arm down, head a little down, small smile | frente | para-donde-vas |
| tu | you | pointing at the viewer, leaning in a little: a big hand with a light fingertip, raised to shoulder height beside him, 3 strokes bursting from it, eyes on us, small smile, the other arm down | frente | otra-vez, para-donde-vas |
| gracias | thank you | a bow: head and upper body lowered forward, eyes closed, smile, one hand flat on the heart, the other arm straight down | frente | que-calor |
| por_favor | please | hands pressed under the chin, eyes big | frente | que-calor |
| para | stop | both arms straight out in front, both palms toward the viewer, legs braced wide, a small skid puff at each foot | frente | rapido-despacio |
| quieto | keep still | standing stiff and straight, feet together, arms pressed down at the sides, lips pressed, eyes wide, 2 short upright "frozen" lines on each side | frente | el-bebe-duerme |
| saca | take out | an open box in front at waist height, one hand lifting a ball up out of it, the other hand on the box rim, 2 short upward arcs over the ball | lado | cuidado |
| adelante | go ahead / come in | one arm swept wide out to the side at waist height, palm up, body turned a little that way, smile, the other arm down | frente | bienvenidos |
| momento | one moment | one index finger straight up beside the face, the other hand held flat out low, palm down, eyebrows up, mouth closed | frente | bienvenidos |
| ya | all done! | one thumb up at chest height, above a closed fist, the other hand on the hip, a wink, smile | frente | cuidado |
| otra | another one / again | holding the ball out in front with both hands at the chest, eager smile, a ring about 9 px wide with an arrowhead at its open end over his head | frente | otra-vez |
| nomas | no more | both forearms crossed in an X in front of the chest, palms out, frown, head turned a little | frente | otra-vez |

Aliases (same card): `comer` → `come` (vamos-a-jugar); `tomar` → `bebe` (vamos-a-jugar); `dormir` → `duerme` (vamos-a-jugar); `acuesta` → `duerme` (se-acuesta); `saluda` → `hola` (—); `ver` → `mira` (que-es-esto); `ir` → `vamos` (que-es-esto). The story idle pose is `reposo` and has no card; `quieto` is the word "keep still".

`prende` / `apaga` (prende-y-apaga) are the light switched on and off: object cards, not kid poses.

## 7. Cards

- `mkNinoCard(word)`: 56 × 56, the pose's card frame (frame 0) drawn 1:1, centred, lowest pixel on row 52, transparent. The same sprite as the story pose. No words.
- Silhouettes: for each of the 1596 pairs, intersection over union of the alpha masks, as placed and with one mirrored; a pair fails at 0.85. **None fails; the highest is come / bebe, 0.818.**

| pair | as placed | mirrored |
| --- | --- | --- |
| come / bebe | 0.818 | 0.570 |
| yo / ya | 0.812 | 0.558 |
| da / senala | 0.812 | 0.182 |
| sed / yo | 0.801 | 0.572 |
| come / ya | 0.799 | 0.571 |
| triste / gracias | 0.788 | 0.785 |
| come / yo | 0.786 | 0.603 |
| cansado / gracias | 0.780 | 0.708 |
| lee / otra | 0.773 | 0.773 |
| lee / por_favor | 0.758 | 0.758 |

## 8. Close-ups

Drawn at their own size, not scaled sprites: `mkNinoCara(expr)` 112 × 112 (`normal`, `abierta`, `sonrisa`, `ojos_cerrados`), with the tee's collar; `mkNinoMano(kind)` 96 × 96 (`abierta`: open palm; `moneda`: a small coin between thumb and fingers).

## 9. Frog-only lines

All 12 lines (13 uses) and the 5 weak ones still fit a kid. Three need a scene change in their place story (the night song stays a song, the little coquí needs a frog drawn, the campo jumps get kid height). **None is rewritten without Salim.**

| clip | who says it | story | line | still fits a kid? |
| --- | --- | --- | --- | --- |
| c107_cq_canta | tu (Coquí) | se-acuesta, quieres-bailar | ¡Coquí! ¡Coquí! | Yes: the kid sings the coquí’s call, as children in Puerto Rico do. |
| c64_tito_mira_coqui | narrator (Don Tito) | y-media | Don Tito dice: Mira, Coquí: un coquí pequeño. | Yes, better than before: Don Tito shows the kid a real little coquí frog. **Scene change:** it needs a tiny frog to point at. |
| dn17 | narrator | d-buenas-noches | Coquí no duerme. Coquí canta. | Yes: a kid who won’t sleep and sings instead. |
| c107_fin | narrator | se-acuesta | …la familia descansa. Y Coquí canta. | Yes. |
| c112_fin | narrator | quieres-bailar | …Coquí canta también. | Yes. |
| c16_l_salta | narrator (Luis) | arriba-abajo | Luis dice: Coquí, ¡salta! | Yes: a kid jumps. **Scene change:** the jump gets kid height, so the campo place story re-checks what he reaches. |
| c16_l_salta_coqui | narrator (Luis) | arriba-abajo | Luis dice: ¡Salta, Coquí! | Yes, same note. |
| c16_coqui_salta | narrator | arriba-abajo | ¡Coquí salta! ¡Arriba! | Yes, same note. |
| c16_va_arriba | narrator | arriba-abajo | La bola va por arriba. Coquí salta. | Yes, same note. |
| c16_fin | narrator | arriba-abajo | …¡Y Coquí salta, salta, salta! | Yes, same note. |
| qb05 | narrator | d-bola-canelo | Coquí salta. ¡Coquí coge la bola! | Yes, same note. |
| rb05 | narrator (Carmen) | h-campo | Carmen dice: ¡Salta! | Yes, same note. |
| da04 (weak) | narrator | d-agua-pajaro | Coquí se sienta en la silla pequeña. | Yes. |
| c61_fin (weak) | narrator | de-donde-eres | Coquí es de Puerto Rico… | Yes. |
| c62_fin (weak) | narrator | hablo-espanol | Coquí habla español… | Yes. |
| c113_q_canta (weak, not in beats) | narrator (abuela) | que-bueno | Abuela dice: ¿Quién canta? Quiero una foto. | Yes. |
| c113_no_canta (weak, not in beats) | narrator (abuela) | que-bueno | Abuela dice: No, Coquí. ¿Quién canta? | Yes. |

## 10. Checks run

The sheet page runs these and prints them at the bottom:

- PASS silhouettes: 1596 pairs, 0 at or above 0.85; highest come / bebe = 0.818
- PASS cards: 57 cards for 57 word poses
- PASS no words: 0 text calls while the cards were drawn
- PASS every card has at least 300 opaque pixels; fewest 468 (triste)
- PASS no card touches an edge and every lowest pixel is on row 52
- PASS no frame reaches the left, right or top edge of the 48 x 48 sprite
- PASS scale: Carmen 41 px, Luis 41 px, Coquí 38 px standing
- PASS Coquí standing is 38 to 40 rows: 38
- PASS standing, the lowest pixel is on row 47
- PASS anchors: 4 on each of 95 frames, all inside the sprite
- counts: 19 story poses (3 of them also word poses), 57 word poses, 73 poses in all, 95 frames, 57 cards

Repository checks, from `coqui/`, on a Mac, after round 5:

- `flutter pub get`: passes. It also rewrites `coqui/pubspec.lock` on this base; that change is not committed.
- `dart format --output=none --set-exit-if-changed .`: 1260 files, 0 changed.
- `flutter analyze`: no issues (after `dart run tool/make_scenes.dart`, 40 scenes).
- `dart run tool/check_boundaries.dart --base origin/main`: ok.
- `TZ=UTC bash tool/test_all.sh` with `/usr/bin/python3`: the tool tests pass (165 Dart, 31 Python) and it stops at `arrastra.py --check`: 37 faults, 37 words (a clean copy of `origin/main`, 3e9de7a9, stops with the same 37 faults).
- `git status --porcelain historia/`: empty.

Run in round 1 and not run again (rounds 2 to 5 change only files under `docs/proyecto/pixel/`):

- The steps after it, one by one: `make_repaso.py … --check` ok; word-alone tests 40 and check ok; preview tests 3 ok; split tests 14 and check ok (70 stories); web build ok.
- Package tests that pass (VM / Chrome where two): app 103; contracts 110 / 108; progress 696 / 611; content 92 / 62; platform 176; pixel 602 / 554; scenes 4414; wiring 31; testing 57; map 127; story 442; review 329; words 76; library 178; speaking 212; story checks 87.
- Golden pictures that fail: `coqui_ui` 10 (260 pass), `feature_profile` 3 (213 pass), the same tests as on clean `origin/main` (282899e5).

## 11. Blind read

Round 1: a fresh reader given the unlabelled cards and the word list matched 41 of 48 (the list given to it had left out `tira`; it still read card 26 as a throw). Misread: levanta, descansa, sienta, contento, gracias, yo; weak: tu. Those seven and `ven`, 8 poses, were redrawn in round 2. The cards were reshuffled, so round 1's card numbers do not match today's `nino-cards.png`.

Round 2: a fresh reader with all 49 words matched 44 of 49. `tu` was read as a hand on the belly, `lleno` as a squat, `levanta` as "let's go"; `senala` and `vamos` swapped as a knock-on. Those three were redrawn in round 3.

Round 3: 47 of 49. Every pair of words that the stories offer together was read right (yo/tu, ven/vamos, ven/mira, habla/escucha, camina/corre/espera, despacio/rapido); the two misses were `corre` and `rapido` swapped with each other, and no story offers those two together. `tu` was matched by elimination. Round 4 adds eight more word cards the stories ask for.

Round 4: 47 of 57 with the eight new cards. Misses came in three chains: the hand gestures (`tu`, `ven`, `espera`, `para`, `adelante`), `ya` / `tira` / `otra`, and `saca` / `pone` (a still frame shows no direction). `ya`, `otra`, `para` and `ven` were redrawn and `saca` / `pone` got direction marks.

Round 5: 51 of 57. The six misses were two three-way swaps: `tu` → `ven` → `adelante` (the hand gestures) and `contento` → `ya` → `si` (the happy faces). No miss confused two words that a story offers on the same question (yo/tu, ven/vamos, ven/mira, adelante/momento, habla/escucha, camina/corre/espera, despacio/rapido, corre/para, cuidado/ya, si/no, otra/dame/nomas all read right). These are the weakest cards and Salim may want them redrawn.
