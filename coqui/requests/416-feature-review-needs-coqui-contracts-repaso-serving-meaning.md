## What I need

Add `¿Qué significa?` servability to `RepasoServing` in `coqui_contracts/lib/src/repaso.dart`:

1. `List<RepasoWord> meaningWrongChoices(RepasoWord target)`: met words other than `target` with non-empty trimmed `meaning`, not in `target.apart` / `m.apart` / `target.meaningApart` / `m.meaningApart`, and with a different trimmed lowercase meaning from `target`.
2. `bool canServeMeaning(RepasoWord w)`: true when `w.solo` is non-empty, `w.meaning` is non-empty, `w.word.trim().toLowerCase() != w.meaning!.trim().toLowerCase()` (skips exact-spelling cognates `no` -> "no" and `chocolate` -> "chocolate" in written-meaning mode), and `meaningWrongChoices(w)` contains at least one mutually fair pair `(a, b)` (not in each other's `apart` or `meaningApart`, distinct trimmed lowercase meanings).
3. Update `RepasoServing.servable(RepasoWord w)` to return `cualLines(w).isNotEmpty || w.sentences.any((k) => _hearable(w, data.sentences[k])) || canServeMeaning(w)`.

## Why

Issue #416 ("Also (from the #417 reviews)") requires one shared servability check everywhere the session's word count is shown (Map, Palabras, StoryEnd, Repaso) so words with only a meaning and solo clip (e.g. `¿de qué color?`, `hace calor`) are dropped or counted before the cap the same way everywhere.

## What I am using meanwhile

One shared `canServeMeaning(RepasoWord)` + `meaningWrongChoices(RepasoWord)` check on `RepasoPlanner` in `feature_review`, used by `servable`, `scoredKinds`, and `sessionWords`.

## Order and branch

- Issue #416 (`lane/feature_review/416`)
