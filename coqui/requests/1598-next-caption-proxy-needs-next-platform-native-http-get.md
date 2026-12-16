# Expose a native HTTP GET from @coqui/platform

## What I need

`@coqui/platform` should expose a `NativeHttpGet` (the type exported by `@coqui/caption-proxy`) backed by `CapacitorHttp.get` (Capacitor 8), with `responseType: 'text'` and no `Origin` or cookie headers, so feature-video can pass it into `createNativeCaptionClient`.

## Why

The native adapter takes its HTTP function as an argument and imports nothing from Capacitor. The real function has to come from the platform package so only one place touches the plugin.

## What I am using meanwhile

Fakes in the tests (`test/caption-client.test.ts`, `test/contract.test.ts`).

## Order and branch

Order #1598, branch `lane/next-caption-proxy/1598`.
