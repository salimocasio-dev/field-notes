# 767: content needs feature_check: prompt echo guard

## What I need

In `lib/src/logic/check_scoring.dart`:

- `scoreSpeakingItem` should give almost nothing when the transcript just repeats the question, the chosen card's text or the passage. `scoreWritingTask` already does this for the passage (it returns 0.05).
- `scoreWritingTask` should treat a copy of `task.instructions` the same way.
- A normal answer that reuses some words of the question must still score well.

## Why

I measured this on the real form with the real scorer. The four A1 questions repeated back score 0.965, 0.909, 0.831 and 0.853. Speaking prompts repeated back score between 0.55 and 0.965. Writing instructions copied back score 0.574 (Task 1) and 0.403 (Task 2).

Salim's rule is that placement follows how the learner did (#687). A learner who reads the question aloud should not get a high level. This is needed before #696 opens the level check in the app.

## What I am using meanwhile

Nothing. The scorer is as it is on main.

## Order and branch

- Story: #767, needed by #696
- Branch: `lane/content/767`
