## What I need

Make `services/caption-proxy` pass the root `pnpm run check:lint` (`eslint . --max-warnings=0`, 12 errors today), without weakening the root config:

1. Include the tests in the package type-check program so type-aware lint can parse them: `services/caption-proxy/tsconfig.json` has `"include": ["src"]`, so these 9 files fail with "was not found by the project service": `test/caption-client.test.ts`, `test/contract.test.ts`, `test/fixtures/fixtures.ts`, `test/helpers.ts`, `test/legacy-parity.test.ts`, `test/origin-policy.test.ts`, `test/tracks.test.ts`, `test/vtt.test.ts`, `test/worker.test.ts`. Add `test` to `include` (or a `tsconfig.eslint.json` that extends it), and keep `typecheck` passing.
2. `src/worker/tracks.ts:19` `@typescript-eslint/no-base-to-string` on `t.languageCode || ''`.
3. `src/worker/worker.ts:52` `@typescript-eslint/no-unnecessary-type-assertion`.
4. `src/worker/worker.ts:180` `@typescript-eslint/no-confusing-void-expression` (add braces to the arrow function).

## Why

The root `coqui-next/eslint.config.mjs` (lane `next-workspace`, story #1574) lints every TypeScript file type-aware with `strictTypeChecked`. The package predates that config, so root `check:lint` is red on main once #1574 merges. CI does not run it yet; story #1576 wires it.

## What I am using meanwhile

Nothing in `services/caption-proxy` is edited by lane `next-workspace`. `pnpm run check:types`, `pnpm test` (49 tests pass) and `pnpm run build` are green; only `check:lint` is red.

## Order and branch

Order #1574, branch `lane/next-workspace/1574`. For lane `next-caption-proxy`.
