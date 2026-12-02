# Request: Update French town verifier expectation for "3 œufs" normalization

## What I need

Update `content/town/fr/verify_with_loader.dart` (lines 400–401) so the assertion changes from `normalizeTownSpeech(pack, '3 œufs') == ' trois ufs '` to `normalizeTownSpeech(pack, '3 œufs') == ' trois oeufs '`. Optionally review whether the `"synonyms": ["oeuf", "oeufs"]` workaround on `item_egg` in `content/town/fr/items.json` (and its assertion in `content/town/fr/test_fr_pack.py`) should be kept or cleaned up now that `œ` folds to `oe`.

## Why

Order `#658` fulfilled `542-content-needs-coqui-contracts-french-ligature-oe.md` by mapping `œ`/`Œ` to `'oe'` in `normalizeTable`. Once `#658` merges, `normalizeTownSpeech(pack, '3 œufs')` returns `' trois oeufs '` instead of the old `' trois ufs '` expected by `verify_with_loader.dart`. `lane:coqui_contracts` cannot edit files under `content/`.

## What I am using meanwhile

None needed in `coqui_contracts`; `content/town/fr/verify_with_loader.dart` is outside `coqui/tool/test_all.sh` and `coqui_contracts` tests pass independently.

## Order and branch

Order `#658` on branch `lane/coqui_contracts/658`.
