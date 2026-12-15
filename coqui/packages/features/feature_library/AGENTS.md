# feature_library

Biblioteca and the book reader (Leer).

- Kind: Flutter package.
- Replaces: the Biblioteca tab and the book reader in app.html (since Nov 23, 2026: stories made for his level and texts he adds, read as text).
- One package is one lane. Branch: `lane/feature_library/<order number>`.
- Work orders: 22.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- The plan's row: contracts, ui, wiring.
- Coquí packages: `coqui_contracts`, `coqui_ui`, `coqui_wiring`.
- Third party: `material_ui` ^1.11.1, `archive` ^4.7.1, `xml` ^7.1.0.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/feature_library.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- It holds one thing: `LibraryModule()` (a `FeatureModule`, boundary rule 4). Id `library`; its tab is Biblioteca (`ReadingHome`); `screenFor(BookRoute)` is the text reader (`TextReader`). Since the Biblioteca rewrite (Nov 23, 2026) the module takes no image address: story tiles render clean Noche book-cover cards without `PictureSource`, and the Videos shelf renders YouTube thumbnail cards.
- What is in `lib/src/`: `reading_home.dart` (the tab: bookcase with Reading now, Stories + locked/open new-story slot, Books, Videos shelf with `"All videos"` and YouTube thumbnail cards, `"Read ✓"` badges on finished items, and pinned Continue reading), `video_shelf.dart` (pure-Dart video shelf card model `LibraryVideoCard`, `LibraryVideoShelfData`, `LibraryVideoShelfSource`, and YouTube thumbnail URL helper — no playlist catalog or direct `video` storage reads), `text_reader.dart` (the reader with previous/next page arrows, `"Fin"` final page, silent reading timer, and `ReaderTexts`), `reader_page.dart` (the page view and word bubble overlay with `"Learn this word"`), `reader_model.dart` (`ReaderSettings`, `ReaderPalette`, `ReaderDocument`, `ReaderEarIndex`, `ReaderWordMeanings`), `reader_pagination.dart`, `reader_settings_sheet.dart`, `reader_word_keeper.dart` (pure-Dart single-sentence extractor and `ReaderWordKeeper` for `AddedWordSource.text`), `wording.dart` (single source of truth for Library English wording), `reading.dart` (words and lines of a text, `ReadingStore` with single-copy `BookFileStore` / KV chapter storage, `ReadingVocabulary`, the coverage rule), `story_generator.dart` (stories put together from the plots + `canWrite`), `motion.dart` (Library-specific motion constants and waits — the only file in this package allowed to call `NocheMotion.ms`), `reading_audio.dart` (the recordings a word or a line may play), `reading_assets.dart`, `book_coverage.dart`, `book_importer.dart`, `epub_parser.dart`, `docx_parser.dart`, `pdf_parser.dart`, `text_encodings.dart`, `web_page_parser.dart`, `web_page_screen.dart`, `entry_screen.dart`, `import_screen.dart`, `write_story_sheet.dart`, and `module.dart`.
- On `ReadingHome`, the Videos shelf reads `Services.videoShelf` (`VideoShelfSource?`, mapped via `LibraryVideoShelfData.fromContract`, falling back to `LibraryVideoShelfData.empty` with `"Nothing saved yet."` when `null`) and subscribes to `Services.videoShelf.changes` for live updates: it renders saved videos and populated playlists (or level-matched suggested playlists when nothing is saved) as YouTube thumbnail cards while filtering out unpopulated 0-video playlists, its `"All videos"` button (`Key('library-videos-entry')`) opens `const VideosRoute()`, and tapping a card opens `VideoRoute` (or `const VideosRoute()` when a playlist has no queued video id yet). The `"YouTube video"` tile in the importer also goes to `const VideosRoute()`. `feature_video` owns link pasting, player, playlists, suggestions, storage, and transcripts; `feature_library` never imports `feature_video`, duplicates its playlist catalog, or reads its storage directly.
- The course shelf of order 22 (each story with Listen and Read) and the picture book reader are gone: the map replays the stories. `BookRoute(id)` of a course book still opens, as its lines in text, without pictures. A text that is not there says so in one line; its X goes back.

## Standing shell & integration keys (do not rename or remove)

These keys are part of the shell/integration contract (folded from request #261) and must remain stable across refactors:

- `ValueKey('book:${route.id}')` on `TextReader` returned by `LibraryModule.screenFor(BookRoute)` (`lib/src/module.dart`)
- `Key('library-home')` on the `ReadingHome` shelf root (`lib/src/reading_home.dart`)
- `Key('library-write-story')` on the **open** new-story slot in `ReadingHome` (`lib/src/reading_home.dart`) — omitted while the slot is locked
- `ValueKey('library-book:<id>')` on each shelf item (story or book) in `ReadingHome` (`lib/src/reading_home.dart`)
- `Key('library-videos-entry')` on the Videos shelf entry in `ReadingHome` (`lib/src/reading_home.dart`)
- `Key('reader-close-button')` on the reader back/close button (`lib/src/text_reader.dart`)
- `Key('reader-page-counter')` on the reader page counter (`lib/src/text_reader.dart`)

## How Biblioteca works

- A story is made on the phone, never over the network: `assets/story_plots.json` holds reviewed plots whose beats each have alternatives; every combination is a draft. A draft is offered only when it meets unique-word coverage (at least 98% of unique words known, or at least 90% when introducing 1–3 unique new target words in a short story; ear stage 3 or above, covering review-confirmed, Level Check placed, and mastered words), with at most 3 unique new words, each said at least twice. Words due for review come first; practice words he asks for must be in it. A story already on his shelf is not offered again. The plots are few (4 plots, 40 drafts): `StoryGenerator.canWrite` checks whether an unprompted story exists, and when it is false the new-story slot on the shelf stays locked and non-interactive (`"Come back when you learn more words."`).
- He can paste a text with a title or import EPUB, DOCX, PDF, TXT, or web pages. Generated and added texts are kept in the feature's own storage space, `Services.storage('biblioteca')` (`texts`, and `place:<id>` for the page he is on and the words met) and `Services.bookFiles` (`BookFileStore`) when available. When `BookFileStore` is present, chaptered books store one JSON payload (`chapters` plus `body` only if it differs from `joinChapterParagraphs(chapters)`) in `BookFileStore` with `bodyFile: true, chaptersFile: true` in `texts` and nothing in `body:<id>` or `chapters:<id>`; without `BookFileStore`, `chapters:<id>` is written and `body:<id>` is omitted whenever `body == joinChapterParagraphs(chapters)`. Removing a book deletes from `BookFileStore` without swallowing errors (restoring `texts` if file deletion fails so the remove sheet keeps open with `LibraryWording.removeFailed`). The reader settings live in `Services.storage('leer')` (`settings`, falling back to legacy `tam`), with Literata, Atkinson, and Lexend (`NocheType.bookBodyLexend`) all enabled.
- Mixed PDFs that have both selectable text pages and scanned pages when no `ScannedPageReader` is available still import the text pages and record `skippedScannedPages` so `ImportScreen` shows a calm skipped-pages warning.
- The reader shows each word's ear stage by its colour. Tapping a word plays that word's own recording only (never a sentence in its place) and opens a bubble with its meaning and a `"Learn this word"` action (`ProgressStore.addAddedWord` with `AddedWordSource.text` and only the single tapped sentence; prompts for an English meaning in a sheet if the course has none). A line with a recording has a speaker; Listen playback skips any single failed/missing clip without crediting it and continues to the remaining sentences. A recording heard to its end counts as hearing those words (`progress.heard`); a failed or muted play does not. Silent reading time on active text pages is counted via `progress.addLearningMinutes` (adding minutes without marking a streak day) with a per-page idle cap (`TextReader.silentPageIdleCapMs`), paused while backgrounded, on `"Fin"`, or during audio playback (never double-counting audio or crediting muted/preload time).
- The count of words met in reading is kept only with a verified level of A2 or more in `ProgressStore.levelResult['cefr']`; reading to the end (`progress.markRead`), the page he is on, and whether he finished the book on the shelf are kept for everyone.
- Turning past the last page (via the footer Next arrow, a swipe, an edge tap, or the `"Finish book"` action) enters the `"Fin"` final page (with `"Library"` and `"Read again"` buttons) and marks the book finished on the shelf at once, whatever his level: it leaves Reading now and Continue reading, and shows a `"Read ✓"` badge (`Key('library-read-badge:<id>')`) on the shelf item. `ReadingStore.place` returns a saved place from the moment `savePlace` is called, before the write lands, and `ReadingStore.changes` tells the shelf to redraw. Reopening a finished book preserves `finished: true` and `"Read ✓"` (restarting from page 1 when reopened from its final page).
- `assets/story_plots.json` is content kept in this package until it has a place in the course data (boundary rule 8).

## Run and test it alone

```
cd coqui/packages/features/feature_library
flutter test
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```

The dev entry lives in `tool/dev_main.dart`, not in `lib/` (`lib/` may not import `coqui_testing`): `flutter run -d chrome -t tool/dev_main.dart` in `coqui/packages/features/feature_library`. Its address parameters (`seed`, `screen`, `book`, `speed`, `big`, `tab`, `content=real`) are listed at its head; on `seed=curso` every word of the plots is known, so a story can be made, and `seed=vacio` is a learner with no ear records. Page 12, section 7 says `lib/dev_main.dart`; the orchestrator changed that on Nov 19, 2026.

## Lines that apply

Quoted exactly from the pages. Where this file and a page differ, the page wins, except for the shelf and the book: the sections on them below describe Biblioteca before its rewrite of Nov 23, 2026, which he chose; "How Biblioteca works" above is what is built.

From 10-leer-y-repaso, "Rules that bind this (his)":

- No English in learning content: no gloss, no translated pages. One exception: a single word the learner taps shows its meaning (Salim, Nov 30: "otherwise there would be no reason to tap it"). Otherwise English only in menus, labels, the welcome, the stuck line.
- No self-report: no swipe-to-rate, no "I knew it". The app finds out by asking.
- Reading from day 1, not tracked until A2: reading writes no word record.
- Original pixel art; pictures must read with zero words known.
- Only the map is game-styled. Reading and review are calm screens (UI plan).
- Spanish text is shown exactly as recorded.

From 10-leer-y-repaso, "The shelf (Biblioteca tab)":

- Per place (h2 = place name), one row per story he has played: a small cover picture (its first page), the title, and two buttons: Listen (the story straight through, as "Otra vez" today) and Read (opens the book). A small check after a book has been read to its last page (completion only; no word record).
- The Escuchar picture stories and routines of a finished place appear the same way.
- Nothing he cannot open yet is listed; one grey line counts them (as today).

From 10-leer-y-repaso, "The book":

- Full screen, calm (the lesson frame: close X top left, a thin page-progress bar, text size button top right, tab bar hidden). Close returns to the shelf.
- One page at a time: the picture on top (whole-number scaled, the scene as it was at that moment of the story), up to three lines of text below, large type (20 px, 30 px line height; a text-size button toggles 20 / 24 px and is remembered).
- The speaker shows as it is in the text (the recording says "Abuela dice: …"); the coquí's lines carry a small "Coquí" label as today.
- Opening a page plays its lines in order; the line playing is lit (line level, not word level: Puerto Rican speech drops sounds the spelling keeps). Then it waits. He can tap any line to hear it again. Next / back: big arrow buttons at the bottom and a swipe; no auto-advance. The last page ends with "Otra vez" (read again) and "Biblioteca".
- Tapping a word that has a picture (the 128 words with a ¿Cuál? pair, matched on the normalised word, multi-word words as phrases): a small card pops over the page with that word's picture (its "sí" picture) and the word; every place the word occurs on the page is underlined for a moment; the card closes on any tap. Other words: the tap plays the line. Any tapped word should also show its meaning (Salim, Nov 30); not built yet, and where meanings come from is not decided.
- Audio loads per page (the page's clips and the next page's), not the whole story.

From 10-leer-y-repaso, "After the first fresh read (Nov 19)":

- Nothing is ever covered by the tab bar or the Mapa disc: lists, grid and sheets end clear of it.
- Book: the line playing is lit on every page; each line has a small speaker icon (tap to hear it again); words with a picture carry a faint dotted underline; a page count "3 / 9" beside the progress bar; the last page says "Fin" above its buttons, both buttons in the app's green style (no blue), "Otra vez" with a replay icon.
- Shelf: the Read button has a book icon; a read book shows "Read ✓" in place of a bare check.

From 10-leer-y-repaso, "After the beginner review of the books (Nov 19)":

- Then the same kind of fresh beginner review again, on all books. A book whose verdict is not "reads well" gets no Read button (Listen only) until its own overrides fix it; the shelf shows only books that read well. Overrides are listed in the tool, per story, never by hand in the JSON.

From 10-leer-y-repaso, "What goes in a book (the text)":

- Routines (Haz esto) get no book: all their lines are commands. On the shelf they have Listen only.

From 10-leer-y-repaso, "Not now (said so it is not invented)":

- Word-level karaoke or word audio (no word timing exists).
- Themes (dark/sepia), reading tracking, new recordings, new review item types beyond ¿Cuál?, pictures for the 28 words without a pair.

From 09-ui-plan, "Where the build differs from the doc, and why (told to him in one line each)":

- The translation tooltip in reading was left out as if Salim had banned translation. He had not (Nov 30), so it is no longer ruled out. Not built yet; its design is not decided.

From 09-ui-plan, "Reading and review (Nov 19, v=39)":

- Biblioteca: per place, one row for each story he has played: a cover (the book's first page), the title, Listen and Read. "Read ✓" once the book was read to its last page. Read shows only for a book that read well (22 of 43 now); the other 21 show Listen only until their own fixes. Routines (Haz esto) show Listen only.
- The book: full screen on calm dark grey, the tab bar hidden. One page at a time: the picture (whole-number scaled), up to three lines, 20 px type (24 px on the text-size button). The line playing is lit; each line has a speaker icon and plays again on a tap. Words with a picture have a dotted underline; a tap shows the word's picture. Page count "3 / 9". Next and back by arrows or swipe, no auto-advance. The last page says "Fin" with "Otra vez" and "Biblioteca", both green.

From 03-requirements, "The app structure":

- Reading on day 1: "Yes it includes everything. What changes its what's tracked. Reading gets no tracking until A2."
