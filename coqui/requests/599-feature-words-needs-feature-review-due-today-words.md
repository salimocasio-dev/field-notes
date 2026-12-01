## What I need

When `feature_review` opens `ReviewRoute()` and `progress.due(Skill.ear)` is empty, also check for (or align with) Repaso-servable Ear words due later on the same local calendar date (such as missed words scheduled 10 minutes ahead by `coqui_progress`), so tapping `Start review` or the due card right after missing words reviews those due-today words instead of falling back to practice (see also #603).

## Why

Story #599 requires that when the Words tab shows words due today (including missed words coming back in 10 minutes), both the `Start review` button and the due card open Repaso. Right now `RepasoPlan.sessionWords()` only reads `progress.due(Skill.ear)` (`due <= nowMs`), so opening Repaso within 10 minutes of a miss still enters practice mode.

## What I am using meanwhile

`WordsTab` navigates to `const ReviewRoute()` from both `Key('words-review-button')` and `Key('words-due-card')` whenever `WordsView.hasReviewDue` (`listening.dueToday > 0`) is true.

## Order and branch

#599, `lane/feature_words/599`.
