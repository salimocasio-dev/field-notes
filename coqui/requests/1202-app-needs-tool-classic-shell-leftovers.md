## What I need

1. `coqui/tool/check_sitio.mjs` (this one breaks the browser check on its next run): the app no longer bundles preview content, so `assets/assets/previa/` is not in the build. Remove the preview allowance from `checkContent`:
   - lines 839 to 841: `const preview = ...` and the `!r.url.startsWith(preview)` part of the `unexpected` filter (no course content may be asked for inside the app at all).
   - line 842 to 843: the message "except the bundled preview".
   - line 845: `check(answered(`${preview}curso.json`), ...)` fails now (the overlay is not in the build); delete it.
   - lines 21 to 22 (header comment) and line 824 (comment) still describe the preview content.
2. Dead after this change, and harmless today (no break): `coqui/tool/make_previa.py` (writes to `coqui/app/assets/previa/`, now gone; `--check` still exits 0 with "the bundle is empty"), `coqui/tool/test/test_make_previa.py`, `coqui/tool/test/test_plan_tests.py:246-271,458` and `coqui/tool/plan_tests.py:98-115,437,474,521,592,621,638,703,753,782,857-859` (`run_previa_check`), `coqui/tool/test_all.sh:272,284-287`, and the "Preview content (previa)" section of `coqui/AGENTS.md` (line 277 on). Retire them when you choose to.
3. Nothing else under `coqui/tool/` or `.github/` points at the removed pieces: no `?perf=1` chip, `#/cuento`, `#/lugar` or `#/tab/map` expectation of the map or the story was found (`check_town_test.dart:91` only opens `#/tab/map` as the Town's other name, which still works).

## Why

The shell no longer opens the old map or the stories (story 1202). Its preview content (`previa.dart`) is deleted with them and the 86 files under `coqui/app/assets/previa/` are no longer bundled (the files stay in git for now), so `check_sitio.mjs` fails on "the preview overlay answers 200 from the build" in every browser run.

## What I am using meanwhile

Nothing: I could not run `check_sitio.mjs` on this Mac (Playwright is not installed), so I only ran its `--static-only` mode. The app's own tests and the build pass without the preview.

## Order and branch

Before or with the merge of `lane/app/1202`. No workflow runs `check_sitio.mjs` (it is run by hand), so it fails on the next manual browser run, not on the next site build.
