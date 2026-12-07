## What I need

Two sign keys in `content/town/es/signs.json`:

- `town_held_drink` = "Tomar"
- `town_held_put_down` = "Soltar"

## Why

The porch shows two action pills while the kid holds something: one drinks it, one puts it down. Their words are Spanish content, and rule 9 allows no Spanish text in feature code.

## What I am using meanwhile

The pills read `pack.signs['town_held_drink']` and `pack.signs['town_held_put_down']`. When a key is missing they show `TownWording.drinkActionButton` ("Drink") and `TownWording.putDownActionButton` ("Put down").

## Order and branch

- Story #1065, branch `lane/feature_town/1065`. No code change is needed when the keys land.
