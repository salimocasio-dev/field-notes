# Request: the shell passes the phone's voice to `ReviewModule`

## What I need

The phone's voice is the `PhoneVoice` contract in `coqui_contracts`, reached as `Services.phoneVoice`. What still has to land is `coqui_platform`'s implementation (`860-coqui-contracts-needs-coqui-platform-phone-voice.md`). This request builds on that one.

When it has landed, `coqui/app/lib/src/modules.dart` passes that voice's three functions to `ReviewModule`. The shell also passes that same one voice to `Services.phoneVoice` in `coqui/app/lib/src/app.dart`, so Repaso and Words share it and one text is said at a time. When the platform has no voice, both get `null` parameters.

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

The three parameters default to null: no voice. Until the platform's voice and this request have both landed, a word the course does not know plays only in ¿Qué significa?, and one with no meaning is not served in Repaso although Words counts it.

## Order and branch

- Order: #706 (review added words in Repaso)
- Branch: `lane/feature_review/706`
