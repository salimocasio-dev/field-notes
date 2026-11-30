# Request: Language layout extensions in coqui_wiring

## What I need

In `coqui/packages/core/coqui_wiring/`, exported from `lib/coqui_wiring.dart`:

```dart
extension LanguageLayout on Language {
  TextDirection get uiTextDirection;
  Locale get uiLocale;
}

extension LanguageDirectionLayout on LanguageDirection {
  TextDirection get uiTextDirection;
}
```

The values are the same as those of `LanguageUi` and `LanguageDirectionUi` in `coqui_ui/lib/src/speech_bubble.dart`:

- `LanguageDirectionLayout.uiTextDirection`: `LanguageDirection.rtl` gives `TextDirection.rtl`; anything else gives `TextDirection.ltr`.
- `LanguageLayout.uiTextDirection`: `direction.uiTextDirection`.
- `LanguageLayout.uiLocale`: `Locale(code)`.

The member names differ from `LanguageUi.textDirection` and `LanguageUi.locale` on purpose, so the two sets of extensions never clash while both exist.

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): `coqui_ui` will stop importing `coqui_contracts`, so its `LanguageUi` and `LanguageDirectionUi` extensions are deprecated and will be removed. The app, `feature_review` and `feature_story` call them and need somewhere else to get the same values. The requests that move them (`269-coqui-ui-needs-feature-review-script-inputs.md`, `269-coqui-ui-needs-feature-story-script-inputs.md`, `269-coqui-ui-needs-app-language-layout.md`) wait for this one, and so does the direction and locale half of `269-coqui-ui-needs-feature-speaking-script-inputs.md`.

## What I am using meanwhile

`LanguageUi` and `LanguageDirectionUi` stay in `coqui_ui` and behave as before. They are marked deprecated in their doc comments only (an `@Deprecated` annotation would make `flutter analyze` fail in the packages that still call them).

## Order and branch

- Order: 269 (`lane:coqui_ui`)
- Branch: `lane/coqui_ui/269`
