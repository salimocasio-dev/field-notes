# Request: the phone's own voice (text to speech) in `coqui_platform`

## What I need

A text-to-speech voice that runs on the device and is free: web `speechSynthesis`, Android `TextToSpeech`, iOS `AVSpeechSynthesizer`. No paid service, no network service.

- `Future<bool> speak(String text, {required String locale})`: says `text` in `locale` (the course's recogniser locale, e.g. `es-US`). Completes `true` when it was said to its end, `false` when it was stopped or could not be said.
- `Future<void> stop()`: stops the voice. A `speak` that is stopped must still complete (with `false`).
- `bool canSpeak(String locale)`: whether the device has a voice for `locale`, answered at once.

`feature_words` (the word sheet) wants the same voice, so `Services` (`coqui_wiring`) may be the place to carry it, rather than each feature's module.

## Why

Story #706: a word the learner adds that the course does not know has no recording. It goes into Repaso "with a meaning the learner types and the phone's voice" and plays in ¿Qué oyes?, Parejas and Dilo with that voice (`docs/proyecto/10-leer-y-repaso.md`, "Added words in Repaso (Dec 2)"). A feature may not add a plugin.

## What I am using meanwhile

`ReviewModule` takes the three as optional functions (`speakText`, `stopSpeaking`, `canSpeakText`); nothing passes them yet, so there is no voice. `feature_review/lib/src/logic/phone_voice.dart` routes spoken clip ids to them and gives up on a voice that never completes. Until a voice is wired, a word the course does not know plays only in ¿Qué significa?, and one with no meaning is not served.

## Order and branch

- Order: #706 (review added words in Repaso)
- Branch: `lane/feature_review/706`
