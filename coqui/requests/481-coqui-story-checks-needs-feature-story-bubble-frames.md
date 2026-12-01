## What I need

From `lib/feature_story.dart`, beside `play`: a way to see, with no screen, the speech bubble the story screen would draw and the answer cards, at every frame of a `play()` run. Then `coqui_story_checks` can play every path of every story and find a bubble over a card without importing feature_story's `src/`.

- `play()` takes two new optional arguments: a stage size (the picture as the screen shows it on a phone, for example at 390 x 844) and an `onBubble` callback. `onBubble` is called on every frame where `W.resp` holds cards. It gets:
  - `cards`: each card's rectangle in stage pixels, `stageBoxOf(respBox(k), 3, cam, cw, ch)` for each `k` in `W.resp`.
  - `bubble`: the bubble's rectangle with its tail, `bubbleRectOf(placeFor(...), bw, bh)`, or null when no bubble is drawn. This is after the screen's own rule: a words bubble that would meet a card goes to the caption (`wordsToCaption`), so it is null. It covers every bubble the screen can draw over the picture: a person's line (`habla`), the frog's line, a speaking turn's bubble (`MBUB`) and a bubble above the mic.
  - who speaks, the bubble's kind, and the line's clip id, so a failing check names the beat.
- `bw` and `bh` are the size the screen's `StoryBubbleBody` lays the text out at. The screen and `play()` use the same measuring function in feature_story. It is not a copy, so the check tests what the screen does.

## Why

#481, Done when: "Adds a check in `coqui_story_checks` that plays every path of every story in `banco`, `camino`, `nevera`, `lago`, `sala`, `patio`, `campo`, `estufa`, and `mesa` and verifies that at every beat with answer cards up (`W.resp`, `ask` and `decide` beats), no speech bubble rectangle overlaps any answer card rectangle (with the 3 px margin)."

feature_story's public surface is its module, `TxtMode` and `play`. `play()` has no screen. It never measures a bubble and never runs `placeFor`'s rule, and its `onFrame` passes only `W`. The bubble, its size and who speaks live in `StoryView` and the runner, under `src/` (boundary rule 3). `bubbleRectOf`, `stageBoxOf` and `boxesMeet` are under `src/` too.

## What I am using meanwhile

Nothing in `coqui_story_checks` yet. The check is written once this is exported. A local copy of the bubble's text layout and of the runner's bubble state would test the copy, not the screen. Until then, feature_story's own `test/bubble_cards_test.dart` still covers Uno, dos, tres at `c12_cf_camina_espera`.

## Order and branch

#481, `lane/coqui_story_checks/481`.
