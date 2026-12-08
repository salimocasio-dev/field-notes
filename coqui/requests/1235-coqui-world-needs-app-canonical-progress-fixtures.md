# Canonical progress fixtures for App Town tests

## What I need

Land an independent app test-only PR before merging #1235. Replace
`progress.markMet(item.id)` with `progress.markMet(item.progressKey)` at these
four A1 fixture seeds and retain every behavioral assertion.

- `coqui/app/test/town_save_resilience_test.dart:143` in `makeEngine`.
- `coqui/app/test/town_app_e2e_test.dart:292`, `:509`, and `:543`.

## Why

#1235 makes the Town engine read one saved key per word. Stage and travel checks
now read `TownItem.progressKey`, so the existing app fixtures leave the grocery
store locked when they seed item IDs. The engine on the base branch already
accepts the lemma for these fixtures. #1237 depends on #1235 and handles saved
player data at startup, so the test prerequisite needs its own app-lane PR.

The lane-selective suite on #1235 ran 248 app tests, with 242 passing and six
failing:

- `town_save_resilience_test.dart` failed the healthy save, silent drop retry,
  unreadable save backup, recovery after a no-op external save, and recovery
  after a throwing external save cases. Each expected `grocery_store` and got
  `family_house`.
- `town_app_e2e_test.dart` failed the A1-first launch and travel scenario when
  `colmado_interior` failed to open.

Both app test files passed all 21 tests on the unchanged base `c24f1671`.
With the four seed changes applied to a temporary copy, all 21 passed on that
base and again with the #1235 engine changes applied.

## What I am using meanwhile

The `coqui_world` fixtures seed canonical progress and continue to pass the
engine's VM and Chrome suites. This branch changes only the engine lane and
this request.

## Order and branch

Story #1235, branch `lane/coqui_world/1235`. Land the app test prerequisite before
#1235 and retain #1237's dependency on #1235.
