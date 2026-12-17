# Register @coqui/feature-profile in APP_MODULES and wire ProfileExtras

## What I need

In M37 (`lane:next-app`), wire `@coqui/feature-profile` into `@coqui/app`:

1. Register `createProfileModule(extras)` in `APP_MODULES` (`coqui-next/apps/coqui/src/modules/registry.ts`).
2. Wrap the app shell in `<WelcomeGate services={services}>` (`@coqui/feature-profile`).
3. Supply `ProfileExtras` alongside `CoquiServices`:
   - `progressStores`, `availableCourses`, `townPack`, `progressBackup`, `backupFileSaver`, `storageSpace` (from `startCoqui` / `ExtraServices`);
   - `dictionaryExport` (`readTsv()` returning verbatim `es-en.tsv` and `readNotice()` returning verbatim `NOTICE.md` without modification or restriction);
   - `dictionaryFileSaver` (`DictionaryFileSaver`, taking `{ fileName, mimeType, text }`) on native Android/iOS hosts so `es-en.tsv` (`text/tab-separated-values;charset=utf-8`) and `NOTICE.md` (`text/markdown;charset=utf-8`) are saved verbatim without `.json` extension mangling. **Never** pass or fall back to `backupFileSaver` for dictionary export (`CoquiBackupFilePlugin` hardcodes `application/json` on Android);
   - optional `offlinePacks` (`OfflinePackManager`) and `backupFilePicker`.

## Why

Story #1600 (`lane:next-feature-profile`) cannot modify `coqui-next/apps/coqui/**`, `@coqui/platform`, or `@coqui/wiring`, so `ProfileExtras` keeps `createProfileModule`, `YoScreen`, `LanguagesSheet`, `AboutSheet`, and `OfflinePacksSheet` ready to plug into M37 without blocking on `#1593`. Routing dictionary export through `backupFileSaver` on Android would mangle exported filenames to `.tsv.json` / `.md.json`.

## What I am using meanwhile

`ProfileExtras` accepts `dictionaryFileSaver` separately from `backupFileSaver`. On web (`services.appInfo.isWeb`), `AboutSheet` falls back to one-click-per-file browser downloads with a 60-second Blob URL revoke delay; on native hosts without `dictionaryFileSaver`, dictionary export reports unavailability honestly instead of falling back to `backupFileSaver`.

## Order and branch

Order #1600, branch `lane/next-feature-profile/1600`.
