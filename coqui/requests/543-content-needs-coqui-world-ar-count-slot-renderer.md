# Request: Support Arabic 1–5 count morphology in `coqui_world` `SlotRenderer` and add `ar` unit test

## What I need

Once `T6.1` (`#539`) lands `SlotRenderer` in `coqui_world`, support Arabic `1–5` count morphology and add a `coqui_world` unit test rendering `content/town/ar/`'s count rules (`rule_order_singular_1`, `rule_order_dual_2`, `rule_order_plural_3_5`) across masculine and feminine countable items:
- `count == 1`: `singular` + gender-agreed `countWords[1][gender]` (`تفاحة واحدة`, `رغيف واحد`),
- `count == 2`: accusative dual `dualAcc` when the slot is the direct object of a transitive verb like `أريد` (`أريد تفاحتين من فضلك.`, `أريد رغيفين من فضلك.`), vs nominative/standalone `dual` (`تفاحتان`, `رغيفان`),
- `count == 3..5` (`rule_order_plural_3_5` has `"count": [3, 4, 5]` in `criteria`): reverse-polarity `countWords[n][gender]` + `plural` (`ثلاث تفاحات`, `خمس تفاحات`, `ثلاثة أرغفة`, `خمسة أرغفة`).
- For future counted measure rules on measurable items, use `forms.measureGender` (`m` or `f`, matching the measure container noun rather than the underlying substance `forms.gender`) for `countWords` agreement, alongside `measureWord`, `dual`/`dualAcc`, and `plural`.

Also add a `coqui_world` unit test exercising `content/town/ar/` end-to-end once `SlotRenderer` is available.

## Why

On current `main` (pre-`T6.1`), `coqui_world`'s `renderDialogueTemplate` leaves `{count}` unexpanded in `rule_order_plural_3_5` (`"أريد {count} {item:plural} من فضلك."`). Order `#543` is scoped to `lane:content` (`content/town/ar/**` and `coqui/requests/**`) and cannot edit `coqui_world`.

## What I am using meanwhile

`TownPackLoader` validates `rule_order_singular_1`, `rule_order_dual_2`, and `rule_order_plural_3_5` against `countWords[1..5]` and every eligible item's `gender`, `singular`, `dual`, `dualAcc`, and `plural` forms (plus `measureWord` and `measureGender` on measurable items), and `content/town/ar/verify_with_loader.dart` exercises the real `renderDialogueTemplate` on all `T1.2`-supported templates while asserting `{item:dualAcc}` / `{item:plural}` rendering and the pack's `countWords` and inflection tables directly.

## Order and branch

Order `#543` on branch `lane/content/543`.
