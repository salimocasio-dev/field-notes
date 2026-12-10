# feature_town needs coqui_wiring PixelView non-blocking semantics

## What I need

Allow `PixelView` in `coqui_wiring` (`lib/src/pixel_view.dart`) to expose a non-blocking `Semantics` configuration (such as `hitTestBehavior: SemanticsHitTestBehavior.transparent` / `excludeFromSemantics` support when `onTapPixel == null` or when a decorative image label is supplied) so Flutter Web accessibility trees do not create an interactive semantics node covering the full canvas and intercepting pointer taps.

## Why

When Flutter Web accessibility is enabled (or when a screen reader / Playwright semantics tree is active), `PixelView`'s `Semantics(image: true, label: widget.semanticLabel, ...)` combined with `GestureDetector` inside `PixelView` can block underlying DOM pointer events or swallow stage taps. In `feature_town`, `RoomStageView` needs non-blocking descriptive semantics on the room stage without wrapping `PixelView` in an interactive or pointer-blocking semantics node.

## What I am using meanwhile

In `feature_town` (`lib/src/room/room_stage_view.dart`), `RoomStageView` wraps the outer stage in `Semantics(container: true, hitTestBehavior: SemanticsHitTestBehavior.transparent, label: statusSemantic)` with zero `button: true` or `onTap`, passes `onTapPixel: null` and `semanticLabel: null` to `PixelView`, wraps `PixelView` in `ExcludeSemantics`, and handles pixel taps via an outer `GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTapUp: ...)`. `RoomStagePan` also sets `excludeFromSemantics: true` on its `GestureDetector`.

## Order and branch

Issue #1305 on branch `lane/feature_town/1305`.
