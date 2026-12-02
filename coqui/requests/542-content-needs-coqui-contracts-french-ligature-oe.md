# Request: Map French ligature `œ`/`Œ` (`U+0153`/`U+0152`) to `oe` in `normalizeTable`

## What I need

In `coqui/packages/core/coqui_contracts/lib/src/normalize_table.dart` (and the generator `coqui/tool/contracts/make_fixtures.mjs` / `normalize.dart` if applicable), map the French ligatures `œ` (`\u{153}`) and `Œ` (`\u{152}`) to `'oe'` (instead of falling through to space) during Latin-script normalization (`normalizeLatin` / `Language.normalize`).

## Why

During the `T6.4a` French Latin-script grammar stress test (`#542`), `normalizeLatin` mapped `œ` (`U+0153`) to a space because `\u{153}`/`\u{152}` are absent from `normalizeTable`. As a result, `"œuf"` normalizes to `" uf "` and `"3 œufs"` normalizes to `" trois ufs "` instead of `" oeuf "` / `" trois oeufs "`, preventing `"oeuf"` and `"œuf"` from normalizing to the same canonical token in `normalizeTownSpeech` / `matchTopOneSpeech`.

## What I am using meanwhile

In `content/town/fr/items.json`, `item_egg` (`lemma: "œuf"`) includes `"synonyms": ["oeuf", "oeufs"]` so both `"l'œuf"` and ASCII `"un oeuf"` (as well as `"3 œufs"`) are accepted by `matchTopOneSpeech` with zero Dart edits outside `content/`.

## Order and branch

Order `#542` on branch `lane/content/542`.
