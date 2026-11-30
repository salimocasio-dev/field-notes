# Request: feature_speaking builds the mic with NocheMic.custom

## What I need

In `coqui/packages/features/feature_speaking/lib/src/` (lines as on `origin/main` at `870a35bc`), the unnamed `NocheMic(language: ...)` becomes `NocheMic.custom(...)`:

1. `call_mic.dart:63` (`buildCallNocheMic`, the branch for every state but `CallState.connecting`; the other branch already uses `NocheMic.custom`).
2. `voice_test_screen.dart:286` (`_foot`).

In both, `language:` is replaced by these arguments, and every other argument stays as it is:

```dart
micWords: language.micWords,
script: language.script,
textDirection: language.uiTextDirection,
locale: language.uiLocale,
a11yWords: language.a11yWords,
```

`uiTextDirection` and `uiLocale` come from `269-coqui-ui-needs-coqui-wiring-language-layout.md`.

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): "A request is filed in `coqui/requests/` for each feature that passes the old inputs, to switch in its own lane." The unnamed `NocheMic` and `NocheMic.language` are deprecated and are removed once these requests are closed.

## What I am using meanwhile

The unnamed `NocheMic` stays and behaves as before. It is marked deprecated in its doc comment only, so this feature keeps compiling and `flutter analyze` stays clean.

## Order and branch

- Order: 269 (`lane:coqui_ui`)
- Branch: `lane/coqui_ui/269`
