# Request: Read the story minutes of the learner's local day

## What I need

In `coqui/packages/features/feature_story/`, two places build "today" with `DateTime.fromMillisecondsSinceEpoch(clock.nowMs(), isUtc: true)` and pass it to `progress.minutesOn`:

- `lib/src/screen/story_screen.dart` (around line 853).
- `lib/src/screen/story_end.dart` (around line 140).

`minutesOn` reads only the year, month and day, and the store saves minutes under the learner's local date. Use the learner's local date instead, in both places, as `feature_profile/lib/src/me_data.dart` does (`_localDateAt`, then `DateTime.utc(y, m, d)`).

Add a test where the UTC date and the local date differ.

## Why

In Puerto Rico the UTC date is already tomorrow from 8 pm, so the story end screen reads the wrong day's minutes. This was so before #793. The new `minutesOn` documentation only made it plain.

## What I am using meanwhile

Nothing.

## Order and branch

#793, `contracts/793`.
