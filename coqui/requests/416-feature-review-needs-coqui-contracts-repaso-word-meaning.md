## What I need

In `coqui_contracts` (`lib/src/repaso.dart`), on `RepasoWord`:

- `final String? meaning;` read from the word's `en` (null when the key is missing or null).
- `final List<String> meaningApart;` read from the word's `no_juntas_en` (empty when the key is missing).

Both read so that today's `repaso.json`, which has neither key, still loads. `coqui_testing`'s fake course gives them the same defaults.

## Why

#416 (Repaso: build ¿Qué significa?): the planner needs each word's English meaning for the answer choices and the words never to be offered beside it for meaning. Page 15 (`docs/proyecto/15-repaso-juegos.md`), "The data".

## What I am using meanwhile

A local map of word to meaning in the feature's tests.

## Order and branch

- Issue #416 (`lane/feature_review/416`)
