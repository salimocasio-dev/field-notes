# app needs tool: the browser checks expect the Town's old bar

## What I need

`coqui/tool/check_town.mjs`, `check_sitio.mjs` and `check_app.mjs` (and their tests) to expect the one shell:

- on the Town, the floating bottom bar's five tabs (role `tab`: Biblioteca, Palabras, Pueblo, Hablar, Yo) with `Pueblo`
  selected, not the top bar's seven buttons;
- the language pill, read as "Spanish, level A1. Change language.", not "Language: Spanish";
- Repaso reached through Palabras and Videos through Biblioteca; neither is on the bar;
- `#/tab/map` ending on `#/town`;
- story 1 opened by its address;
- no performance run of the old map.

## Why

The Town is now what the centre tab of the app's one shell shows, so the top bar and the old map tab are gone. The three
checks fail on a build of this branch until they are changed, so the next site publish waits for this.

## What I am using meanwhile

The app's widget tests cover the same behaviour. The browser checks are not changed here (not my package).

## Order and branch

879, `lane/app/879`.
