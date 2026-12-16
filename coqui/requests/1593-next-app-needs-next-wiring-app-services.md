# Put the services the features need into CoquiServices

## What I need

`CoquiServices` in `@coqui/wiring` has no place for these, and `@coqui/app` already builds them
(`apps/coqui/src/start/start.ts`, `ExtraServices`) or can:

- `ProgressBackup` and `BackupFileSaver` (the Yo screen: save, restore, start over);
- `WebPageFetcher` (`createNativeWebPageFetcher()`, phone only) for page import;
- the native HTTP get (`createNativeHttpGet()`, phone only) for `@coqui/caption-proxy`;
- the progress store collection (`ProgressStores`): the current language, the streak and minutes
  over all languages;
- a storage space per feature (`storage.space(name)`): today every feature would share the one
  `keyValueStore`;
- the loaded town pack (`prepareActiveTownPack`).

Also used by the app and not offered to features: the credential store, the incoming share intents
(`extras.intents`), and the audio coordinator's microphone.

## Why

Story M37 adds the feature packages as modules of the app. A module's screen gets the services from
`CoquiProvider`, and the app may not change `@coqui/wiring`.

## What I am using meanwhile

The app keeps them in its own `ExtraServices` and uses them itself. `keyValueStore` is
`storage.space('app')`.

## Order and branch

Order #1593, branch `lane/next-app/1593`.
