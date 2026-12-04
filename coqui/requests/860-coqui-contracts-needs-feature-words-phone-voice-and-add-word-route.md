# Request: the add-word route and the phone's voice in Words

## What I need

In `feature_words`:

- `WordsModule.screenFor` (`lib/src/module.dart`) answers `AddWordRoute()` with the Words tab's add sheet already open (`AddBoxSheetBody`, today opened by `_openAddBox` in `lib/src/words_tab.dart`). Closing it leaves with `nav.back()`.
- The add sheet and the word sheet show the speaker, with "Phone's voice" under it, for a word with no clip when `Services.phoneVoice?.canSpeak(course.language.recognitionLocale)` is true. When it is false or null, no speaker. The voice stops when the sheet closes. A muted learner (`ClipPlayer.muted`) does not hear it: the screen does not call `speak`.

Boards: `docs/proyecto/noche/Noche-Palabra-Agregar.dc.html` and `docs/proyecto/noche/Noche-Palabra-Hoja.dc.html`.

## Why

Orders #701, #706 and #707: a word the course has no recording for needs a voice, and Repaso's "Add a word" needs a screen to go to.

## What I am using meanwhile

No screen answers `AddWordRoute()`, so going there logs "No screen registered" and stays put. A word with no clip shows no speaker.

## Order and branch

- Order: #860
- Branch: `contracts/860`
