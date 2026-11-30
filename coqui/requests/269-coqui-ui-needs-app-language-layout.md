# Request: the shell takes the text direction from coqui_wiring

## What I need

In `coqui/app/lib/src/shell.dart` (lines as on `origin/main` at `870a35bc`), after `269-coqui-ui-needs-coqui-wiring-language-layout.md` lands: `language.textDirection` (`coqui_ui`'s `LanguageUi`) becomes `language.uiTextDirection` at lines 591, 755 and 779.

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): `LanguageUi` is deprecated and is removed once these requests are closed.

## What I am using meanwhile

`LanguageUi` stays in `coqui_ui` and behaves as before. It is marked deprecated in its doc comment only, so the app keeps compiling and `flutter analyze` stays clean.

## Order and branch

- Order: 269 (`lane:coqui_ui`)
- Branch: `lane/coqui_ui/269`
