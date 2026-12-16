# Flutter parity fixtures

M06 (#1577) pins Coquí at commit `330a65b0c90b77f86a3a235dc95c5155fbd0ab05`. The fixtures record the results of calls to the Flutter baseline. Future ports can feed the same setup and operations to a TypeScript adapter and compare its outputs with the recorded values.

## Verify offline

Run these commands from the repository root with Node 22.18 or newer.

```sh
node coqui-next/tools/parity/src/fixtures.mjs
node coqui-next/tools/parity/src/inventory.mjs
node --test coqui-next/tools/parity/test/*.test.mjs
```

The first command checks the v1 schema, required fixture names and SHA-256 digests. The inventory command regenerates its expected bytes from the local pinned Git tree and compares them with the tracked inventory. The tests exercise missing and malformed fixtures, mutation detection, and the replay adapter. These commands run without a package install or Flutter. The inventory command and test need the pinned commit object in the local Git database.

The private `@coqui/parity` package has no dependencies. In the candidate workspace, `pnpm --filter @coqui/parity test` runs the same tests and `pnpm --filter @coqui/parity typecheck` uses the root TypeScript toolchain.

## Replay a port

The package entry point exports `parseFixture` and `replay`. Pass parsed JSON from a verified fixture to `parseFixture` to check and freeze it. Call `replay(fixture, createAdapter)` with a factory that receives the scenario's structured `setup` and ID. It creates fresh state and returns an adapter whose `run(operation, input)` performs one step and returns the same JSON projection as the capture. Steps run in order on that adapter. Replay compares array order and values exactly and ignores JSON object key order. A failure names the fixture, scenario and operation. For `fileFrom` in the backup fixture, retain the actual serialized backup produced by the named operation.

Fixture times are Unix epoch milliseconds unless explicitly named otherwise. The capture uses a fixed clock and the baseline Mulberry32 implementation with seed `1577`, plus the explicit sample seeds in the RNG fixture. Local calendar and backup serialization use `America/New_York`. The harness checks winter and summer UTC offsets and verifies the 23- and 25-hour distances between the two local 04:00 boundaries. Every save and book uses synthetic data held in memory. The real Spanish Town pack used for stage unlocks is the tracked `content/town/es` at the pin. The streak and threshold cases carry their small synthetic Town pack in the setup.

| Fixture | Behavior |
| --- | --- |
| `palabras_scheduler` | On-time gap growth, both sides of the slow cutoff, three misses, retry, and legacy park clearing |
| `study_calendar` | Next 04:00 across both DST transitions and at a fixed offset |
| `placement_spread` | Read and mouth placement, duplicate keys, existing records, seeded dates, and reload |
| `word_keys` | Normalization, record moves, per-skill collision and tie rules, and idempotence |
| `rng` | Mulberry32 vectors for six seeds, including a value above 32 bits |
| `town_engine_state` | Learning minutes, partial and complete needs, streak idempotence and rollover |
| `town_a1` | Sequential unlocks for `a1_1` through `a1_10` on the real Spanish pack |
| `town_graduation` | World and feature readiness at 3/5 and 4/5, plus the Grow-Up predicate |
| `progress_backup` | Multilingual progress, `coqui-progress` v1 roundtrip and rollback after one book write throws |

The restore test observes the exception path in a live process. It fails the second book write after the first has succeeded, checks the original keys and book bodies and callback history, and retries successfully.

## Verify or regenerate from Flutter

Run these commands from the repository root with Flutter 3.50.0.

```sh
(cd coqui && flutter pub get)
node coqui-next/tools/parity/src/capture.mjs
```

The capture runner launches the lane test twice from `coqui/app` with its workspace package resolution, an explicit timezone and fresh temporary output directories. Both captures must match each other and the committed bytes. This command only writes temporary output. The capture test imports production Dart and Flutter code and uses in-memory persistence.

The inventory uses `git ls-tree -rz` on the pinned tree. It records repository-relative paths in byte order, Git blob IDs and overlapping category counts. It covers production Dart in app and package `lib/` trees, Swift and Kotlin including Kotlin Gradle files, the entire tracked phone probe, asset and font trees, native resources, web trees, and app/package/probe pubspecs. The declaration list resolves every Flutter asset and font declaration to tracked entries. Directory entries list all tracked descendants so the inventory retains the complete source directory.

Use the write flag to regenerate v1 at the same pin.

```sh
node coqui-next/tools/parity/src/inventory.mjs --write
node coqui-next/tools/parity/src/capture.mjs --write
node --test coqui-next/tools/parity/test/*.test.mjs
```

Review the diff and resulting digests before committing. Keep v1 stable for consumers. Use a new version when the baseline or fixture contract changes.
