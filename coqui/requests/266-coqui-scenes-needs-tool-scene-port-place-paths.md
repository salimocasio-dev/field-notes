# 266: coqui_scenes needs tool: scene ports may add their line to a place library

## What I need
The `scene` template in `tools/lanes.json` (its `paths`) also allows `coqui/packages/core/coqui_scenes/lib/src/places/*.dart` and `coqui/packages/core/coqui_scenes/lib/src/scene_places.dart`. If wanted later: `coqui/tool/make_scenes.dart` generates those place libraries from a place each scene declares, as it generates `registry.dart`, so a port touches only its own folder.

## Why
After #266 every scene belongs to one place library (`lib/src/places/<place>.dart`, deferred on the web) and has its line in `lib/src/scene_places.dart`. `scene_places_test.dart` fails when a scene is in no place. A new scene port (`story/<n>`) must therefore add two lines outside `lib/src/<id>/**`, and the scene template does not allow that today. All 40 scenes of places 1 to 10 are placed already, so nothing is blocked now. This matters for the next new scene.

## What I am using meanwhile
The 10 place files and `scene_places.dart` are written by hand. Two tests keep them honest: one says every generated registry id is in exactly one place, and one says each entry passes `rng` exactly when its factory takes it.

## Order and branch
#266, branch `lane/app+coqui_scenes/266`. Target: `tools/lanes.json` (orchestrator) and optionally `lane:tool` (`coqui/tool/make_scenes.dart`).
