# Request: Document Arabic `ة`/`ه` & `ى`/`ي` normalization policy and add Eastern Arabic-Indic digit tests in `coqui_contracts`

## What I need

1. In `coqui/packages/core/coqui_contracts/lib/src/language.dart` (`_normalizeArabic`), review with an Arabic speaker whether `_normalizeArabic` should keep exact distinction between ta marbuta (`ة`) / ha (`ه`) and alef maksura (`ى`) / ya (`ي`) (current behavior, with lexical variants handled via pack `synonyms`) or add optional ASR tolerance for common keyboard/ASR conflations (`ة`↔`ه`, `ى`↔`ي`).
2. In `coqui/packages/core/coqui_contracts/test/`, add explicit unit tests asserting that `_normalizeArabic` / `Language.normalize` preserves Eastern Arabic-Indic digits (`٠`–`٩`) alongside Western ASCII digits (`0`–`9`) after diacritic/tatweel stripping and alef variant folding, so downstream `normalizeTownSpeech` digit→word expansion works reliably across both numeral systems.

## Why

During the `T6.4b` Arabic RTL & non-Latin proof-pack (`#543`), `_normalizeArabic` explicitly notes `// NOT CHECKED BY AN ARABIC SPEAKER` and `// Ta marbuta (ة) and alef maksura (ى) are NOT folded`. Order `#543` is scoped to `lane:content` (`content/town/ar/**` and `coqui/requests/**`) and cannot edit `coqui_contracts`.

## What I am using meanwhile

`content/town/ar/items.json` lists explicit `synonyms` for definite/dual/collective variants, `content/town/ar/numbers.json` maps all `58` Western (`0`–`100`) and Eastern Arabic-Indic (`٠`–`١٠٠`) entries in `digitWords`, and `content/town/ar/verify_with_loader.dart` exercises both digit sets (`"3 تفاحات"`, `"٣ تفاحات"`, `"5 أرغفة"`, `"٥ أرغفة"`), tashkeel (`"خُبْزٌ"`, `"تُفَّاحَة"`), tatweel (`"شـــاي"`), and alef hamza folding (`"ارز"`, `"اكواب"`) through `normalizeTownSpeech` and `matchTopOneSpeech`.

## Order and branch

Order `#543` on branch `lane/content/543`.
