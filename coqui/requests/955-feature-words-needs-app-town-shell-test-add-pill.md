# Request: Update `coqui/app/test/town_shell_test.dart` add pill finder

## What I need

Update `coqui/app/test/town_shell_test.dart` lines 542 and 563 from `find.text('+ Add a word or goal')` to `find.byKey(const Key('words-add-pill'))` (tracked in `#1024`).

## Why

Story `#955` removes the goal form from the Words add sheet and renames the header pill label from `'+ Add a word or goal'` to `'+ Add a word'`. `Key('words-add-pill')` is now documented as a stable widget key in `coqui/packages/features/feature_words/AGENTS.md` so `app/test/` does not hardcode `feature_words` copy.

## What I am using meanwhile

`lane:feature_words` cannot edit `coqui/app/`. All `feature_words` tests pass on `lane/feature_words/955`; only `coqui/app/test/town_shell_test.dart:542` fails until `lane:app` (`#1024`) updates those two lines.

## Order and branch

Order `#955`, branch `lane/feature_words/955`.
