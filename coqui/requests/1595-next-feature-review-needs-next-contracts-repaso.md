# Shared Repaso parsing and serving

## What I need

Port the v1 Repaso data types, parser, catalog capability and serving rules from Flutter's
`coqui_contracts/lib/src/repaso.dart`. Accept the course's language when folding tokens and
expose one eligibility and due-today query. Due today includes the remainder of the local day
and excludes parked words. Eligibility distinguishes finished or heard stories from placement
presumptions and accounts for dedicated pictures, fair distractors and learner-added words.

## Why

Repaso, Words and Town must agree on which words can be served and counted as due. M24 needs
the parser and eligibility rules to select a playable item before asking or grading it.

## What I am using meanwhile

`@coqui/content` already exposes Repaso and word-picture JSON through concrete catalog getters.
The review package reads them through a structural adapter and uses a private port of serving.
Move both pieces behind the shared contract so each consumer can use them from its own lane.

## Order and branch

#1595, `lane/next-feature-review/1595`.
