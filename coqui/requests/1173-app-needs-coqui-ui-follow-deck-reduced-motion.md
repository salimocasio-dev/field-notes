# app: NocheFollowDeck keeps its follow under reduced motion

## What I need

In `coqui/packages/core/coqui_ui/lib/src/noche_follow_deck.dart`, `_NocheFollowDeckState._controller` is created with `animationBehavior: AnimationBehavior.preserve`, as `NocheFollow` and the app shell's old tab follow did. With the default (`AnimationBehavior.normal`), when the platform's `disableAnimations` is on, Flutter shortens the controller's run to a few milliseconds, so the reduced-motion cross-fade (`followAfter` + `quick`, zero travel) snaps instead. A widget test in `coqui_ui` sets `FakeAccessibilityFeatures(disableAnimations: true)` and checks the current child's opacity is `NocheMotion.enter.transform(0.5)` at `followAfter + quick ~/ 2` (130 ms) and 1.0 at 200 ms.

## Why

Order 1173 moves `AppShell`'s tabs onto `NocheFollowDeck`. The app test `reduced motion cross-fades tabs in place with zero travel in followAfter + quick` (`coqui/app/test/shell_motion_test.dart`) fails on the deck: at 130 ms the tab's opacity is 1.0, not 0.877.

## What I am using meanwhile

Nothing: branch `lane/app/1173` is pushed and waits for this fix before its pull request; the app's reduced-motion test is kept as it is.

## Order and branch

Order 1173, branch `lane/app/1173`. Lane of the fix: `lane:coqui_ui`.
