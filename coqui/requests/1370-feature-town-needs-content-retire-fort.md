## What I need

Remove `town_fort`, `node_town_fort`, `street_coastal_fort` and
`street_fort_shop_link` from `content/town/es/town_layout.json`. Retire
the map sign `sign_town_fort` and reconcile the pack's building references
and validation tests, including `test_es_pack.py` and `verify_with_loader.dart`.
Keep existing recordings and vocabulary intact.

## Why

#1370 removes the deprecated fort, its label and its routes from the Town Map.
The underlying graph still includes it in the Spanish pack.

## What I am using meanwhile

The Town Map filters the building, node and both streets from its local
layout for drawing, tap targets and routing. The original pack stays intact.

## Order and branch

#1370 on `lane/feature_town/1370`.
