# Request: Strip the `libsamplerate` CDN fallback from `lib.iife.js` (Step 2b of #290)

## What I need

`lane:coqui_platform` (branch `lane/coqui_platform/<n>`) applies exactly Edit A and Edit B below to `coqui/packages/core/coqui_platform/assets/elevenlabs/lib.iife.js`, and nothing else in that file. Each old string occurs exactly once. Indentation is tabs (real tab characters in the blocks below) and line endings are LF. Make no trailing newline changes.

Edit A, old:

```js
	const LIBSAMPLERATE_JS = "https://cdn.jsdelivr.net/npm/@alexanderolsen/libsamplerate-js@2.1.2/dist/libsamplerate.worklet.js";
	async function addLibsamplerateModule(context, customPath) {
		const libsamplerateUrl = customPath || LIBSAMPLERATE_JS;
		await context.audioWorklet.addModule(libsamplerateUrl);
```

Edit A, new:

```js
	async function addLibsamplerateModule(context, customPath) {
		if (!customPath) throw new Error("[ConversationalAI] libsampleratePath is required: the resampler worklet is self-hosted");
		await context.audioWorklet.addModule(customPath);
```

Edit B, old:

```js
			workletPaths: options.workletPaths,
			audioContext: audioContext ?? void 0
```

Edit B, new:

```js
			workletPaths: options.workletPaths,
			libsampleratePath: options.libsampleratePath,
			audioContext: audioContext ?? void 0
```

The result must be SHA-256 `83679eae446ca9750601c4e3bcdb401fbeb21d2a406f5fb9c87e665933d16ec6`, 1,094,086 bytes. Any other byte difference fails `dart test tool/test`. Verify with:

```
shasum -a 256 coqui/packages/core/coqui_platform/assets/elevenlabs/lib.iife.js
```

No Dart change is needed: `el_conv.dart` already passes `libsampleratePath` (Step 1).

`coqui/packages/core/coqui_platform/assets/elevenlabs/` is in `.github/CODEOWNERS`, so that pull request needs Salim's explicit approval and does not auto-merge.

## Why

This retires the `cdn.jsdelivr.net` fallback (#253/#290). Edit A removes the only jsdelivr URL and fails loudly instead of silently reaching a CDN that the CSP blocks. Edit B fixes the upstream omission (`setupWebSocketIO` does not forward `libsampleratePath` to `MediaDeviceOutput.create`), so output-side resampling also uses the self-hosted worklet.

## What I am using meanwhile

The transition pin set in `coqui/tool/test/check_sitio_test.dart`, which accepts both hashes: the original (`ec975ddc738967e53b0e37346eef5488217ff4d50968030bd1c26f9fd63a9c3c`) and the Step 2b output above. `TEMPORARY_ALLOWED_SCRIPT_URLS` is unchanged.

## Order and branch

- Order/Issue: `#366`
- Branch: `lane/tool/366`
- Follow-up: Step 3 (`lane:tool`) narrows the pin and empties `TEMPORARY_ALLOWED_SCRIPT_URLS` after Step 2b merges.
