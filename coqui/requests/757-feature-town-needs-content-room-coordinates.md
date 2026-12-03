## What I need

The content story takes these numbers from the built rooms, because the doc 34 coordinates were written before the rooms existed: every touch area rectangle (`t`, x y w h, at least 24 x 24, inside 216 x 384), the doorways (`d`), the clerk and Papa spots (`s`; the clerk stands at y 208 behind the counter's top edge at 194) and the real floor (`f`, a polygon, instead of the 20..196 box). Printed from the code with `TOWN_TABLE_FILE=/tmp/t.md flutter test test/town_room_shots_test.dart --plain-name "prints the table"` in `coqui/packages/features/feature_town`.

## Why

Story 757 builds the 3D rooms. The placeholder grids in the room JSON sit on nothing in the picture.

## What I am using meanwhile

`TownRoomVisualBundle.layout` is an effective layout: the same ids, spots and signs, each touch area on the art that shows it, the walkable polygon cut to the real floor. Everything in `feature_town` hits and highlights against it.

## Order and branch

Order 757, `lane/feature_town/757`. Needs the content lane.

## The numbers

One line per thing: `t` touch area, `d` doorway, `s` spot, `f` floor polygon; then the id and `x y w h`.

**family_house_front**

- t ta_fh_front_house 60 60 96 30
- t ta_fh_front_door 88 100 40 76
- t ta_fh_front_window 28 100 30 56
- t ta_fh_front_grandparent 58 109 24 24
- t ta_fh_front_chair 36 216 24 36
- t ta_fh_front_drinking_glass 146 216 24 24
- t ta_fh_front_water 162 216 24 24
- t ta_fh_front_juice 146 216 24 24
- d door_to_living 88 100 40 76
- d exit_to_town_map 76 330 64 50
- s spawn 108 332
- f walkable (30,196) (190,196) (190,364) (30,364)

**family_house_living**

- t ta_fh_living_mom 51 90 24 30
- t ta_fh_living_dad 73 91 24 24
- t ta_fh_living_brother 48 61 24 24
- t ta_fh_living_sister 70 61 24 24
- t ta_fh_living_baby 92 61 24 24
- t ta_fh_living_family 91 100 24 24
- t ta_fh_living_book 118 186 24 24
- t ta_fh_living_paper 92 178 24 24
- t ta_fh_living_phone 88 212 24 24
- t ta_fh_living_computer 134 186 24 24
- t ta_fh_living_television 30 222 24 24
- t ta_fh_living_lamp 148 179 24 24
- t ta_fh_living_dinner 104 212 24 24
- t ta_fh_living_sofa 51 166 70 38
- t ta_fh_living_table 72 223 56 39
- t ta_fh_living_chair 168 268 24 36
- d door_to_patio 122 90 42 86
- d door_to_kitchen 9 117 21 168
- d door_to_bedroom 172 98 20 146
- d door_to_bathroom 196 137 20 173
- d door_to_front 84 346 48 38
- s spawn 108 334
- s papa 176 254
- f walkable (20,291) (41,196) (175,196) (196,291) (196,364) (20,364)

**family_house_kitchen**

- t ta_fh_kitchen_kitchen 124 100 40 50
- t ta_fh_kitchen_table 110 241 72 51
- t ta_fh_kitchen_plate 109 233 24 24
- t ta_fh_kitchen_cup 122 229 24 24
- t ta_fh_kitchen_spoon 135 228 24 24
- t ta_fh_kitchen_fork 135 228 24 24
- t ta_fh_kitchen_knife 135 228 24 24
- t ta_fh_kitchen_food 126 142 24 24
- t ta_fh_kitchen_pot 98 141 24 24
- t ta_fh_kitchen_rice 44 87 24 24
- t ta_fh_kitchen_beans 46 65 24 24
- t ta_fh_kitchen_chicken 80 142 24 24
- t ta_fh_kitchen_egg 64 64 24 24
- t ta_fh_kitchen_salt 96 88 24 24
- t ta_fh_kitchen_milk 50 140 24 24
- t ta_fh_kitchen_cheese 65 143 24 24
- t ta_fh_kitchen_bread 146 230 24 24
- t ta_fh_kitchen_butter 165 230 24 24
- t ta_fh_kitchen_fruit 140 140 24 24
- t ta_fh_kitchen_banana 157 136 24 24
- t ta_fh_kitchen_apple 152 145 24 24
- t ta_fh_kitchen_orange 163 145 24 24
- t ta_fh_kitchen_coffee 62 89 24 24
- t ta_fh_kitchen_sugar 80 89 24 24
- t ta_fh_kitchen_fridge 30 142 32 58
- d door_to_living 84 346 48 38
- s spawn 108 334
- s papa 162 266
- f walkable (20,260) (31,196) (185,196) (196,260) (196,364) (20,364)

**family_house_bedroom**

- t ta_fh_bedroom_bedroom 84 346 48 38
- t ta_fh_bedroom_bed 36 174 92 56
- t ta_fh_bedroom_pillow 100 188 24 24
- t ta_fh_bedroom_clothes 29 224 42 40
- t ta_fh_bedroom_electricity 74 86 24 24
- t ta_fh_bedroom_lamp 128 186 24 24
- t ta_fh_bedroom_morning 139 191 24 24
- t ta_fh_bedroom_afternoon 46 61 24 24
- t ta_fh_bedroom_night 68 61 24 24
- d door_to_living 84 346 48 38
- s spawn 108 334
- f walkable (20,260) (31,196) (185,196) (196,260) (196,364) (20,364)

**family_house_bathroom**

- t ta_fh_bathroom_bathroom 84 346 48 38
- t ta_fh_bathroom_shower 34 132 46 92
- t ta_fh_bathroom_soap 76 145 24 24
- t ta_fh_bathroom_brush 124 147 24 24
- t ta_fh_bathroom_tooth 76 145 24 24
- t ta_fh_bathroom_mirror 102 104 24 42
- t ta_fh_bathroom_comb 86 147 24 24
- t ta_fh_bathroom_towel 136 145 24 24
- d door_to_living 84 346 48 38
- s spawn 108 334
- f walkable (20,260) (31,196) (185,196) (196,260) (196,364) (20,364)

**family_house_patio**

- t ta_fh_patio_boy 54 73 24 24
- t ta_fh_patio_girl 76 73 24 24
- t ta_fh_patio_friend 65 101 24 24
- t ta_fh_patio_flower 69 206 26 30
- t ta_fh_patio_sun 138 24 26 26
- t ta_fh_patio_tree 127 88 89 92
- t ta_fh_patio_ball 92 253 24 24
- d door_to_living 84 346 48 38
- s spawn 108 334
- f walkable (20,196) (196,196) (196,364) (20,364)

**home_living**

- t ta_living_sofa 33 170 70 38
- t ta_living_table 77 218 46 32
- t ta_living_chair 128 226 24 36
- t ta_living_lamp 76 215 24 24
- t ta_living_fan 164 228 24 34
- t ta_living_bed 113 169 74 45
- t ta_living_window 100 64 42 82
- t ta_living_door 84 346 48 38
- t ta_living_key 104 208 24 24
- d door_to_kitchen 9 117 21 168
- d door_to_doorstep 84 346 48 38
- s spawn 108 290
- f walkable (20,291) (42,194) (174,194) (196,291) (196,364) (20,364)

**home_kitchen**

- t ta_kitchen_fridge 18 142 32 58
- t ta_kitchen_stove 96 158 32 42
- t ta_kitchen_sink 128 150 48 50
- t ta_kitchen_drawer 128 150 48 50
- t ta_kitchen_trash 166 270 24 26
- t ta_kitchen_coffee 80 140 24 24
- t ta_kitchen_water 156 140 24 24
- t ta_kitchen_bread 66 144 24 24
- d door_to_living 84 346 48 38
- s spawn 108 310
- f walkable (22,248) (31,196) (185,196) (194,248) (194,360) (22,360)

**home_doorstep**

- t ta_doorstep_balcony 34 70 148 30
- t ta_doorstep_carport 2 100 110 164
- t ta_doorstep_hallway 116 110 40 66
- t ta_doorstep_stairs 110 188 52 24
- t ta_doorstep_bill 156 193 24 24
- t ta_doorstep_phone 167 191 24 24
- t ta_doorstep_car 12 228 84 54
- t ta_doorstep_key 178 190 24 24
- d door_to_living 116 110 40 66
- d exit_to_town_map 70 346 76 38
- s spawn 108 250
- f walkable (22,216) (190,216) (190,362) (22,362)

**colmado_interior**

- t ta_colmado_bread 114 137 24 24
- t ta_colmado_water 158 133 24 24
- t ta_colmado_chicken 40 107 24 24
- t ta_colmado_bun 114 137 24 24
- t ta_colmado_coffee 74 133 24 24
- t ta_colmado_milk 140 159 24 24
- t ta_colmado_rice 38 131 24 24
- t ta_colmado_beans 58 107 24 24
- t ta_colmado_butter 158 163 24 24
- t ta_colmado_cheese 140 136 24 24
- t ta_colmado_egg 94 134 24 24
- t ta_colmado_cake 104 183 24 24
- t ta_colmado_apple 20 218 24 24
- t ta_colmado_orange 46 218 24 24
- t ta_colmado_banana 75 218 24 24
- t ta_colmado_avocado 20 249 24 24
- t ta_colmado_pineapple 78 104 24 24
- t ta_colmado_lime 98 106 24 24
- t ta_colmado_onion 74 251 24 24
- t ta_colmado_plantain 116 108 24 24
- t ta_colmado_tomato 46 250 24 24
- t ta_colmado_potato 40 79 24 24
- t ta_colmado_hot_sauce 60 76 24 24
- t ta_colmado_juice 140 107 24 24
- t ta_colmado_soda 158 107 24 24
- t ta_colmado_beer 82 76 24 24
- t ta_colmado_can 56 134 24 24
- t ta_colmado_box 102 76 24 24
- d door_to_town_map 84 346 48 38
- s spawn 108 330
- s clerk 108 208
- s colmado_clerk 112 208
- f walkable (24,238) (190,238) (192,266) (192,364) (24,364)

**plaza_square**

- t ta_plaza_bench 24 203 56 37
- t ta_plaza_shaved_ice 136 186 24 24
- t ta_plaza_ice_cream 164 185 24 24
- t ta_plaza_tree 0 80 89 92
- t ta_plaza_flower 49 154 26 30
- t ta_plaza_guitar 78 227 24 24
- t ta_plaza_cloud 8 24 40 24
- t ta_plaza_wind 4 82 60 46
- t ta_plaza_music 58 194 24 24
- t ta_plaza_baseball 45 269 24 24
- t ta_plaza_calendar 9 224 24 24
- t ta_plaza_kiosk 184 220 24 26
- d exit_to_town_map 70 348 76 36
- s spawn 108 328
- f walkable (20,194) (196,194) (196,362) (20,362)
