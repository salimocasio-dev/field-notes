# 791: the site and app browser checks must expect the Town

## What I need

`coqui/tool/check_sitio.mjs` and `coqui/tool/check_app.mjs` to expect the new start:

- A bare address opens `#/town`, not `#/tab/map`, with the Town bar (the language button, then Biblioteca, Palabras,
  Repaso, Hablar, Videos, Yo) and, on a first start, the welcome over it. Nothing under `historia/` is fetched until
  a part is opened.
- The parts' centre tab goes to the Town (labelled `Pueblo`), not to the map. The old map is reached only by its
  address, `#/tab/map`.
- Any other line of those two checks that names an address which now opens the Town (an unknown address), or that
  goes back from a tab and expects to leave the page (back from a tab is now the Town).
- `check_sitio.mjs`'s own description in `coqui/AGENTS.md` ("starts on the map") and its line there on a staged
  story's address ("opens the map") to say the Town.

## Why

Story 791, "Town home shell": the Town is the home screen (Salim: "town is the home screen"). The two checks assert
the old start, so they fail on a build of this branch.

## What I am using meanwhile

The app's widget tests (`app/test/town_shell_test.dart`, `app/test/town_app_e2e_test.dart`) cover the start, the bar
and the ways back. The two browser checks were not updated: they are outside `lane:app`.

## Order and branch

Order 791, branch `lane/app/791`.
