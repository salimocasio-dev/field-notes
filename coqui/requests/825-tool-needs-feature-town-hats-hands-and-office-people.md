# 825: tool needs feature_town: hats, hands and the office people

## What I need

- Commit the new character pack (`creator_manifest.json` and `creator_sprites.bin`) into `packages/features/feature_town/assets/`. The command, the inputs and the sha256 values are in `tool/town_baker/README.md` (14 bodies, 10 hairs, 11 gear items).
- The new ids, which are NPC-only for now: `body_coat_medical`, `body_formal_suit`, `body_formal_dress`, `hair_ponytail`, `acc_glasses_rect`, `acc_sunglasses`, `acc_sunhat`, `acc_beanie`, `acc_tote_bag`, `acc_briefcase`. Keep them out of the Character Creator's choices. `hair_ponytail` is also a good player hairstyle, but it stays NPC-only until someone decides.
- Two new gear mounts in `CreatorGearMount`: `hat` and `hand`. All placement lives in the anchors, so the compositor draws each with its existing formula (scale = body `headRadiusPx` / gear `headRadiusPx`, the gear point `headX`, `headY` lands on the target point):
  - `acc_glasses_rect` and `acc_sunglasses` have mount `head`: draw them like `acc_glasses_round` (on the head anchor, no offset, hidden from the back, lens alpha blended).
  - `hat` (`acc_sunhat`, `acc_beanie`): draw on the head anchor with `dyOffset` 0, after the face gear and the glasses, with the accent colour. Clip the crown hair the way the cap does (`capCrownClipY`), for any hat.
  - `hand` (`acc_tote_bag`, `acc_briefcase`): draw on the body cell's right hand (`handX`, `handY`), with the accent colour. Draw it behind the body in the left view and in front of it in the other views.
- Body cells have two new fields, `handX` and `handY`, the right hand of that frame. Read them into `CreatorSpriteCell`. Old code ignores them. Check them in the loader tests.
- `hair_ponytail` needs no special case: the packer already empties the back layer of its front view and scales and raises the other views.
- Shrink the known-missing set in `town_npc_looks_test.dart` (`_notYetPacked`) to the animal only (`ani_coqui`), and let the NPCs use the new ids.

## Why

Story #825 (parent #517). These people were baked but not in the character file, so the Town dropped their gear or drew a child body: Dra. Morales, Marcos, Sr. Navarro, Lic. Beatriz (the bodies), Sofía, Marisol and Daniela (the ponytail), and the hats, glasses and bags of Mamá, Abuelo, Valeria, Tito, Sr. Navarro and Lic. Beatriz.

## What I am using meanwhile

The packer writes the new bundle into a folder outside the repo, and I looked at all of them with a local copy of the compositor (people and a six-frame walk). `feature_town` keeps the older bundle until this request is done.

## Order and branch

Order 825, branch `lane/tool/825`. Delete this request when the pack is committed and the draw rules are in.
