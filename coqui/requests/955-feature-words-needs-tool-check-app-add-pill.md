# Request: Update `coqui/tool/check_app.mjs` add pill matcher

## What I need

Update `coqui/tool/check_app.mjs` lines 192 and 350 from `/^\+ Add a word or goal$/` to `/^\+ Add a word$/`.

## Why

Story `#955` removes the goal form from `feature_words` and changes `WordsWording.addPillLabel` from `'+ Add a word or goal'` to `'+ Add a word'`, so the phone-browser smoke script `check_app.mjs` should match the updated pill label on `/tab/words`.

## What I am using meanwhile

`lane:feature_words` cannot edit `coqui/tool/`. `feature_words` tests pass on `lane/feature_words/955`; `lane:tool` should update `coqui/tool/check_app.mjs` lines 192 and 350 before running `check_app.mjs` against `main`.

## Order and branch

Order `#955`, branch `lane/feature_words/955`.
