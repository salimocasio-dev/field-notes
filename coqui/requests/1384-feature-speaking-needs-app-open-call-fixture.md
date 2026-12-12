## What I need

Use a genuinely placed or 20-open-word learner in the Hablar transition case in `coqui/app/test/shell_motion_test.dart` and both Speak-origin cases in `coqui/app/test/lessons_test.dart`. Assert against the single primary `speak-call-disc` action and preserve direct URL, Hero and back coverage. Exercise a locked learner separately.

## Why

#1384 items 1–3 remove the story gate and topic selector. The current real-store `curso` fixture yields 9 speaking-open words out of 78. The transition test expects a live mic destination and the second lesson test currently taps a secondary card.

## What I am using meanwhile

The feature keeps a strict 20-word gate on the tab and direct routes, tests 19 and 20 separately, and verifies real call navigation keys with fakes. No app test or fixture was modified here.

## Order and branch

#1384, lane/feature_speaking/1384-calls and lane/feature_speaking/1384.
