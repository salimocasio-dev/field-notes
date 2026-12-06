# Request: Update `coqui/tool/check_app.mjs` add pill matcher

## What I need

Update `coqui/tool/check_app.mjs` lines 192 and 350 from `/^\+ Add a word or goal$/` to `/^\+ Add a word$/`.

## Why

Story `#955` removes the goal form from `feature_words` and changes `WordsWording.addPillLabel` from `'+ Add a word or goal'` to `'+ Add a word'`, so the manual phone-browser smoke script `coqui/tool/check_app.mjs` (not invoked by `test_all.sh` or CI) should match the updated pill label on `/tab/words`.

## What I am using meanwhile

`lane:feature_words` cannot edit `coqui/tool/`. This update is tracked in follow-up issue `#1036` (`lane:tool`, `status:ready`, waiting for `#914` to free `lane:tool`). `coqui/tool/check_app.mjs` is a manual release-verification script and is not invoked by `test_all.sh` or CI; all `feature_words` and `app` tests pass on `lane/feature_words/955`.

## Order and branch

Order `#955`, branch `lane/feature_words/955`.
