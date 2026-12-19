## What I need

In `@coqui/world`, `DeclarativeFamilyHouseAdapter` should report which word the recognizer matched when it accepts a spoken answer. For example, an `onSpeechRecognized({ turnSlotId, optionId, itemId })` option, called once for each recognized turn, where `itemId` is the item the recognizer matched (and `optionId` is the option it chose for a choice turn). Nothing is called when the answer is a miss or the turn is passed.

## Why

The Town feature credits the word a learner actually said (the "mouth" skill) to their progress. It cannot work that word out for itself: the matching of a phrase to an item happens inside `@coqui/world` (`matchHouseSpeech` is not exported). Guessing from the chosen option is wrong. For example, at `q6JuiceOffer` the phrase "quiero jugo" moves the story on as yes but matches no item, and crediting "sí" for it raised the wrong word's count.

## What I am using meanwhile

`@coqui/feature-town` credits no spoken word from the Family House. On the first visit only Quest 0 is spoken, and its match never credited a word before either, so learners lose nothing today. It still tells the screen whether a spoken answer was taken.

## Order and branch

- Issue #1863 (`lane/next-feature-town/1863`) files this; the change belongs to the world lane.
- Once the option exists, a feature-town follow-up credits exactly the reported item, with the same guards as before (Quiet mode, open for speaking).
