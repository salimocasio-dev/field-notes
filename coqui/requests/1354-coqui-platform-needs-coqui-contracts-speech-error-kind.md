# Request: speech error kinds in the contract, so features stop treating every error as "no microphone"

## What I need
`coqui_contracts` gives `SpeechResult` a read-only `SpeechErrorKind kind` (default read from `error`), with the kinds and rules `coqui_platform` now has in `lib/src/speech/plugin_errors.dart`: `none`, `noSpeech`, `cancelled`, `interrupted`, `captureTimeout`, `resultTimeout`, `network`, `offline`, `audioCapture`, `permissionDenied`, `serviceUnavailable`, `languageUnsupported`, `other`; `disablesSession` true only for `permissionDenied`, `serviceUnavailable`, `languageUnsupported`; `retryable` true for `interrupted`, `captureTimeout`, `resultTimeout`, `network`, `offline`, `audioCapture`. `coqui_platform` then drops its local `ClassifiedSpeechResult` subclass for the contract field.

Then, one story per feature lane, each consumer reads the kind instead of its own error-name list:
- `feature_town` (`room_speech_turn.dart`): only a `disablesSession` kind sets `speechUnavailableThisSession`; a `retryable` kind returns the mic to ready with a short "try again" line and the touch choice kept, never the session latch (Build 30 audit M5, Carbon P0-4: one "network" or one 12 s capture timeout still turns the Town's mic off for the session at the feature level).
- `feature_review` (`repaso_session.dart`), `feature_speaking` (`voice_test_controller.dart`), `feature_check` (`exam_speaking_runner.dart`, `speaking_runner_screen.dart`): their own copies of the old five-name NODISP list include "network" and/or "audio-capture"; read `disablesSession` instead.

## Why
Order #1354 ("Separate explicit cancel, temporary interruption, capture timeout, transient 'network', single-turn 'audio-capture', permission denial, offline, and unsupported locale"; "Never permanently disable speech for the entire session on a single transient 'network' or 'audio-capture' failure"). The platform no longer latches on those, but features see only `SpeechResult.error`, whose names stay the Web Speech ones for compatibility, so they cannot tell a cancel from an interruption or a capture timeout from a failed microphone.

## What I am using meanwhile
Every result of `createSpeechListener()` is a `ClassifiedSpeechResult` (a `SpeechResult` subclass, exported from `coqui_platform` with `SpeechErrorKind`, `classifySpeechError` and `speechErrorKindOf`), readable by `app`. Features keep reading `error` as before; nothing they see changed.

## Order and branch
Order `#1354`, branch `lane/coqui_platform/1354`.
