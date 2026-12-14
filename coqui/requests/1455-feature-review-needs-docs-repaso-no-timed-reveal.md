## What I need

Update the Repaso instructions in these design pages to reflect #1455.

- `docs/proyecto/15-repaso-juegos.md:40` — Replace the second timeout with a wait for the learner’s choice.
- `docs/proyecto/10-leer-y-repaso.md:54` — Remove the automatic reveal and miss after silence.
- `docs/proyecto/10-leer-y-repaso.md:78` — Keep both pictures at full brightness during the initial prompt. Ignore early taps.
- `docs/proyecto/09-ui-plan.md:59` — Update both the silence and picture visibility rules in the Repaso summary.

In due review and extra practice, replay the prompt once after six quiet seconds, then wait for a choice.
Silence never reveals the answer or records a miss. Show the correction hand only after a wrong tap.

## Why

The older instructions give away the answer to a learner who takes time to think. They also call for dimming the choices during audio, which #1455 requires to be readable from the start.

## What I am using meanwhile

The Repaso package guide records the #1455 exception. Its session and widget tests cover a first tap after 25 seconds and visible choices that stay locked during the initial prompt.

## Order and branch

#1455 on `lane/feature_review/1455`.
