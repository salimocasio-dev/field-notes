# Request: Place non-exit directional doorways on their directional edges in `buildParkScene` (`lane:next-town-scenes`)

## What I need

In `coqui-next/assets/town-scenes/src/rooms/town-authored-b.ts`, update `buildParkScene` so non-exit `'east'`/`'west'` doorways (such as `door_to_park_grounds` and `door_to_park_path` from `@coqui/town-overlays`) are placed on their respective directional edges rather than all on the south edge (`z = 2.6`, `cx = -1.1/+1.1`).

## Why

Story `#1589` adds the reciprocal doorway overlay pair `park_path` (`door_to_park_grounds`, `direction: 'east'`) <-> `park_grounds` (`door_to_park_path`, `direction: 'west'`). In `buildParkScene`, placing non-exit doorways on the south edge at `cx = -1.1` puts the doorway marker within `0.15m` (`< 0.26m` `AVATAR_RADIUS`) of `park_madam` (`maxX = -1.25`) in `park_path`. Routing `'east'`/`'west'` doorways to the east/west edges keeps obstacle/avatar clearance clean.

## What I am using meanwhile

`@coqui/town-overlays` defines the canonical 2D doorway overlay coordinates (`x: 184, y: 260, direction: 'east'` in `park_path` and `x: 0, y: 260, direction: 'west'` in `park_grounds`) and validates active topology independently of 3D scene placement.

## Order and branch

- Issue: `#1589`
- Branch: `lane/next-town-overlays/1589`
