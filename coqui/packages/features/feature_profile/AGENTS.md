# feature_profile

Yo, the welcome, settings, About.

- Kind: Flutter package.
- Replaces: the Yo tab and the welcome in app.html.
- One package is one lane. Branch: `lane/feature_profile/<order number>`.
- The runbook is `../../../AGENTS.md`. Read it first.

## May depend on

- Coquí packages: `coqui_contracts`, `coqui_ui`, `coqui_wiring`.
- Third party: `material_ui` ^1.11.1.
- Dev only: `flutter_lints`, `flutter_test` (from the SDK), and `coqui_testing` (the fakes).
- `coqui_testing` goes under `dev_dependencies` only. Tests and `tool/` import it. Nothing under `lib/` does.
- Material widgets come from `package:material_ui/material_ui.dart`. Nobody imports `package:flutter/material.dart`.
- Nothing else. A package that is not listed here is added by a request in `coqui/requests/`, not by you.
- `dart run tool/check_boundaries.dart` (at `coqui/`) fails the branch otherwise.

## Public surface

- `lib/feature_profile.dart` is the one public file. Everything else is under `lib/src/`.
- Nobody imports another package's `src/`.
- Exports `ProfileModule` and `WelcomeGate`. `ProfileModule` provides tab `me` (`YoScreen`), answers `LanguagesRoute` (`LanguagesSheet`), and answers `PlansRoute` (pre-billing placeholder `PlansScreen` while Plans are hidden from Me until billing exists). `WelcomeGate` wraps the app (`WelcomeGate(services: s, child: app)`) so the modal welcome shows over everything while the `bienvenida` setting is not set.
- The dev entry is `tool/dev_main.dart`: `flutter run -d chrome -t tool/dev_main.dart`; `web/` is there for it.

## Stable widget keys

Keep these keys stable as shell and integration test contracts:

- `ValueKey('welcome-step-$step')`
- `Key('welcome-back-button')`
- `Key('welcome-next-button')`
- `Key('welcome-done-button')`
- `Key('welcome-new-button')`
- `Key('me-scroll')`
- `Key('yo-level-check')`
- `Key('yo-move-progress-row')`
- `Key('yo-start-over-row')`
- `Key('plans-scroll')`
- `Key('plans-back')`
- `Key('plans-screen')`
- `ValueKey('language-card-${code}')`
- `Key('languages-sheet')`

Feature-owned copy, metric formatting, and layout checks belong in `feature_profile/test/`.

## Run and test it alone

```
cd coqui/packages/features/feature_profile
flutter test
```

At `coqui/`, for the checks every branch passes:

```
flutter pub get
dart run tool/check_boundaries.dart
dart format --output=none --set-exit-if-changed .
flutter analyze
```

The dev entry lives in `tool/dev_main.dart`, not in `lib/` (`lib/` may not import `coqui_testing`): `flutter run -d chrome -t tool/dev_main.dart` in `coqui/packages/features/feature_profile`.

## Files and standing screen rules

- `lib/src/`: `module.dart`, `yo_screen.dart`, `me_data.dart`, `plans_screen.dart`, `languages_data.dart`, `languages_sheet.dart`, `language_chip.dart`, `welcome.dart` (`welcomeSheet` in place for the gate, `welcomeRouteBody` for "How Coquí works", which Yo opens with `showNocheSheet`), `welcome_gate.dart`, `about_sheet.dart`, `progress_backup_sheets.dart`, `install_hint.dart`, `texts.dart` (every English line), `wording.dart` (Move my progress and Start over wording and backup summary formatting), `js.dart` (JavaScript truthiness, rounding, and plural helpers), `motion.dart`, `licence_text.dart` (generated).
- Me (`YoScreen`) standing rules:
  - When `services.progressBackup` is non-null, show the `"Move my progress"` (`Key('yo-move-progress-row')`) and `"Start over"` (`Key('yo-start-over-row')`) rows right above About, opening `showMoveProgressSheet` and `showStartOverSheet`; hide both rows when `services.progressBackup` is null.
  - No Plans row on Me while billing does not exist; `PlansRoute` opens the pre-billing placeholder `PlansScreen` with no purchase or restore actions.
  - No `"Open every place"` switch on Me.
  - No streak-freeze label under the streak count.
  - `"Minutes a day"` segmented options show `min` units (`15 min`, `30 min`, `60 min`, `120 min`) with the daily-goal help line from `lib/src/texts.dart` directly underneath (no "Today's plan" wording).
  - Stats card reads `"minutes studied"` (and chart semantics use `"Minutes studied..."` with `min a day`).
  - `"Your languages"` reads each language store's `cefrLevel` (`ProgressStore.cefrLevel`) instead of a hardcoded `'A1'`.
  - Welcome explains the Town (live in a town, people talk to you, tap things and answer out loud, daily needs, spaced words, tapping a word shows its meaning, minutes count for everything); all wording lives in `lib/src/texts.dart` and tests read it from there. It has a top-start Back pill on steps after step 1; `"How Coquí works"` for returning learners ends after step 2 (`"Done"`, closing the sheet without showing `"Where do you start?"`).
  - The Level check row in Me, Welcome step 3, and `"How Coquí works"` describe the four-skill CEFR level check (four tests: reading, listening, writing and speaking, one at a time, A1 to C1) with no `"3 minutes"`, `"four pictures"`, or `"stories skipped"` wording; the Me result line shows partial progress or the CEFR level, never a story count.
  - About includes Contact, Privacy, and Licenses sections.
- The dev entry's address sets state (`tool/dev_main.dart` lists them): `?seed=curso`, `?screen=welcome&step=1`, `?how=1`, `?about=1`, `?mic=off`, `?ios=1`, `?do=min:120,habla`, `?build=39`. The root widget and its fixture are in `test/support/dev_app.dart`.
- Generated files (each has a `--check`): `dart run tool/make_licence.dart`, `dart run tool/make_seeds.dart`, `node tool/make_course.mjs`, `node tool/old_expected.mjs`.
- `node tool/shots.mjs` builds the dev entry for the web and captures screenshots on both phones.

## Lines that apply

Quoted from the project pages. Where this file and a page differ, the page wins.

From 03-requirements, "The app structure":

- UI vision: a simple welcome explaining how it works; A1→A2 as a classic Super Mario Bros. 3 style world map (16-bit, seen at an angle, roads, numbered stops, landmarks; places match what is learned), worked through daily; a profile showing where he is; a simple streak; a way to add words or state a goal ("I want to be able to speak to my 1-year-old son around the house") and get extra material; course adjusted to time commitment.

From 09-ui-plan, "What the doc says, in short":

- Each tab keeps its state (scroll, place in a deck).
- Avoid gamification fatigue: forgiving streaks, meaningful rewards, no rigid single path.

From 09-ui-plan, "What is built":

- Map stops show done/current/open/locked with an N/M chip; the place sheet marks the next story; story ends offer Play again and Map; landscape lessons keep their controls in the right column; Hablar is one card; the level check's explanation lives in Yo.
