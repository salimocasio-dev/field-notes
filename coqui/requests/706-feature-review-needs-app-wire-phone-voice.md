# Request: the shell passes the phone's voice to `ReviewModule`

## What I need

`coqui/app/lib/src/modules.dart` passes the voice of `coqui_platform` (`706-feature-review-needs-coqui-platform-phone-voice.md`) to `ReviewModule`:

```dart
ReviewModule(
  imageUrl: bookImageUrl,
  speakText: voice.speak, // Future<bool> Function(String text, {required String locale})
  stopSpeaking: voice.stop, // Future<void> Function()
  canSpeakText: voice.canSpeak, // bool Function(String locale)
)
```

## Why

Story #706: a word the course does not know is said by the phone's voice. A feature does not reach the platform; the shell wires it.

## What I am using meanwhile

The three parameters default to null: no voice. Until this request and the platform one have both landed, a word the course does not know plays only in ¿Qué significa?, and one with no meaning is not served in Repaso although Words counts it.

## Order and branch

- Order: #706 (review added words in Repaso)
- Branch: `lane/feature_review/706`
