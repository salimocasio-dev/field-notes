# Request: Whole-phrase clips for Mamá's template lines on Day 1

## What I need

In the Town pack (`content/town/es/audio_manifest.json`, linked from `dialogue_rules.json`), a clip for each of Mamá's template lines that the Day-1 slice matches. The dry run of `dart run tool/make_town_audio.dart --slice day1` lists them (six rules):

- `rule_a1_mama_intro_countable_pl` and `rule_a1_mama_intro_countable`: the "here is the door" style lines ("Mira, aquí está {item:article} {item:singular}.");
- `rule_a1_mama_listen_countable_pl`, `rule_a1_mama_listen_countable`, `rule_a1_mama_listen_drink_m` and `rule_a1_mama_listen_drink_f`: the "where is the door?" style prompts ("¿Dónde está {item:article} {item:singular}?").

These have `{item:...}` slots and no `clipId`, so they stay silent: on Day 1 neither "here is the door" nor "where is the door?" is spoken.

Please add whole-phrase clips, never stitched from parts, for the items of the two Day-1 rooms (`family_house_front`, `family_house_living`), add them to `audio_manifest.json` as Wave 1, and link them from the rules or the items so the engine can find them.

This adds to the recording estimate. The whole of Wave 1 must stay within Salim's approved cap of $0.29 (`approvedCapUsd` in `coqui/tool/town_audio/plan.dart`). Please give the new clip count and seconds so the dry run can price them.

## Why

Story #796. Page 34, section 1.1, beat 2: "Mamá kneels to prompt one item at a time". The engine fires `intro` and `prompt` for these. Without a clip, they are silent.

## What I am using meanwhile

The tool reports these rules and records nothing for them. The engine renders the text and does not speak it.

## Order and branch

- Order: #796
- Branch: `lane/tool/796`
