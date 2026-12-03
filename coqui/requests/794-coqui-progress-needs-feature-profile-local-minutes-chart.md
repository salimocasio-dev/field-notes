## What I need

Build the seven-day chart in `me_data.dart` from the device's local date of `services.clock.nowMs()`. Step dates by year, month, and day across DST. The chart can continue to pass `DateTime.utc(y, m, d)` labels to `minutesOn` using those local calendar fields. Use the same labels for the raw `minutosDia` fallback. Cover an evening west of UTC and a midnight east of UTC.

## Why

The production store logs minutes on the learner's local date. The chart still chooses the window using UTC today, which can make its last bar point to tomorrow or yesterday near local midnight.

## What I am using meanwhile

The progress package verifies that both `minutesOn` entry points honor the date fields of the chart's existing UTC-midnight labels. Profile owns the selection of the chart window and its fallback.

## Order and branch

#794, `lane/coqui_progress/794`.
