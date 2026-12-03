## What I need

Build the seven-day chart in `me_data.dart` from the local date of `services.clock.nowMs()`. Step dates by year, month, and day across DST. Query `minutesOn` with local date instants and use the same civil date labels for the raw `minutosDia` fallback. Cover an evening west of UTC and a midnight east of UTC.

## Why

The production store logs minutes on the learner's local date. A chart that queries UTC midnight can display the previous day's minutes in today's bar.

## What I am using meanwhile

The progress package verifies instant-based lookups and the local rolling window. Profile owns the chart and its fallback.

## Order and branch

#794, `lane/coqui_progress/794`.
