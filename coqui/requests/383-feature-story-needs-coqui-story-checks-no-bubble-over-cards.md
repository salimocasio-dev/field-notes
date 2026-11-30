## What I need

In `coqui_story_checks`, a check that plays every path of every story in banco, camino, nevera, lago, sala, patio, campo, estufa and mesa and, at every beat with answer cards up (`W.resp`, at every `ask` and `decide` beat), finds no speech bubble over a card. A bubble's rectangle is where `placeBubble` puts it at its measured size, with its tail; a card's is `respBox` with a 3 px margin (feature_story's `bubbleRectOf`, `stageBoxOf`, `boxesMeet`). Measuring a bubble needs the screen's text layout, so the check runs the story screen (a widget test) or asks feature_story, by a request back, for what it needs exported.

## Why

#383, Done when: "A request to `coqui_story_checks` asks for the check that plays every path of every story in banco, camino, nevera, lago, sala, patio, campo, estufa and mesa and finds no bubble over a card at any beat with cards up."

## What I am using meanwhile

feature_story's own test on Uno, dos, tres at `c12_cf_camina_espera` (`test/bubble_cards_test.dart`). The screen now moves a line whose bubble would meet a card into the caption.

## Order and branch

#383, `lane/feature_story/383`.
