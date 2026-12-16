# Draw hit-only props as nothing, and plain shapes in readable colours

## What I need

In `@coqui/town-stage`:

- hit-only props, such as the façade and the window of `family_house_front`, draw nothing: the room
  shell already draws the wall and the window;
- the plain shapes used for a prop with no model use colours that read as the thing, not near-black.

And, seen in the same room:

- the south doorway frame (`exit_to_town_map`, 1.8 high and wide, at z 3.05) stands between the
  camera and the player where the player starts.

## Why

`family_house_front` authors its wall as `ochre_stucco` (#e5bb83), but the learner sees a
near-black wall:

- `buildPropEntry` (`room-builder.ts`) hands every prop without a loaded model to
  `buildProceduralPropVisual` (`sculpts.ts`). The one exception is a small `modelId: null` prop
  that stands on a person's spot.
- Its default, counter/table and frame shapes use `mahogany` (#271f16) for most of the shape.
- `front_house_facade` (`modelId: null`) is a 7.2 by 3.52 box at z -2. It covers the wall, the
  front door, and whoever stands at the grandmother's window spot behind it. `front_window` is a
  second dark block over the window.

The same rule darkens other things:

- With the GLB models loaded (only `modelId: null` props are plain shapes): in the living room the
  dinner plate, the four portraits and the television; in the kitchen the counter area, salt,
  sugar, beans and chicken; in the bedroom the room-space slab, the afternoon window and the night
  painting; in the bathroom the room-space slab and the comb.
- Without the models, also almost all the furniture, food and animals of the house.

A related slip from the same key words: `front_drinking_glass` matches `glass` and is drawn as a
shower partition.

It happens in this app and in the visual QA harness of #1591, with and without the GLB models.
`1591-next-visual-qa-needs-next-town-stage-visual-fidelity.md` reports dark architectural boxes and
a door panel over the player in other rooms; this request adds the cause.

## What I am using meanwhile

Nothing: the app draws the scenes as the packages give them.

## Order and branch

Order #1593, branch `lane/next-app/1593`.
