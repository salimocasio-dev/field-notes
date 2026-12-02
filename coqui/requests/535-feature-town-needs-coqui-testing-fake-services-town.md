# feature_town needs coqui_testing: optional townEngine and townPack on fakeServices()

## What I need

Update `fakeServices()` in `coqui/packages/core/coqui_testing/lib/src/fake_services.dart` to accept optional Town wiring parameters and forward them to `Services(...)`:

- `TownEngine? townEngine`
- `TownPack? townPack`

## Why

Order 535 (`T4.2 feature_town: Character Creator screen`) wires `feature_town/tool/dev_main.dart` and widget tests using `Services` with `FakeTownEngine` and `FakeTownPack`. Having `fakeServices(townEngine: ..., townPack: ...)` avoids manually copying every field of `Services` in every Town feature test and dev entry.

## What I am using meanwhile

`feature_town/tool/dev_main.dart` and `feature_town/test/` construct `Services(...)` by copying fields from `fakeServices()` and passing `townEngine` and `townPack` directly, leaving `coqui_testing` untouched per boundary rule 5.

## Order and branch

Order 535, branch `lane/feature_town/535`.
