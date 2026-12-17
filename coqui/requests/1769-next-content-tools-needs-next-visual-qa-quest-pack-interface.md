## What I need

Provide a public QF10 interface for rendering a selected quest pack with its declared world, dialogue and glossary, plus a checkpoint and evidence contract that confirms which candidate was rendered. Support per-line evidence for a multi-line exchange and define how branching Ink evidence is selected.

## Why

QF11 can supply exact headless checkpoints, but QF10 only renders its internal two-step kitchen fixture. The verifier needs candidate-specific evidence to accept other quests.

## What I am using meanwhile

The public QF10 command with `--quest-only --checkpoints=<path>`. The verifier checks objective and content identity for the kitchen fixture and rejects unsupported visual targets.

## Order and branch

#1769 on `lane/next-content-tools/1769`.
