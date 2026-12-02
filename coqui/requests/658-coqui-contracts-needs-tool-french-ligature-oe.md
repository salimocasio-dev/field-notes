# Request: Preserve French ligature œ/Œ -> oe mapping in make_fixtures.mjs and speech_eval/normalizer.dart

## What I need

1. In `coqui/tool/contracts/make_fixtures.mjs`, merge the explicit Latin ligature entry `'oe': [0x152, 0x153]` into the generated `coqui/packages/core/coqui_contracts/lib/src/normalize_table.dart` after the `PAL.norm` NFD verification passes (leaving `historia/palabras.js` untouched), so future re-runs of `make_fixtures.mjs` do not overwrite the `Œ`/`œ` -> `oe` mapping.
2. In `coqui/tool/speech_eval/normalizer.dart`, add `'oe': '\u{152}\u{153}'` to `_latinNormalizeTable` so the standalone speech-eval normalizer stays in sync with `coqui_contracts`'s `normalizeTable`.

## Why

Order `#658` mapped `œ` (`\u{153}`) and `Œ` (`\u{152}`) to `'oe'` in `coqui_contracts` (`normalize_table.dart`) per `#542`, and requires filing a `coqui/requests/` note because `coqui/tool/` is outside `lane:coqui_contracts`.

## What I am using meanwhile

Edited `coqui/packages/core/coqui_contracts/lib/src/normalize_table.dart` directly with `'oe': '\u{152}\u{153}'` and documented the ligature override in its header comment.

## Order and branch

Order `#658` on branch `lane/coqui_contracts/658`.
