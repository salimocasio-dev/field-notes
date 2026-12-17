# Visual parity screenshots (#1792)

Real Playwright screenshots of the built app (Chromium, software WebGL), used to check the Town HUD and the 3D character creator against the Noche Town references. JPEG quality 80. The mobile size is 393 x 852 at device scale 2 (images are 786 x 1704); the desktop size is 1280 x 800 at scale 1.

| Name | What it shows |
| --- | --- |
| `character-creator` | The creator: a live 3D preview (the plain figure of this build, with the picked hair, outfit and gear as 3D parts) with two opposite turn arrows and the Idle and Walk pills, the options below, and the Start button pinned above the tab bar. |
| `house-front` | The Family House front: room pill and day pill top start, needs ring, room-targets button and map button top end, the quest prompt under the room pill, the first-quest tip above the tab bar. |
| `living-room` | The living room with the same HUD, and a caption showing. |
| `dialogue-bubble` | A line from Mami: gold speaker tag, tappable words with the meaning popover open on `puerta.`, round replay button, all above the tab bar. |
| `town-map` | The Town map screen opened with the map button. |
| `house-map` | The house map sheet (room picker) opened from the room pill. Extra to the five above. |
| `room-targets` | The room-targets sheet opened from the search button, rows 48 px or taller. Extra to the five above. |
| `adult-home` | An adult save at home with a closet and an owned item: the top row holds the room pill, needs ring, search, help and the map button (always fully on screen); Mirror and closet and Home items sit in the second row. Only at 393 x 852 (`adult-home-393x852.jpg`). |

Each name (except `adult-home`) exists as `<name>-393x852.jpg` and `<name>-1280x800.jpg`.

The room scenes use the plain built-in figures, because the production build ships without the optional model pack. The creator preview does the same: it loads the real body and hair models only when the app passes `previewModels` (see request 1792 to the app), and this build does not.

## How to reproduce

1. `pnpm --dir coqui-next install --frozen-lockfile && pnpm --dir coqui-next build`.
2. Serve `coqui-next/apps/coqui/dist` from any static server.
3. Open it in Chromium with `--use-angle=swiftshader --enable-unsafe-swiftshader --enable-webgl`, reduced motion on, and the clock fixed to 2026-11-20. Walk the welcome flow (Next, 15 min, Next, I'm new to Spanish), choose Girl, then Start, as `coqui-next/e2e/acceptance/test/journey.ts` does.
4. Screenshot at each state. `living-room` is the same save with `currentRoomId` set to `family_house_living` and a reload.

The capture script is not kept in the repository.
