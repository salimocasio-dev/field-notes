# Request: feature_story passes the design-owned script inputs

## What I need

In `coqui/packages/features/feature_story/lib/src/screen/` (lines as on `origin/main` at `870a35bc`):

1. `story_mic.dart:269`: `NocheMic(language: widget.language, ...)` becomes `NocheMic.custom(micWords: widget.language.micWords, script: widget.language.script, textDirection: widget.language.uiTextDirection, locale: widget.language.uiLocale, a11yWords: widget.language.a11yWords, ...)`, with every other argument as it is.
2. Every call of `coqui_ui`'s `LanguageUi` (`.textDirection` and `.locale` on a `Language`) becomes `.uiTextDirection` and `.uiLocale`:
   - `story_screen.dart`: lines 318, 319, 333, 334, 358, 359, 370, 371, 1460
   - `story_end.dart`: lines 210, 211, 371, 372, 383, 384, 420, 421
   - `story_bubble.dart`: lines 90, 91, 142, 158, 159

Both need `LanguageLayout` from `269-coqui-ui-needs-coqui-wiring-language-layout.md` first (item 1 for its direction and locale).

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): "A request is filed in `coqui/requests/` for each feature that passes the old inputs, to switch in its own lane." The unnamed `NocheMic`, `LanguageUi` and `LanguageDirectionUi` are deprecated and are removed once these requests are closed.

## What I am using meanwhile

The old inputs stay and behave as before. They are marked deprecated in their doc comments only, so this feature keeps compiling and `flutter analyze` stays clean.

## Order and branch

- Order: 269 (`lane:coqui_ui`)
- Branch: `lane/coqui_ui/269`
