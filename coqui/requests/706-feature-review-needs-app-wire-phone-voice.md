# Request: the shell passes the phone's voice to `ReviewModule`

## What I need

The phone's voice is asked for in `707-feature-words-needs-coqui-contracts-phone-voice.md`: a contracts capability, implemented by `coqui_platform` and reached from `Services`. This request builds on that one.

When it has landed, `coqui/app/lib/src/modules.dart` passes that capability's three functions to `ReviewModule`:

```dart
ReviewModule(
  imageUrl: bookImageUrl,
  speakText: voice.speak, // Future<bool> Function(String text, {required String locale})
  stopSpeaking: voice.stop, // Future<void> Function()
  canSpeakText: voice.canSpeak, // bool Function(String locale)
)
```

What Repaso needs of that voice:

- It runs on the device and is free.
- `speak` completes `true` when the text was said to its end, and `false` when it was stopped or could not be said. A stopped `speak` must still complete.
- `canSpeak` says at once, synchronously, whether a voice exists for the locale.

## Why

Story #706: a word the course does not know is said by the phone's voice. A feature does not reach the platform; the shell wires it.

## What I am using meanwhile

The three parameters default to null: no voice. Until the #707 request and this one have both landed, a word the course does not know plays only in ¿Qué significa?, and one with no meaning is not served in Repaso although Words counts it.

## Order and branch

- Order: #706 (review added words in Repaso)
- Branch: `lane/feature_review/706`
