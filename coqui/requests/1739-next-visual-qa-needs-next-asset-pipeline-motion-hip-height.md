## What I need

One hip height for the learner's shared motions in the Family House test build, matched to the learner's body, or a documented per-body rest height so that the stage can adjust the `Hips.position` track.

`Hips.position` is written as recorded, and the recordings used different bodies. The learner's hips rest at about 43 cm. These clips start at:

| Motion | Hips at start |
| --- | --- |
| `house_put_down`, `house_wash_hands` | 43 cm |
| `house_drink_water`, `house_el_vaso_de_agua` | 54 cm |
| `house_pick_up`, `house_drink_juice`, `house_sit`, `house_go_to_bed` | 92 to 93 cm |

`compatibleBodies` compares joint names only, so every motion lists all five child bodies as compatible. Compare rest proportions as well.

## Why

#1739 checks contacts and grounding. The learner floats about 47 cm at the glass pick-up, 48 cm at the juice sip and 9 cm in the 54 cm clips (`E_ACTOR_FLOATING`). On the living-room chair the learner's hips are 1.03 m high: 18 cm above the top of the chair and 64 cm above its authored seat height of 0.39 m (`E_SUSTAINED_POSE_OFF`). Lowering only the hips to the rest height removed the floating and put the learner on the chair.

## What I am using meanwhile

The proof plays the clips unchanged and records the findings. The lowered-hips run is a diagnostic control only.

## Order and branch

#1739, `lane/next-visual-qa/1739`. This should land before #1751 registers these motions in the app.
