# Register @coqui/feature-profile in APP_MODULES and wire ProfileExtras

## What I need

In M37 (`lane:next-app`), wire `@coqui/feature-profile` into `@coqui/app`:

1. Register `createProfileModule(extras)` in `APP_MODULES` (`coqui-next/apps/coqui/src/modules/registry.ts`).
2. Wrap the app shell in `<WelcomeGate services={services}>` (`@coqui/feature-profile`).
3. Supply `ProfileExtras` alongside `CoquiServices`:
   - `progressStores`, `availableCourses`, `townPack`, `progressBackup`, `backupFileSaver`, `storageSpace` (from `startCoqui` / `ExtraServices`);
   - `dictionaryExport` (`readTsv()` returning verbatim `es-en.tsv` and `readNotice()` returning verbatim `NOTICE.md` without modification or restriction);
   - optional `offlinePacks` (`OfflinePackManager`) and `backupFilePicker` / `dictionaryFileSaver` for native/web file dialogs.

## Why

Story #1600 (`lane:next-feature-profile`) cannot modify `coqui-next/apps/coqui/**` or `@coqui/wiring`, so `ProfileExtras` keeps `createProfileModule`, `YoScreen`, `LanguagesSheet`, `AboutSheet`, and `OfflinePacksSheet` ready to plug into M37 without blocking on `#1593`.

## What I am using meanwhile

`ProfileExtras` accepts all app-level services via optional props while reading all core `CoquiServices` from `@coqui/wiring` (or an explicit `services` prop).

## Order and branch

Order #1600, branch `lane/next-feature-profile/1600`.
