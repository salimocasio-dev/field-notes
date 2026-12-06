# feature_words

Palabras.

- Kind: Flutter package.
- Replaces: the Palabras tab in app.html.
- One package is one lane. Branch: `lane/feature_words/<order number>`.
- Work orders: 21.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- The plan's row: contracts, wiring, ui.
- Coquí packages: `coqui_contracts`, `coqui_wiring`, `coqui_ui`.
- Third party: `material_ui` ^1.11.1.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/feature_words.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- It exports one thing: its module, `WordsModule` (boundary rule 4). Its id is `words`; `tab(s)` is the Palabras tab; `screenFor` answers `TabRoute('words')` with the same screen, `AddWordRoute()` with `AddWordSheet` when `progress.supportsAddedWords` is true (closing via `nav.back()`), and every other route with null.
- The Noche screen files under `lib/src/` are: `words_view.dart` (view model built from `Services.progress`, `Services.course`, and `Services.clock`), `words_tab.dart` (the tab), `word_sheet.dart` (the word detail sheet opened with `showNocheSheet`), `add_box.dart` (the add-word sheet), `word_lookup.dart` (what the add sheet finds for a typed word), `word_parts.dart` (shared sheet widgets), `clip_loop.dart` (one sound at a time in a sheet), `motion.dart` (motion timing and direction helpers), `wording.dart` (all screen wording), and `text_rules.dart` (`occurrences`, `wordTokens`, `sameLocalDate`, `comesBack`). The tab reads the store again after every save of it. Screen heading uses `CoquiLabels.words` (`Palabras`, or `lang.tabNames['words']`), and `Repaso` / `Hablar` come from `CoquiLabels`.
- Listening due counts (`listening.dueToday`, `buckets.today`, `hasReviewDue`) use `RepasoServing.dueTodayCount(atMs: now)` (picture-pair fallback when `repasoServing` is null); parked-later-today words are excluded from `dueToday` / `buckets.today` while the bottom line reads `<N> word(s) back later today`. `test/repaso_count_test.dart`, `test/counts_consistency_test.dart`.
- Any scheduled Listening word Repaso can't serve counts in no chart column, not in the chart total (`totalWords == buckets.total`), not in the due card, and not in the bottom line, sorting after dated rows. `ServingView.returnsInStory` finds an unfinished course story for the word while its user-facing row reads `"back in the Town"` in grey and its word sheet reads `"Comes back in the Town"`. Speaking is unchanged. `test/repaso_count_test.dart`.
- A word due later today (after now, on the same local calendar date) reads "back today" (grey until due now), counts in the Today column and due card, and enables `Start review` and the Listening due card (unless actively parked, in which case it is excluded from `dueToday` / `buckets.today` and the bottom line reads `<N> word(s) back later today` and never "Done for today"). The word sheet and word rows share day/week interval wording (`whenBackLine` / `comesBack`: today, tomorrow, N days, N weeks).
- Speaking list uses `progress.openForSpeaking`, and Speaking's bottom status line (`reviewDoneLineFor`) reflects Speaking so it never contradicts `"N words come back today"` with `"Done for today"`.
- Reading tab is hidden in A1 (`!tracksReading`, using `progress.a1Done`) and opens at A2+; `WordsSkill.reading` falls back to Listening in A1.
- `WordsTab` refreshes across local midnight via a local-midnight `Timer` plus `WidgetsBindingObserver` on `AppLifecycleState.resumed`.
- Mastery dots in `WordSheet` and stage bars in `WordsTab` include one-line legends (`stageDotsLegend` / `stageBarLegend`).
- When nothing is due today: no Practice; the bottom line says `Done for today · <N> back <when>` (or `Done for today` if none is scheduled ahead, or `Nothing to review yet` before Repaso has a word). Salim's override (Nov 30, 2026) of page 10's "Practice" line: practice ran the same games he had just finished and changed no schedule.
- The dev entry is `tool/dev_main.dart` (below); `web/` is there for it.

## Stable widget keys

Keep these keys stable as shell and integration test contracts:

- `Key('words-tab')` — root of `WordsTab`.
- `Key('words-add-pill')` — the "+ Add a word" header pill, shown only when `progress.supportsAddedWords` is true.
- `Key('words-due-card')` — the due-today summary card; on Listening, opens Repaso when Repaso has words due.
- `Key('words-due-count')` — due-today count in the summary card.
- `Key('words-review-button')` — the Start review button, shown only when Repaso has words due.
- `Key('words-review-done')` — the done line shown instead when nothing is due (no Practice).
- `ValueKey('word-row:<word>')` — each word row in the skill list.

Words tab copy assertions (due-words caption, "Start review" label, section headings, word detail sheets) are owned and verified in `feature_words/test/` rather than `app/test/`.

## Stand-ins

What this package carries because the shared packages do not have it. The requests for them are answered (the files in `coqui/requests/` are gone); these stay in the package.

- `NocheField` (`lib/src/word_parts.dart`): the text field of the add sheet and of the word sheet's meaning, a Material `TextField` set to the Noche look (56 high, `bar` ring, `text` ring when focused, radius 16). coqui_ui has no text field; `coquiTheme()` gives the standard density.
- The full sample course (`tool/make_dev_data.mjs`, `tool/dev_data/`): the whole of `historia/` behind `FakeCourseCatalog(fetch:)` and the seeds of `coqui/ref/pantallas/seeds/`, so that the dev entry shows every reference state. coqui_testing's sample course holds three stories.
- `DevPictures` and `DevClips` (`tool/dev_services.dart`): grey pictures with the real source's geometry and a clip player whose clips play for their own length, for the dev entry and the screenshots. `GateClips` (`test/support.dart`) is the player of the tests: its clips end when the test says.

The word sheet is not one of them: it opens with `showNocheSheet`, and its title (the word) stays in the sheet's own header while the big word scrolls.

## Add sheet and added words

Standing rules for the add sheet (`add_box.dart`), the word sheet of an added word (`word_sheet.dart`) and the notice (`words_tab.dart`). Page 10, "Added words in Repaso", has the behaviour; the boards are `docs/proyecto/noche/Noche-Palabra-Agregar` and `Noche-Palabra-Hoja`.

- The add sheet only adds words (`progress.addAddedWord`) and closes on add; goals already saved in `progress.added` remain untouched in storage. With a store that has no added words (`!supportsAddedWords`) the add pill is hidden and the sheet does not fall back to a goal form.
- The lookup is `lookUpWord` (`word_lookup.dart`), pure, run on every change of the field. The order is: the exact word (`addedWordKey`), then the same word without accents and marks, then a short first word set aside ("la casa" finds "casa"). The last two are suggestions, and "Use "<typed>" instead" sets `asTyped`. No list of Spanish articles, no Spanish in code. The course's own spelling is what gets added.
- A word is "already" there when it is in `progress.addedWords` or its record has Ear progress (`hasEarProgress`: the rule of the store's own scheduling). A record with only Mouth progress is not: adding it schedules its Ear. Adding never makes a second entry.
- An unknown word is only added with a meaning he typed; a known word brings the course's meaning, picture and sound, and the note names only those the course has. The sheet never says a word can appear in every game.
- The return line of a word ("Comes back today", "Comes back in the Town") is `earReturnLine` in `words_view.dart`, one function for the add sheet and the word sheet. A word that Repaso cannot serve never says it comes back today, and "in the Town" is said only for a word the course knows.
- After adding: the Listening tab shows, and the notice says "<word> is in Repaso. It comes back today." only when the rebuilt view has the word due today. Its row reads "added by you" with when it comes back; the Speaking tab keeps its own wording.
- A word he added shows "You added this", where it came from, its games ("Appears in", from `RepasoServing.gamesFor`) and "Remove from Repaso", which asks first. The meaning of a word the course does not know can be changed there (saved on Enter, on leaving the field and when the sheet closes); the meaning of a course word is the course's and is not editable.
- One sound at a time in a sheet (`ClipLoop`): the speaker and the "Heard in" buttons share it, a second touch stops it, closing stops it. A speaker whose clip cannot be made ready is hidden. A word with no clip of the course has no speaker until `coqui_contracts` has the phone's voice (there is a request for it).
- "Repaso" in any string is `CoquiLabels.review`. `NocheColors.right` is a token's name, not a layout word: the test lets it through (one use, `addedGood` in `word_parts.dart`).

## The dev entry and the screenshots

```
cd coqui/packages/features/feature_words
flutter run -d chrome -t tool/dev_main.dart --web-launch-url "/?state=curso"   # vacio, uno, curso, todo, nivel
flutter build web -t tool/dev_main.dart --no-web-resources-cdn
node tool/shots.mjs [--out <dir>] [--no-build] [--device android|iphone] [--only 030,038]
node tool/make_dev_data.mjs && dart format tool    # after a change in coqui/ref/pantallas/seeds/ or historia/
```

- `?state=` is the stored progress it starts in: a seed of `coqui/ref/pantallas/seeds/`, loaded through the fake store's `import`. The clock stands at 19 Nov 2026, 12:00 in Puerto Rico, as in the old pictures.
- The fakes are set up in `tool/dev_services.dart`: the whole course of `historia/` behind `FakeCourseCatalog(fetch:)`, a clip that plays for its length, grey pictures with the real source's geometry (see "Stand-ins").
- `tool/shots.mjs` takes each picture of `coqui/ref/pantallas/` that order 21 uses on both phones, drives the page through its accessibility tree, and writes the pictures, a side by side with each reference, and `pairs.json`.

## Run and test it alone

```
cd coqui/packages/features/feature_words
flutter test
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```

The dev entry lives in `tool/dev_main.dart`, not in `lib/` (`lib/` may not import `coqui_testing`). Page 12, section 7 says `lib/dev_main.dart`; the orchestrator changed that on Nov 19, 2026.

## Lines that apply

Quoted exactly from the pages. Where this file and a page differ, the page wins.

From 10-leer-y-repaso, "Rules that bind this (his)":

- No English in learning content: no gloss, no translated pages. One exception: a single word the learner taps shows its meaning (Salim, Nov 30: "otherwise there would be no reason to tap it"). Otherwise English only in menus, labels, the welcome, the stuck line.
- No self-report: no swipe-to-rate, no "I knew it". The app finds out by asking.
- Reading from day 1, not tracked until A2: reading writes no word record.
- Original pixel art; pictures must read with zero words known.
- Only the map is game-styled. Reading and review are calm screens (UI plan).
- Spanish text is shown exactly as recorded.

From 10-leer-y-repaso, "The tab":

- Top: the review card (as today, renamed "Repaso"): "N words today · about M min" and Start; when nothing is due: "Nothing due today" and "Practice" (asks his weakest heard words, schedule untouched, as now).
- Then words grouped by place, in story order. Each word is a card: its picture (pair words) or a plain tile (words with no picture), the word, and two small four-dot meters with labels "Ear" and "Mouth" (dots = stage 1 to 4). The word is always spelled (decided Nov 19 after the fresh read: the "?" before stage 2 read as a bug, and the books show every word written from day 1 anyway, so hiding it protected nothing).
- Tap a card: a word sheet opens: the big picture, the word, Ear and Mouth meters with the next return in English ("Comes back in 2 days"), and "Heard in" — up to five lines from stories he has played that contain the word, each with a play button (the story's own recording). Whether the sheet also shows the word's meaning is not decided.
- "Add a word or a goal" (updated Dec 2 — Salim: "a word added needs to be added to repaso dynamically."): a word and a goal are separate choices (`noche/Noche-Palabra-Agregar.dc.html`). Adding a word puts it straight into Repaso, due today, and the old "Material for it comes later." text is gone for words. Goals stay saved apart from words and never go into Repaso. See "Added words in Repaso (Dec 2)" below.

From 10-leer-y-repaso, "After the first fresh read (Nov 19)":

- Nothing is ever covered by the tab bar or the Mapa disc: lists, grid and sheets end clear of it.
- Palabras: one key line under the grid title: "Ear: you know it when you hear it. Mouth: you can say it."; a word with no picture is a plain tile with the word large (no empty picture box); the word sheet keeps the word in its header when scrolled; the word is bold inside its "Heard in" lines.

From 10-leer-y-repaso, "Not now (said so it is not invented)":

- Word-level karaoke or word audio (no word timing exists).
- Themes (dark/sepia), reading tracking, new recordings, new review item types beyond ¿Cuál?, pictures for the 28 words without a pair.

From 09-ui-plan, "Reading and review (Nov 19, v=39)":

- Palabras: the Repaso card, then every word he has met, by place, with its picture or a plain tile, and the Ear and Mouth meters (four dots each). A tap opens the word sheet: big picture, meters, when it comes back, "Heard in" with a play button on each line. "Add a word or a goal" saves the text and says material comes later.

From 03-requirements, "What the app is":

- Each language skill keeps its own retention value per word (missing a word while speaking counts against speaking only).
