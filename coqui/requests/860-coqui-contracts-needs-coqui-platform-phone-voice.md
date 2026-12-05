# Request: implement `PhoneVoice` in the platform

## What I need

The web part has landed (order #873). `coqui_platform` exports `createPhoneVoice()`: on the web it is the browser's `speechSynthesis`, with offline voices only. On iOS and Android it returns null.

What is still needed is the phone's own text-to-speech on iOS and Android. It needs a third-party package or native code. The allowed table in `coqui/AGENTS.md` has none for this, so the package or native bridge must be approved first (builders may not add one).

The rules for that part are the same as on the web:

- Use only voices that run on the device. No network voice and no paid voice, ever.
- Voice choice: the exact locale first, else another offline voice of the same language. For `es-US`, a voice from the Americas (such as `es-MX` or `es-419`) comes before `es-ES`.
- The contract's rules hold: no member throws, no future fails, `speak` completes true only when the text was said to its end, and a new `speak` stops the one before it (that one completes false).
- The voice choice and the one-text-at-a-time rules are plain Dart in `coqui_platform` (`SynthesisPhoneVoice`). The phone part only needs to give it a `Synthesizer`.

## Why

Orders #701, #706 and #707: a word the learner added has no recording in the course, and the boards give it a speaker button with "Phone's voice" under it.

## What I am using meanwhile

On the web, `createPhoneVoice()` works. On iOS and Android it is null, so `Services.phoneVoice` is null and the screens hide the speaker for a word with no clip.

## Order and branch

- Order: #860 (web part: #873)
- Branch: `contracts/860`
