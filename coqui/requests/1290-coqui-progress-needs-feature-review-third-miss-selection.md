## What I need

Please update `lastWasMiss` in `feature_review/lib/src/logic/repaso_plan.dart` to preserve Repaso's post-miss game choice after a third normal Ear miss. Keep the existing preference for ¿Cuál? when available and the existing fallbacks. Once a correct answer has been recorded, resume the normal game rotation even if the word is still marked tricky. Cover both transitions in the feature tests.

## Why

#1290 keeps the skill due ten minutes after its third miss, clears `aparcada` and `fallos`, and sets `marca`. The current predicate relies on the old seven-day `aparcada` deadline when `fallos` is zero, so it loses the post-miss game choice. The tricky flag persists after correct answers. The session's due eligibility still follows `RepasoServing` and the existing clock.

## What I am using meanwhile

Package tests use the shared `RepasoServing` contract against the real store to verify due eligibility. The feature owns game selection and scoring.

## Order and branch

[#1290](https://github.com/salimocasio-dev/field-notes/issues/1290), `lane/coqui_progress/1290`.
