## What I need

When `feature_review` opens `ReviewRoute()`, align due-today serving with the Words tab (including missed Ear words scheduled 10 minutes ahead by `coqui_progress` on the same local calendar date, or agree on a shared due-today definition so Repaso serves them as real review rather than falling back to practice; see #602 and #603).

## Why

In #599, a tester with 8 missed words scheduled 10 minutes ahead saw "8 words come back today" with no button to start Repaso. Because `RepasoPlan.sessionWords()` currently only queries `progress.due(Skill.ear)` (`due <= nowMs`), enabling `Start review` or the due card for due-later-today words right now would launch Practice mode, violating Salim's Nov 30 no-Practice rule.

## What I am using meanwhile

`WordsTab` gates both `Key('words-review-button')` and the Listening due card (`Key('words-due-card')`) on `progress.due(Skill.ear)` (`due <= nowMs`) so neither launches Practice when nothing is due now. Once `feature_review` serves due-later-today words as real review, `feature_words` can enable both controls for them too.

## Order and branch

#599, `lane/feature_words/599`.
