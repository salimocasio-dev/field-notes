# Request: implement `PhoneVoice` in the platform

## What I need

An implementation of `PhoneVoice` (`coqui_contracts`, `lib/src/phone_voice.dart`), exposed to the shell in the way `filePicker` and `webPages` are, so `coqui/app/lib/src/app.dart` can pass it to `Services.phoneVoice`.

- Web: the browser's `speechSynthesis` through `package:web`. Use only voices with `localService == true` (offline). Keep the voice list fresh by refreshing it on `voiceschanged`. `canSpeak` answers from that list at once, and is false until the list is known.
- iOS and Android: the phone's own text-to-speech.
- Voice choice: the exact locale first, else another offline voice of the same language. For `es-US`, a voice from the Americas (such as `es-MX` or `es-419`) comes before `es-ES`.
- No network voice and no paid voice, ever.
- The contract's rules hold: no member throws, no future fails, `speak` completes true only when the text was said to its end, and a new `speak` stops the one before it (that one completes false).

The phone part needs a third-party package or native code. The allowed table in `coqui/AGENTS.md` has none for this, so the package must be approved first (builders may not add one). The web part does not need it.

## Why

Orders #701, #706 and #707: a word the learner added has no recording in the course, and the boards give it a speaker button with "Phone's voice" under it.

## What I am using meanwhile

Nothing. `Services.phoneVoice` is null, so the screens hide the speaker for a word with no clip.

## Order and branch

- Order: #860
- Branch: `contracts/860`
