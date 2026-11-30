# Request: the final step, coqui_ui depends on no Coquí package

## What I need

Once the five requests below are closed:

- `269-coqui-ui-needs-coqui-wiring-language-layout.md`
- `269-coqui-ui-needs-feature-review-script-inputs.md`
- `269-coqui-ui-needs-feature-speaking-script-inputs.md`
- `269-coqui-ui-needs-feature-story-script-inputs.md`
- `269-coqui-ui-needs-app-language-layout.md`

ONE orchestrator branch (it touches several packages and `coqui/tool/check_boundaries.dart`, a CODEOWNERS path, so Salim approves it) does all of this:

1. `coqui/tool/check_boundaries.dart`: `coqui_ui`'s workspace dependencies become `{}`, and the check fails if `coqui_ui` imports any `coqui_*` or `feature_*` package.
2. `coqui/tool/check_boundaries.dart`: `coqui_wiring` may depend on `coqui_ui`.
3. `coqui_wiring`: `PixelView` attaches to `coqui_ui`'s `PressScaleLock` instead of `PressablePixelScope`, and `PressablePixelScope` is removed (its export in `lib/coqui_wiring.dart` and its tests in `test/pixel_view_test.dart` with it).
4. `coqui_ui`: drops `coqui_contracts` and `coqui_wiring` from `pubspec.yaml` and removes the deprecated inputs: `WordTile.language`, `LessonSpeechBubble.language`, `LanguageUi`, `LanguageDirectionUi` and the unnamed `NocheMic` (with `NocheMic.language`). `Pressable` stops providing `PressablePixelScope`.

Files of `coqui_ui` outside `lib/` that import those two packages today, and so change in the same branch:

- `coqui_contracts`: `tool/dev_main.dart`, `tool/gallery/lesson_direction.dart`, `tool/gallery/noche_mic.dart`, `test/direction_test.dart`, `test/noche_mic_test.dart`, `test/script_inputs_test.dart` (its parity tests compare with the removed inputs).
- `coqui_wiring`: `tool/gallery/lesson_direction.dart`, `test/direction_test.dart`, `test/noche_motion_test.dart`.

Why one branch and not one per lane: today `coqui_ui` depends on `coqui_wiring`, and this step makes `coqui_wiring` depend on `coqui_ui`. Done lane by lane, `coqui_ui` and `coqui_wiring` would be a dependency cycle in between: `PixelView` cannot move to `PressScaleLock` until `coqui_wiring` depends on `coqui_ui`, and `coqui_ui` cannot stop depending on `coqui_wiring` until `PixelView` has moved, because `Pressable` has to go on providing `PressablePixelScope` while `PixelView` looks it up.

## Why

Order 269 (`coqui_ui: no imports from other Coquí packages`): "Once the requests are closed, a follow-up story removes the old inputs and drops `coqui_contracts` from `coqui_ui/pubspec.yaml`" and "`coqui/tool/check_boundaries.dart` then fails if `coqui_ui` imports any `coqui_*` or `feature_*` package."

## What I am using meanwhile

`coqui_ui` keeps both dependencies. The old inputs stay and behave as before (`WordTile.language` and `LessonSpeechBubble.language` annotated `@Deprecated`, the rest deprecated in their doc comments). `Pressable` provides both `PressScaleLock` and `PressablePixelScope`, and either one stops the press scale.

## Order and branch

- Order: 269 (`lane:coqui_ui`)
- Branch: `lane/coqui_ui/269`
