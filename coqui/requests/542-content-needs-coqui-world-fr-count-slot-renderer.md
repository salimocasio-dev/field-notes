# Request: Add `coqui_world` unit test for French `rule_order_count_1_5` once `T6.1` `SlotRenderer` lands

## What I need

Once `T6.1` (`#539`) implements `SlotRenderer` in `coqui_world` for `{count}` + gender-agreed `countWords` (`1–5`) and singular/plural `{item}` selection, add a `coqui_world` unit test rendering `content/town/fr/`'s `rule_order_count_1_5` (`"Je voudrais {count} {item}, s'il vous plaît."`) for `1–5` across masculine/feminine/elided/irregular French items (`un croissant`, `deux croissants`, `une pomme`, `trois pommes`, `un œuf`, `cinq œufs`, `deux gâteaux`).

## Why

On current `main` (pre-`T6.1`), `coqui_world`'s `renderDialogueTemplate` leaves `{count}` unexpanded and resolves bare `{item}` to `singular` only. Order `#542` is scoped to `lane:content` (`content/town/fr/**` and `coqui/requests/**`) and cannot edit `coqui_world`.

## What I am using meanwhile

`TownPackLoader` validates `rule_order_count_1_5` against `countWords[1..5]` and every eligible item's `gender`, `singular`, and `plural` forms, and `content/town/fr/verify_with_loader.dart` exercises the real `renderDialogueTemplate` on all `T1.2`-supported templates while asserting the pack's `countWords` and inflection tables directly.

## Order and branch

Order `#542` on branch `lane/content/542`.
