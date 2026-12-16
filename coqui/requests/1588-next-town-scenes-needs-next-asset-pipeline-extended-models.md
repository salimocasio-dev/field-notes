# Request: Optimize 29 extended Town GLB models & sync room placement inventory (`lane:next-asset-pipeline`)

## What I need

In `coqui-next/tools/asset-pipeline/profile.json` and `coqui-next/assets/manifests/model-provenance.json`, add optimization entries and provenance records (with `ratio: 0.42` simplification excluding `body_*`, WebP textures capped at `maxEdge: 512`) for the 29 verified non-starter GLB models in `EXTENDED_MODEL_CATALOG`:

- `ani_bird_tropical`
- `body_casual_tee_walking`, `body_coat_medical_walking`, `body_formal_dress_walking`, `body_formal_suit_walking`, `body_hoodie_walking`
- `ext_plaza_fountain`
- `hair_long_straight`
- `prop_bandage_box`, `prop_bills_mail`, `prop_cake_slice`, `prop_canned_food`, `prop_cash_register`, `prop_coffee_cup_takeaway`, `prop_gift_box`, `prop_iced_drink`, `prop_medicine_bottle`, `prop_menu_board`, `prop_moving_box`, `prop_office_chair`, `prop_onion`, `prop_paper_grocery_bag`, `prop_pastry_case`, `prop_shirt_stack`, `prop_shoebox`, `prop_thermometer`
- `veh_bus`, `veh_car_sedan`, `veh_food_cart`

Also sync `profile.json`'s room placement inventory for all 23 active Spanish Town rooms from `@coqui/town-scenes`'s `SCENE_MODEL_INVENTORY`.

## Why

The 6 starter Family House rooms strictly reference only the 75 models in the M16 starter pack, while the remaining 17 active Town rooms (`home_doorstep`, `colmado_interior`, `plaza_square`, `park_path`, `park_grounds`, and the 10 generic Town rooms) reference the 29 verified extended GLB models from `/Users/salimocasio/coqui-qwen/town-assets/models/`. Recording their optimized provenance and room counts enables optional Town packs to pass mobile triangle (`<= 50,000`) and texture (`<= 512px`) budgets.

## What I am using meanwhile

`@coqui/town-scenes` defines `EXTENDED_MODEL_CATALOG` with measured/42%-target triangle counts (100% for `body_*`) and `maxTextureEdge: 512` (`pack: 'town_extended'`) so `validateSceneAssetBudget` and `SCENE_MODEL_INVENTORY` validate all 23 active Town rooms deterministically.

## Order and branch

- Issue: `#1588`
- Branch: `lane/next-town-scenes/1588`
