# Request: add `subida` entries to `coqui/tool/ref/pp/states.json` and export `docs/proyecto/pixel/port/subida-sprites.{png,txt}`

## What I need

1. ~~Append the 6 `subida` state entries to `coqui/tool/ref/pp/states.json`:~~ **(Fulfilled in `#367` on `lane/tool/367`.)**
   ```json
   { "id": "subida/tarde-0", "kind": "set", "page": "docs/proyecto/pixel/subida-set.html", "query": "?hora=tarde&fiesta=0" },
   { "id": "subida/tarde-1", "kind": "set", "page": "docs/proyecto/pixel/subida-set.html", "query": "?hora=tarde&fiesta=1" },
   { "id": "subida/ocaso-0", "kind": "set", "page": "docs/proyecto/pixel/subida-set.html", "query": "?hora=ocaso&fiesta=0" },
   { "id": "subida/ocaso-1", "kind": "set", "page": "docs/proyecto/pixel/subida-set.html", "query": "?hora=ocaso&fiesta=1" },
   { "id": "subida/noche-0", "kind": "set", "page": "docs/proyecto/pixel/subida-set.html", "query": "?hora=noche&fiesta=0" },
   { "id": "subida/noche-1", "kind": "set", "page": "docs/proyecto/pixel/subida-set.html", "query": "?hora=noche&fiesta=1" }
   ```
2. ~~Export `docs/proyecto/pixel/port/subida-sprites.png` and `docs/proyecto/pixel/port/subida-sprites.txt` for the content lane by running:~~ **(Fulfilled in `#372` on `lane/docs/372`.)**
   `COQUI_OUT=../../../../docs/proyecto/pixel/port flutter test tool/make_subida_sprites_test.dart` (in `coqui/packages/core/coqui_scenes`).

## Why

Issue #37 (Order 74, El camino al fuerte) needs `coqui/tool/ref/pp/states.json` and `docs/proyecto/pixel/port/subida-sprites.*`, while `coqui/tool/check_boundaries.dart` and `.github/scripts/check_lanes.py` enforce that `lane/scene.subida/37` branches may only modify `lane:scene.subida` paths, `generated_path_groups.scene_manifests`, and `coqui/requests/`.

## What I am using meanwhile

- All 6 `subida` set reference dumps (`tarde-0`, `tarde-1`, `ocaso-0`, `ocaso-1`, `noche-0`, `noche-1`) are committed in `coqui/ref/pp/subida/` and indexed in `coqui/ref/pp/index.json` (verified with `node coqui/tool/ref/pp/check.js`).
- `coqui/packages/core/coqui_scenes/tool/make_subida_sprites_test.dart` generates `subida-sprites.png` and `subida-sprites.txt` into `COQUI_OUT` on demand.

## Order and branch

Order 74 (issue #37), branch `lane/scene.subida/37`.
