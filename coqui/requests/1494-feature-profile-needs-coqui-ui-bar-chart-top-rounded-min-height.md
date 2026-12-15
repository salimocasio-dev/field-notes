# feature_profile needs coqui_ui: top-rounded min-height bar chart

## What I need

Update `NocheBarChart` in `coqui_ui` (`coqui/packages/core/coqui_ui/lib/src/noche_data.dart`) so that:

- Bars use top-only rounded corners (`BorderRadius.vertical(top: Radius.circular(8))`) and sit flat on the baseline instead of `BorderRadius.circular(8)`.
- Positive non-zero bar values enforce a minimum rendered height (`>= 12 px`, e.g. when `12 min` is plotted against a `120 min` goal or `180 min` max) so short bars never collapse into a thin rounded cap.
- Growth animation scales the bar container height from the bottom baseline (`AlignmentDirectional.bottomCenter`) rather than clipping a `BorderRadius.circular(8)` box with `_BarGrowClipper`, which currently leaves only a bottom-rounded 5 px cap visible at low fractions.

## Why

Issue `#1494` fixes an inverted bottom-rounded 5 px cap on `YoScreen`'s 7-day study minutes chart (`12 min` against a `120 min` daily goal). `lane:feature_profile` cannot edit `coqui_ui` directly (`lane:design`).

## What I am using meanwhile

`feature_profile` uses a local `MeStudyBarChart` widget in `coqui/packages/features/feature_profile/lib/src/study_bar_chart.dart` with `defaultMinBarHeight = 12.0`, `defaultBarTopRadius = 8.0`, and bottom-aligned height animation. Once `NocheBarChart` supports these behaviors, `feature_profile` can switch back to `NocheBarChart`.

## Order and branch

Order 1494, branch `lane/feature_profile/1494`.
