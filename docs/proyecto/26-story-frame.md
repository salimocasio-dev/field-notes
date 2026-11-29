# 26 · The bigger story frame and many views per scene

Written Nov 29 2026 for story #398 (epic #397), with epic #387 (Coquí becomes a kid). Salim approved this page on Nov 29 2026 (PR #406). No code was written before that.

## Salim's words

"Upgrade the engine also so that the screens can be bigger than they are. And that we can add all different views within it."

This overrides, where they disagree: page 11-pixel-engine decision 9 (every scene is 240 × 216), page 11-flutter-plan's view row (a view is 196 × 216 at zoom 1 or 98 × 108 at zoom 2), and page 12-flutter-contracts section 5 (the camera and the frame). Each of those rows now points here. Decision 3 of page 11-pixel-engine (a whole-number scale, never a fraction, no smoothing) still holds, and everything below keeps it.

## In short

- **The frame** is the part of the story screen that shows the picture. It grows from 196 × 216 picture pixels to about **192 × 318**: a tall picture, 9:16 or so, that fills the phone's width. On every phone it takes **74–79% of the screen's height**; today it takes 36–51%.
- **The stage and the band.** The top of the frame is the stage, where the story happens: it is never less than 192 rows high (216 on most phones). The bottom 96 rows are the band: drawn ground or floor, nearer to you. The answer cards and the mic sit in the band, so they no longer cover the people or the sky.
- **Spaces.** A scene can hold several drawn spaces: the outside of the house, the inside, the door close up, a hand with a coin. Each space has named views. A story moves between them with a `cam` step: a **cut**, a **pan** inside one space, or a **zoom** to 2× or 3×.
- **Nothing breaks.** A scene that has not moved over plays exactly as it does today, at today's size.
- **The move.** Each of the 40 scenes is redrawn once, for the new frame and the kid at the same time, one place per story, starting with El parque.

## Today

- Every scene is one 240 × 216 picture, and the story shows a 196 × 216 window of it (`coqui_pixel/lib/src/camera.dart`). The phone shows that window at the largest whole scale that fits a box at most 400 points high (`story_screen.dart`, `playSceneH`). Under it are the lines and the mic, and most of that space is empty.
- A view is that window at zoom 1, or a 98 × 108 region at zoom 2. Four of the 40 scenes name more than one view: frente (wide, casa, puerta, ventana, cuadro), balcon (wide, mesa, porche), sala (wide, sofa) and cruce (wide, plaza). Mostrador has an inside and an outside state, and tiendas has an upper floor. Eight story files move the camera, and all their moves are in frente, balcon and mostrador.
- The answer cards are drawn inside the picture, 40 × 36 pixels each, in the sky above Coquí (`signs.dart`, `respBox`). In Uno, dos, tres, Luis's bubble covers them (#382, #383).
- The issue and epic say 46 scenes. There are **40 scenes** (10 places × 4). The other 6 folders in `coqui_scenes/lib/src/` (calle, casa, colmado, fonda, fuerte, playa) hold shared building kits, not scenes.

## 1. The frame

### Its size

The frame's size is set for each phone by one rule, so every phone gets a whole-number scale and is filled edge to edge:

- **Safe box: 180 × 288.** Every phone shows at least this much. Everything a story needs the learner to see goes in it.
- **Largest: 216 × 384.** No phone shows more. Drawn spaces are at least this big, so the edge of a drawing never shows.
- **The rule.** Let `w` be the screen's width in device pixels, and `h` the device pixels left after the safe area, the 64-point header and a 64-point strip for the line under the frame. Then:
    - the scale is `k = min(floor(w / 180), floor(h / 288))`;
    - the frame is `min(216, floor(w / k))` wide and `min(384, floor(h / k))` high;
    - each is rounded down to a multiple of 6, so that 2× and 3× views are whole pixels.
- Width varies between phones by up to 36 pixels and height by up to 96. Both are extra picture around the safe box, called bleed. A narrow phone sees a little less of the sides, and nobody loses anything that matters.

| Phone | Scale | Frame (picture px) | On screen (points) | Today: scale, picture (points) | Share of the screen's height, today → new |
| --- | --- | --- | --- | --- | --- |
| Small phone (page 09), 360 × 640, ×2 | 3 | 216 × 324 | 324 × 486 | 3, 294 × 324 | 51% → 76% |
| iPhone SE, 375 × 667, ×2 | 3 | 216 × 342 | 324 × 513 | 3, 294 × 324 | 49% → 77% |
| Android 360 × 800, ×3 | 6 | 180 × 312 | 360 × 624 | 5, 327 × 360 | 45% → 78% |
| iPhone 13 to 16, 390 × 844, ×3 (the testers') | 6 | 192 × 312 | 384 × 624 | 5, 327 × 360 | 43% → 74% |
| Android 412 × 915, ×2.625 (Salim's) | 6 | 180 × 318 | 411 × 727 | 4, 299 × 329 | 36% → 79% |
| iPhone Pro Max, 440 × 956, ×3 | 7 | 186 × 312 | 434 × 728 | 5, 327 × 360 | 38% → 76% |

**The phones the app supports.** The smallest is 360 × 640 points, page 09's small phone. The largest is 440 × 956 points, the biggest iPhone. Wider screens (a tablet, a desktop browser) use the largest frame, centred, at the largest scale that fits. The table takes these insets (top, bottom, in points): small phone 24, 0; iPhone SE 20, 0; Android 360 × 800 and 412 × 915 24, 24; iPhone 390 × 844 47, 34; iPhone Pro Max 62, 34. A phone with other insets gets other numbers from the same rule.

**Landscape** uses the same rule, with all four safe-area insets taken off first. Then `w` is the start half of what is left (the left half in a left-to-right language) and `h` is the height under the header. There is no line strip under the frame. The frame sits at the start, and the lines, cards and controls sit in the end half. On a 844 × 390 iPhone at ×3, with 47 points off each side and 21 off the bottom, that gives a 216 × 300 frame at scale 3. An old scene keeps today's landscape layout.

### Where things sit (portrait, top to bottom)

1. **Header, 64 points, as today.** The close cross, the progress dashes, and the TXT button at the end (56 × 48). "Start" and "end" follow the reading direction, so the layout flips in a right-to-left language; #404 builds it with directional insets, never fixed left and right.
2. **The frame**, right under the header and centred left to right. In picture pixels:
    - **Stage:** rows 0 to H − 97. It is where people stand, move and speak. Speech bubbles stay inside the stage.
    - **Band:** the last 96 rows. It is still the picture (grass, floor, the near end of a path), but no story action happens there while the learner has to choose or speak.
3. **The line strip, 64 points, under the frame.** "Luis dice:" and the subtitles, one or two lines at today's size, scrolling if longer. The TXT setting decides whether words show, as today.
4. **The answer cards**, in the band. There are 2 or 3 cards, each 56 × 56 picture pixels with 6 between them, so three fill exactly the safe width of 180. Their top is 14 rows into the band. That makes them 112 points wide on an iPhone, against about 67 today. The art is the kid's card poses from the character sheet (#388), with no words, as #391 asks.
5. **The mic and the start disc**, over the band and centred: the 96-point NocheMic, or the 72-point start disc, 24 points above the frame's bottom edge. Cards and the mic never show at the same time. When a turn needs both, the cards keep the band and the mic sits over the stage, centred, its bottom 8 rows above the band. The line strip stays where it is, so the words are never dropped, and no bubble covers the mic. This fits on every phone, because the stage is at least 192 rows high and the mic is at most 64 of them.

The bubble rule from #383 becomes simple here: **a speech bubble never covers the band.** The runner's `_habCubre` already moves Coquí's own bubble clear of the mic. It now treats the whole band as covered.

## 2. Spaces and views

### What a space is

A **space** is one drawn picture: a place, an angle or a close-up. A scene has one or more spaces. Each space is drawn by its own set builder, baked and cached like a set today.

| Kind | What it is | Scale | Example |
| --- | --- | --- | --- |
| `set` | A place, built in the engine from the 3D helpers | `S = 26`, as every set today, so a door is still about abuela's height | Outside the house, the living room, the park path |
| `near` | The same place, nearer, built in the engine | `S = 52` or `78` (2× or 3× of 26), so things are drawn bigger, not blown up | The door and its knocker, the table top with the cups |
| `close` | A close-up drawn as pixel art, not built in 3D | Drawn 1:1 | A face, a hand giving a coin, a clock face |

- Close-ups of people come from the kid's character sheet (#388). That sheet needs a face close-up and a hand pose for this, and #388 has a comment saying so.
- No space is ever cut out of a story picture. Guardrail 5 forbids story screenshots reused as pictures, and a cropped and blown-up story frame is exactly that.

### How a scene declares its spaces

The scene's sheet (`docs/proyecto/pixel/<id>-sheet.json`) gets a `frame` number and a `spaces` map. A sheet without `frame: 2` is an old scene and is read as today.

```json
{
  "frame": 2,
  "spaces": {
    "casa": {
      "kind": "set", "size": [240, 384], "origin": [-2, 60], "s": 26,
      "views": {
        "wide":   { "world": [0.5, 0, 1.2],    "zoom": 1, "what": "the house, the path toward you" },
        "puerta": { "world": [1.475, 0.3, 1.2], "zoom": 2, "what": "the door at 2x, abuela in it" },
        "ventana": { "world": [-0.86, 0.3, 1],  "zoom": 2, "what": "the window at 2x" },
        "cuadro":  { "world": [-0.86, 0, 2.55], "zoom": 2, "what": "abuela and Coquí in the window, the heart over it" }
      }
    },
    "sala": {
      "kind": "set", "size": [216, 384], "origin": [20, 30], "s": 26,
      "views": { "wide": { "world": [3.5, 4.6, 0], "zoom": 1, "what": "the room, the door to the porch" } }
    },
    "mano": {
      "kind": "close", "size": [216, 384],
      "views": { "moneda": { "screen": [108, 150], "zoom": 1, "what": "the kid's hand, a coin in it" } }
    }
  },
  "start": "casa.wide",
  "old_views": { "wide": "casa.wide", "casa": "casa.wide", "puerta": "casa.puerta", "ventana": "casa.ventana", "cuadro": "casa.cuadro" }
}
```

- **Size.** A space is at least 216 × 384, the largest frame. It may be bigger: a long street can be 480 wide and the camera pans along it. Each space is baked once and cached. Page 11's budget of 500 ms per bake applies to each space.
- **A view** is a space plus a centre and a zoom of 1, 2 or 3. The centre is a world point for `set` and `near` spaces and a screen point for `close` ones. A view's safe box (180 × 288, divided by the zoom) must lie inside its space. The checker fails a sheet that breaks this. Then the safe box always shows on every phone, even where the window is kept inside the picture at an edge.
- **Names.** A view is named `space.view`, for example `casa.puerta`. Inside one space, the bare view name is enough.
- **`old_views`** maps each of today's view names to its new view. Story files that are not edited keep working: `"cam": "puerta"` still goes to the door. The checker fails a `frame: 2` sheet that leaves any of the scene's old views unmapped.
- **Spots, things, touch boxes, the front list and shadows** are kept per space, exactly as the sheet keeps them today for its one picture. A person is in one space at a time. The sprite layer draws only the people of the space on screen.
- **Shared spaces.** The places whose four scenes are one location draw the shared space once, in their kit, as `cocina-kit.js` already does: El parque, La cocina, the colmado inside, La plaza, La fonda and the fort's courtyard. A scene's sheet can name a kit's space as its own.

## 3. `cam` steps

A story step today is `{"cam": "puerta", "n": 9}`, and the scene's acts call `camGo`. Both keep that form and take the new names. A frame is 70 ms (`TICK`), as today.

| Move | Written | When | What it looks like | How long |
| --- | --- | --- | --- | --- |
| **Cut** | `{"cam": "sala.wide"}` | Any change of space, and any change of zoom | The new view from the next frame. No fade and no blend, since a blend is a fractional mix of pixels and decision 3 forbids it | The step still waits `n` frames, 9 by default (0.63 s), so a story's timing does not change |
| **Pan** | `{"cam": "calle.tienda", "n": 14}` | Same space, same zoom | The view slides in whole picture pixels with the same easing as today (`t * t * (3 - 2t)`) | `n` frames. With no `n`: 9 frames, or 1 frame for every 12 pixels if the pan is longer than 108 pixels, at most 24 frames (1.7 s) |
| **Zoom** | `{"cam": "casa.puerta"}` (a 2× view) | Same space, zoom 1 ↔ 2 ↔ 3 | A cut. At 2× every picture pixel is a 2 × 2 block, at 3× a 3 × 3 block. The view shows `W/z × H/z` of the space, centred on its point. People and signs scale with it, as today's 2× views already do | Like a cut |

- **Zoom 3** is new. It is for a thing in a `set` space that needs one quick look: a key on a hook, a bird on a branch. Anything the story stays on for longer gets a `near` or `close` space of its own, drawn at that size.
- **Where the steps are written.** Story files under `historia/cuentos/` are not edited (#397). An old story reaches the new views through `old_views`, and its scene's acts may cut to a new space when an act begins. A story that needs new camera steps of its own gets them in its game file under `content/games/` (page 23). The runner reading that file is part of #404's "Done when".
- **The hand sign, the heart and the HUD** follow the view as they do today (`frame.dart`), with `zoomOf` taking 1, 2 or 3 and any frame size.
- **Review pictures and the level check** stay 196 × 104 crops at zoom 1 or 2. For a moved scene, the sheet gives each pair a space, a centre and a zoom, in place of today's crop of the one picture.

## 4. Compatibility: how an old scene plays until it moves over

- **An old scene is drawn exactly as today.** The window is 196 × 216 of its 240 × 216 picture, at today's scale. It sits centred under the header, and the lines and the mic sit under it. The cards stay in the picture, where `respEn` puts them. Nothing in an old scene's code, sheet, stories or recorded runs changes.
- The story screen picks the layout from the sheet: `frame: 2` gets the new frame, anything else gets today's. The two layouts live side by side until the last scene has moved. Then the old one is deleted, in a story of its own.
- The 240 and 216 written into about 40 set builders, 29 sprite layers, 9 `talkPlace` checks and the still host stay as they are. Each scene's move replaces them with its spaces' sizes, so no package-wide change touches a scene that has not moved.
- The engine already takes its size from the sheet (`scene_sheet.dart`). `camera.dart` gains a frame size and a space size, and keeps today's functions for old scenes.

## 5. The move

### Why each scene is redrawn, not stretched

The sets place their things by old screen points, so a taller picture does not make a taller set. Rendering today's sets at 240 × 384 shows this: El frente works, a house with a long path coming toward you, but the park leaves half the picture empty lawn, and the living room's sofa and frames float in the air. The set reference has to be redrawn for each space.

### What one scene needs

1. Its set reference redrawn as one or more spaces at least 216 × 384 (`<id>-set.html?space=<name>`), every state its stories use, with the kid in place of the frog (#387).
2. Its sheet at `frame: 2`: spaces, views, `old_views`, and per space its spots, things, front list and shadows. Its remap is updated so that every position in its story and pair files still lands.
3. The Dart port of 1 and 2, proved against the JavaScript set by set: no more than 0.5% of pixels differ.
4. The scene file's sprite layer, with the kid's poses and walks (#389, #390) and the per-space sizes.
5. Its stories' camera: at least the old views mapped. New views are added only where the story is clearer for it.
6. Checks: every path of every story still plays (`coqui_story_checks`). A fresh reader names what is in each view with no words. The cards never sit under a bubble. Phone-size pictures on the small phone and the testers' iPhone go in the PR for Salim.

### The order, with #387

Each place is one story that holds its four scenes and does the frame and the kid together, so every scene is redrawn once. The pilot goes first, then the places in the order the learner meets them on the map.

| # | Place | Scenes | Spaces it shares | Notes |
| --- | --- | --- | --- | --- |
| 1 | El parque (pilot, with #391) | camino, campo, lago, banco | The park: one drawn location, four corners of it | camino first, with at least three views. It measures what a scene takes |
| 2 | La casa | frente, balcon, sala, patio | Outside, porch, inside | The first place a learner sees. frente's five views and the three spaces of the mock-up |
| 3 | La cocina | mesa, estufa, nevera, comer | The kitchen (`cocina-kit.js`) | |
| 4 | El colmado | mostrador, estantes, frutas, caja | Inside and outside the shop | mostrador's inside and outside states become two spaces |
| 5 | La calle | esquina, parada, tiendas, cruce | The street | tiendas' upper floor and cruce's plaza view become views |
| 6 | La plaza | plaza, reloj, quiosco, calendario | The square | |
| 7 | La playa | orilla, sombrilla, ropa, cielo | The beach | |
| 8 | La fonda | entrada, pedido, comida, cuenta | Inside, terrace | |
| 9 | La casa, un día entero | cuarto, bano, sala_dia, noche | The house's rooms | Shares casa's spaces where the rooms are the same rooms |
| 10 | El fuerte | subida, musica, regalos, muralla | The courtyard, the wall | |

- The kits chain: later places load the calle, plaza and fonda kits. A move adds new builders to a kit. It never changes a builder that an old scene still uses.
- After the pilot, its PR says what a scene took. The other nine place stories are filed then, sized from it, as #387 already plans.

## Mock-ups

These are made from the real set references, rendered by the JavaScript engine and scaled by whole numbers of device pixels, as the app draws them. Two places are stand-ins: the park's extra sky rows and band, and the living room's floor, are today's rows carried on, because the real redraw comes with the move. The cards are today's frog cards until #388's kid poses exist.

**Uno, dos, tres, today and in the new frame.** Small phone (360 × 640):

![Uno, dos, tres on a small phone](frame/26-mock-uno-dos-tres-small.png)

Largest iPhone (440 × 956):

![Uno, dos, tres on the largest iPhone](frame/26-mock-uno-dos-tres-large.png)

**One scene cutting between three views.** The house wide, a cut to the door at 2×, a cut to the room inside. Small phone:

![Three views on a small phone](frame/26-mock-three-views-small.png)

Largest iPhone:

![Three views on the largest iPhone](frame/26-mock-three-views-large.png)

## Stories filed from this page

- #403 `coqui_pixel`: the frame rule, spaces in the sheet (`frame: 2`), views at zoom 1 to 3, cut and pan. Old scenes draw as today.
- #404 `feature_story`: the new story layout (stage, band, line strip, cards and mic in the band, bubbles off the band), `cam` steps with `space.view`, and old scenes on today's layout.
- #405 Pilot: El camino in the new frame with at least three views, together with #391 in one branch, so camino is redrawn once.

## Salim's answers (Nov 29 2026)

He approved the page as written:

1. **The band:** the answer cards and the mic sit in the bottom 96 rows of the picture.
2. **The smallest phone** is 360 × 640.
