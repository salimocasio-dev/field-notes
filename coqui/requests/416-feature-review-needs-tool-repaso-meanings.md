## What I need

`coqui/tool/make_repaso.py` reads `historia/datos/significados.json` (format in #415: `{"v": 1, "palabras": {"<w>": {"en": "<meaning>", "no_juntas": ["<w>", ...]}}}`) when it exists, and writes on every word of `historia/datos/repaso.json` two keys, copied as they are:

- `en`: the word's meaning (a string), or `null` when the word has no entry.
- `no_juntas_en`: the entry's `no_juntas` (a list of words), or `[]`.

When the file does not exist, every word gets `en: null` and `no_juntas_en: []`. The tool fails when the file names a word that is not in `repaso.json`, when a `no_juntas` names a word that is not in `repaso.json`, or when a `no_juntas` is not symmetric (A lists B but B does not list A). `puntua` does not change: it keeps saying which of ¿Cuál? and ¿Qué oyes? score the word, and the app serves ¿Qué significa? from `en` alone. `test_all.sh` keeps checking that `repaso.json` is what the tool makes.

## Why

#416 (Repaso: build ¿Qué significa?): the game shows a word's English meaning as an answer choice and never offers two words whose meanings could be taken for each other. Page 15 (`docs/proyecto/15-repaso-juegos.md`), "The data".

## What I am using meanwhile

A fake `RepasoData` in the feature's tests with meanings set by hand.

## Order and branch

- Issue #416 (`lane/feature_review/416`)
