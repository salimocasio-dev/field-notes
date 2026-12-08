# feature_town requests five Porch hint beats for Mamá from content

## What I need

Porch `quest` dialogue rules (event `quest`, room `family_house_front`, speaker `mama`, `level` `a1`) for these five beats, so Mamá gives a different hint for each step of "everyone is thirsty":

- `hint_fetch_water`: go and get the water bottle.
- `hint_pour`: pour the water into the empty glass.
- `hint_pick_up_glass`: pick up the full glass.
- `hint_drink`: drink from the glass in your hand.
- `hint_hand_over`: give the glass to Abuela.

Each beat maps to a clip that is already recorded and costs nothing, where one fits (for example the existing water, glass and `toma` clips Mamá already says on the porch). Any beat that would need a new recording is listed for Salim's spend approval and is not recorded until he says yes.

## Why

Story `#1219`, item 1: "Ensure Mamá's hints give distinct cues for fetching, pouring, picking up, drinking, and handing over". Today every unmet step reuses a pick-up line, so Mamá says the same thing for different steps.

## What I am using meanwhile

`PorchRoomScript` speaks the beat when the pack has a matching `quest` rule (`RoomCtx.hasLine`), and otherwise the line it already uses for that step: `pickup_water`, `pickup_drinking_glass`, `verb_drink_take` and `mama_greeting`. When content adds the rules, the script picks them up with no code change.

## Order and branch

Story `#1219`, branch `lane/feature_town/1219`. The content story is for the `content` lane, after `#1215`.
