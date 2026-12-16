# Request: Place non-exit directional doorways on their directional edges in `buildParkScene` (`lane:next-town-scenes`)

## What I need

In `coqui-next/assets/town-scenes/src/rooms/town-authored-b.ts`, update `buildParkScene` so:
1. `exit_to_town_map` stays centered at `x = 0` on the south edge (`z = 2.6`) even when a second doorway is present.
2. Non-exit `'east'`/`'west'` doorways (such as `door_to_park_grounds` and `door_to_park_path` from `@coqui/town-overlays`) are placed on their respective directional edges rather than all on the south edge (`z = 2.6`, `cx = -1.1/+1.1`).
3. Once `lane:next-workspace` links `@coqui/town-overlays` and `@coqui/town-scenes`, add a regression test validating the prepared rooms with `validateSceneSpatialLayout(convertTownRoom(...))` (with visual QA in M20).

## Why

Story `#1589` adds the reciprocal doorway overlay pair `park_path` (`door_to_park_grounds`, `direction: 'east'`) <-> `park_grounds` (`door_to_park_path`, `direction: 'west'`). Running `validateSceneSpatialLayout(convertTownRoom(prepared.rooms.park_path))` fails with `E_UNREACHABLE_TARGET` on `exit_to_town_map.walkTo` and `exit_to_town_map.arrival` (`0.15 m` clearance from `park_madam` vs `0.26 m` `AVATAR_RADIUS`) because `buildParkScene` shifts the first doorway to `cx = -1.1` when 2 doorways exist. Keeping `exit_to_town_map` centered at `x = 0` on the south edge and routing `'east'`/`'west'` doorways to the east/west edges keeps obstacle/avatar clearance clean.

## What I am using meanwhile

`@coqui/town-overlays` defines the canonical 2D doorway overlay coordinates (`x: 184, y: 260, direction: 'east'` in `park_path` and `x: 0, y: 260, direction: 'west'` in `park_grounds`) and validates active topology independently of 3D scene placement.

## Order and branch

- Issue: `#1589`
- Branch: `lane/next-town-overlays/1589`
