## What I need

In `@coqui/app`:
1. In `coqui-next/apps/coqui/src/modules/parts/me.tsx`, forward `levelCheckAvailable: extras.check.levelCheck !== null` to `createProfileModule(...)`.
2. In `coqui-next/apps/coqui/src/shell/Shell.tsx`, pass `levelCheckAvailable={run.extras.check.levelCheck !== null}` to `<WelcomeGate services={run.services} ...>`.

## Why

Even on Spanish builds, `extras.check.levelCheck` can be `null` if check audio recordings are missing. Forwarding `extras.check.levelCheck !== null` lets `@coqui/feature-profile` (`YoScreen` and `WelcomeGate`/`WelcomeSheet`) gate the Level Check row and onboarding choice step cleanly instead of relying solely on catalog-level inspection.

## What I am using meanwhile

`@coqui/feature-profile` adds `readonly levelCheckAvailable?: boolean` to `ProfileExtras`, `WelcomeGateProps`, and `WelcomeSheetProps`, and defaults to `hasReadyLevelCheck(services.courseCatalog, services.language, levelCheckAvailable)` (`CheckCatalog.levelCheck` matching `language.code`, or `course.levelItems.length > 0` for non-`CheckCatalog` catalogs) whenever the host flag is omitted.

## Order and branch

- Issue #1921 (`lane/next-feature-profile/1921`) files this; the app wiring change belongs to the `next-app` lane.
