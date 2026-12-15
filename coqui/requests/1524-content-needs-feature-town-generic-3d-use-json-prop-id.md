# Request: Honor `TownTouchArea.propId` in `generic_3d_room_spec.dart` (`lane:feature_town`)

## What I need

In `coqui/packages/features/feature_town/lib/src/rooms/generic_3d_room_spec.dart`, update `_resolveTouchAreaPropId` so that when `ta.propId` is non-null, non-empty, and satisfies `_isCompact3dProp(ta.propId!)` (i.e. starts with `prop_`, is not in `_giantPropIds`, and is in `_known3dPropIds`), `_resolveTouchAreaPropId` returns `ta.propId` before falling back to `TownItemSprites.spriteFor(itemId, has: _isCompact3dProp, tags: tags)` (while still letting `propIdOverrides[ta.id]` take highest precedence).

## Why

Issue `#1524` added touch areas with explicit valid `propId` values in the 6 adult rooms (`bank_lobby.json`, `clinic_reception.json`, `clothing_shop_interior.json`, `garage_bay.json`, `pharmacy_counter.json`, `workplace_office.json`), such as `prop_cash_register`, `prop_thermometer`, `prop_medicine_bottle`, `prop_laptop`, `prop_office_chair`, and `prop_keys`. Currently `_resolveTouchAreaPropId` ignores `ta.propId` and resolves solely via `propIdOverrides[ta.id]` or `TownItemSprites.spriteFor(ta.itemId)`, causing those explicit JSON `propId`s to fall back to generic easels when `TownItemSprites.spriteFor` returns `null`.

## What I am using meanwhile

The 6 adult room JSON files declare valid `propId`s verified against `town_world_smooth_angled_manifest.json` (`test_es_pack.py` and `verify_with_loader.dart`), and generic 3D rooms continue rendering cleanly with `TownItemSprites.spriteFor` / easel fallback until `lane:feature_town` wires `ta.propId`.

## Order and branch

- Issue: `#1524`
- Branch: `lane/content/1524`
