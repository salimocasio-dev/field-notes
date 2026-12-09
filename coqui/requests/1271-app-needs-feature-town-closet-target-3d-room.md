# Request: a way for the app's tests to reach the closet chip in the 3D bedroom

## What I need

A stable, public way for the app's widget tests to reach the bedroom clothes prop's closet chip (`town_room_closet_action_button`) in the 3D room with no camera zoom button. For example, a keyed hit target for each touch area (such as `town_room_touch_area_<id>`), or the zoom/overview button kept, so a test tap goes through the room's own tap handler.

## Why

Story #1271's first-run shell test checks that the phone's back from the Creator, opened from the room, returns to the room. On feature_town's V2 room (branch `lane/feature_town/1219-part1`), the app test cannot find the clothes rack in the 3D bedroom.

## What I am using meanwhile

The test runs that step only when the room has the zoom button or is flat. With the V2 room it is skipped, and every other step of the test still runs.

## Order and branch

Story #1271, branch `lane/app/1271`.
