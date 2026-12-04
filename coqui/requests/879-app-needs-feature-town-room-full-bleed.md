# app needs feature_town: the room and the town map to fill the tab

## What I need

In the room and the town map:

- the picture drawn edge to edge, behind the shell's chips and tab bar, with only the controls kept inside the
  `MediaQuery` padding it is given;
- the room's pills shrinking (or wrapping) to what fits in the row under the chips, at large text too.

## Why

The Noche home has the picture edge to edge behind the language chip and the bar. Today both screens draw the picture in
a boxed stage under their own wrap of pills, so inside the shell the box is smaller than before: in the room, the home
sign at the top of the scene can be out of the camera's view. Separately, at twice the text size the room's outline pills
are wider than their row and overflow (320 to 412 logical pixels wide, `es`, `fr` and `ar`), with or without the shell.

## What I am using meanwhile

The shell pads the Town: the chips' height at the top, the bar's at the bottom. The app's phone-layout test lets only
the room's pill overflow by at text scale 2.

## Order and branch

879, `lane/app/879`.
