import { FAMILY_HOUSE_ROOMS as rooms, type FamilyHouseRoom, type FamilyHouseStep, type HouseDraw, type HouseNeed } from './family-house-steps';

export type HousePhase = 'task' | 'intro' | 'turn' | 'resolve' | 'settle' | 'sleep';
type HouseFields = Readonly<Record<string, boolean | number | string | null>>;
export type HouseChoice = 'yes' | 'no';

export type HouseTrigger =
  | { readonly kind: 'prop' | 'npc' | 'door'; readonly ids: readonly string[] }
  | { readonly kind: 'arrive' | 'useHeld' | 'timeout' | 'sleep' | 'finish' }
  | { readonly kind: 'choice'; readonly option: HouseChoice };

export interface HouseEdge {
  readonly on: HouseTrigger;
  readonly from?: HousePhase;
  readonly next?: FamilyHouseStep;
  readonly phase?: HousePhase;
  readonly beats?: readonly string[];
  readonly held?: string | null;
  readonly requireHeld?: string | null;
  readonly canUseHeld?: boolean;
  readonly met?: readonly string[];
  readonly check?: string;
  readonly need?: HouseNeed;
  readonly set?: HouseFields;
  readonly draws?: readonly HouseDraw[];
  readonly drawOnArrival?: boolean;
  readonly when?: HouseFields;
}

export interface FamilyHouseStepSpec {
  readonly room: FamilyHouseRoom;
  readonly doorway?: 'guided' | 'unhelped';
  readonly prompt?: readonly string[];
  readonly startIn?: HousePhase;
  readonly help?: string;
  readonly wrong?: readonly { readonly on: HouseTrigger; readonly beat: string }[];
  readonly turn?: { readonly kind: 'tutorial' | 'plain' | 'elige' | 'choice'; readonly after?: readonly string[] };
  readonly edges: readonly HouseEdge[];
}

export type FamilyHouseGraph = Readonly<Record<FamilyHouseStep, FamilyHouseStepSpec>>;

const prop = (...ids: string[]): HouseTrigger => ({ kind: 'prop', ids });
const npc = (...ids: string[]): HouseTrigger => ({ kind: 'npc', ids });
const door: HouseTrigger = { kind: 'door', ids: ['door_to_living'] };
const useHeld: HouseTrigger = { kind: 'useHeld' };
const arrive: HouseTrigger = { kind: 'arrive' };
const finish: HouseTrigger = { kind: 'finish' };
const timeout: HouseTrigger = { kind: 'timeout' };
const choice = (option: HouseChoice): HouseTrigger => ({ kind: 'choice', option });
const water = prop('porch_table_water');
const juice = prop('porch_table_juice');
const shutters = prop('porch_shutters');
const smallPlants = prop('plant_small_pot_1', 'plant_small_pot_2');
const glass = prop('porch_chair_empty_glass');
const chair = prop('porch_chair_kid', 'porch_chair_mama', 'porch_chair_1', 'porch_chair_2');
const house = prop('ta_fh_front_house');
const wrongHouseProps = prop(
  'porch_chair_kid', 'porch_chair_mama', 'porch_chair_1', 'porch_chair_2',
  'porch_side_table', 'porch_table_water', 'porch_table_juice', 'porch_umbrella',
  'porch_chair_empty_glass', 'plant_big_planter', 'plant_small_pot_1', 'plant_small_pot_2', 'plant_window_box',
);
const abuela = npc('abuela');
const mama = npc('mama');
const papa = npc('papa');
const sofia = npc('hermana');
const guineo = prop('kitchen_guineo');
const sink = prop('bathroom_sink');
const ballBig = prop('patio_ball_big');
const ballSmall = prop('patio_ball_small');
const wrong = (on: HouseTrigger, beat: string) => ({ on, beat });
const pickWater = (next: FamilyHouseStep): HouseEdge =>
  ({ on: water, next, held: 'item_water', met: ['item_water'] });
const pickJuice = (next: FamilyHouseStep): HouseEdge =>
  ({ on: juice, next, held: 'item_juice', met: ['item_juice'] });

// family_house_quests_{front,house,house_end}.dart, family_house_beats.dart
// Prompt arrays run on step entry. Edge beats run before the next prompt or phase.
export const FAMILY_HOUSE_GRAPH: FamilyHouseGraph = {
  q0SayMami: { room: rooms.front, turn: { kind: 'tutorial' }, edges: [
    { on: mama, phase: 'intro', beats: ['q00_1_u1'] },
    { on: finish, from: 'resolve', next: 'q1TapDoor' },
  ] },
  q1TapDoor: { room: rooms.front, prompt: ['q01_1_u1', 'q01_1_u2'], help: 'q01_1_h1', edges: [
    { on: house, beats: ['q01_1_u2'] },
    { on: door, next: 'q1TapWindow', met: ['item_door', 'verb_knock'], beats: ['q01_1_u3'] },
  ] },
  q1TapWindow: { room: rooms.front, prompt: ['q01_2_u1'], help: 'q01_2_h1', edges: [
    { on: shutters, next: 'q1MeetAbuela', met: ['item_window'], beats: ['q01_2_u2'], set: { porchShutters: 'open', abuelaAt: 'at_window' } },
  ] },
  q1MeetAbuela: { room: rooms.front, help: 'q01_3_h1', turn: { kind: 'plain', after: ['q01_3_u2', 'q01_3_u3', 'q01_3_u4'] }, edges: [
    { on: abuela, phase: 'intro', need: 'talk', met: ['item_grandmother'] },
    { on: finish, from: 'resolve', next: 'q1TapWindowAgain', set: { porchShutters: 'closed', abuelaAt: 'inside' } },
  ] },
  q1TapWindowAgain: { room: rooms.front, prompt: ['q01_4_u1', 'q01_4_u2', 'q01_4_u3'], help: 'q01_4_h1', edges: [
    { on: shutters, phase: 'resolve', met: ['item_grandmother'], beats: ['q01_4_u4'], set: { porchShutters: 'open', abuelaAt: 'at_window' } },
    { on: finish, from: 'resolve', next: 'q2HowAreYou' },
  ] },
  q2HowAreYou: { room: rooms.front, prompt: ['q02_1_u1'], startIn: 'intro', turn: { kind: 'plain', after: ['q02_1_u3'] }, edges: [
    { on: finish, from: 'resolve', next: 'q2OpenDoor' },
  ] },
  q2OpenDoor: { room: rooms.front, prompt: ['q02_2_u1'], help: 'q02_2_h1', edges: [
    { on: door, next: 'q2CloseDoor', met: ['verb_open'], beats: ['q02_2_u2'], set: { porchDoor: 'open', abuelaAt: 'porch' } },
  ] },
  q2CloseDoor: { room: rooms.front, prompt: ['q02_3_u1'], edges: [
    { on: door, next: 'q3PickWater1', met: ['verb_close'], beats: ['q02_3_u2'], set: { porchDoor: 'closed', porchShutters: 'closed' } },
  ] },
  q3PickWater1: { room: rooms.front, prompt: ['q03_1_u1', 'q03_1_u2'], wrong: [wrong(juice, 'q03_1_h1')], edges: [pickWater('q3GiveAbuela1')] },
  q3GiveAbuela1: { room: rooms.front, edges: [
    { on: abuela, next: 'q3PickWater2', requireHeld: 'item_water', held: null, met: ['verb_drink_take'], need: 'thirst_water', beats: ['q03_2_u2', 'q03_2_u3'] },
  ] },
  q3PickWater2: { room: rooms.front, prompt: ['q03_3_u1'], wrong: [wrong(juice, 'q03_3_h1')], edges: [pickWater('q3GiveAbuela2')] },
  q3GiveAbuela2: { room: rooms.front, edges: [
    { on: abuela, next: 'q4PickJuice', requireHeld: 'item_water', held: null, beats: ['q03_4_u1'] },
  ] },
  q4PickJuice: { room: rooms.front, prompt: ['q04_1_u1', 'q04_1_u2'], wrong: [wrong(water, 'q04_1_h1')], edges: [pickJuice('q4GiveAbuela')] },
  q4GiveAbuela: { room: rooms.front, edges: [
    { on: abuela, next: 'q4PickJuiceMama', requireHeld: 'item_juice', held: null, beats: ['q04_2_u1', 'q04_2_u2'] },
  ] },
  q4PickJuiceMama: { room: rooms.front, prompt: ['q04_2_u3'], wrong: [wrong(water, 'q04_3_h1')], edges: [pickJuice('q4GiveMamaJuice')] },
  q4GiveMamaJuice: { room: rooms.front, edges: [
    { on: mama, next: 'q4PickWaterMama', requireHeld: 'item_juice', held: null, beats: ['q04_4_u1', 'q04_4_u2'] },
  ] },
  q4PickWaterMama: { room: rooms.front, prompt: ['q04_5_u1'], wrong: [wrong(juice, 'q04_5_h1')], edges: [pickWater('q4GiveMamaWater')] },
  q4GiveMamaWater: { room: rooms.front, edges: [
    { on: mama, next: 'q5PickWater1', requireHeld: 'item_water', held: null, beats: ['q04_6_u1'] },
  ] },
  q5PickWater1: { room: rooms.front, prompt: ['q05_1_u1'], wrong: [wrong(juice, 'q05_1_h1')], edges: [pickWater('q5WaterBig')] },
  q5WaterBig: { room: rooms.front, prompt: ['q05_2_u1'], edges: [
    { on: prop('plant_big_planter'), next: 'q5TapSmall', requireHeld: 'item_water', held: null, met: ['adj_big'], beats: ['q05_2_u2'], set: { plantBig: 'watered' } },
  ] },
  q5TapSmall: { room: rooms.front, prompt: ['q05_3_u1'], edges: [
    { on: smallPlants, next: 'q5PickWater2', met: ['adj_small'], beats: ['q05_3_u2'] },
  ] },
  q5PickWater2: { room: rooms.front, prompt: ['q05_4_u1'], wrong: [wrong(juice, 'q05_4_h1')], edges: [pickWater('q5WaterSmall')] },
  q5WaterSmall: { room: rooms.front, turn: { kind: 'plain' }, edges: [
    { on: prop('plant_small_pot_1'), phase: 'intro', requireHeld: 'item_water', held: null, beats: ['q05_5_u1', 'q05_5_u2'], set: { plantSmall1: 'watered' } },
    { on: prop('plant_small_pot_2'), phase: 'intro', requireHeld: 'item_water', held: null, beats: ['q05_5_u1', 'q05_5_u2'], set: { plantSmall2: 'watered' } },
    { on: finish, from: 'resolve', next: 'q6NeedThirst', set: { abuelaHeldItemId: 'item_water', porchTableWater: 'hidden' } },
  ] },
  q6NeedThirst: { room: rooms.front, help: 'q06_1_h2', wrong: [wrong(juice, 'q06_1_h1')], edges: [
    { on: abuela, next: 'q6AskWater', need: 'thirst_water' },
  ] },
  q6AskWater: { room: rooms.front, prompt: ['q06_2_u1'], startIn: 'intro', turn: { kind: 'plain', after: ['q06_2_u3'] }, edges: [
    { on: finish, from: 'resolve', next: 'q6DrinkWater', held: 'item_water', canUseHeld: true, set: { abuelaHeldItemId: null } },
  ] },
  q6DrinkWater: { room: rooms.front, edges: [
    { on: useHeld, next: 'q6JuiceOffer', requireHeld: 'item_water', held: null, beats: ['q06_3_u1'], set: { abuelaHeldItemId: 'item_juice' } },
  ] },
  q6JuiceOffer: { room: rooms.front, prompt: ['q06_4_u1'], startIn: 'intro', turn: { kind: 'elige' }, edges: [
    { on: choice('yes'), from: 'turn', next: 'q6DrinkJuice', held: 'item_juice', canUseHeld: true, beats: ['q06_4_u3'], set: { q06ChoseYes: true, abuelaHeldItemId: null } },
    { on: abuela, from: 'turn', next: 'q6DrinkJuice', held: 'item_juice', canUseHeld: true, beats: ['q06_4_u2', 'q06_4_u3'], met: ['adv_yes'], set: { q06ChoseYes: true, abuelaHeldItemId: null } },
    { on: choice('no'), from: 'turn', phase: 'settle', beats: ['q06_4_u5'], set: { q06ChoseYes: false, q06DeclineWalkPending: true } },
    { on: timeout, from: 'settle', phase: 'resolve', beats: ['q06_4_u6', 'q06_4_u7'], set: { abuelaHeldItemId: null } },
    { on: finish, from: 'resolve', next: 'q7PickGlass', set: { q06DeclineWalkPending: false, porchChairEmptyGlass: 'on_chair' } },
  ] },
  q6DrinkJuice: { room: rooms.front, help: 'q06_5_h1', edges: [
    { on: useHeld, next: 'q7PickGlass', requireHeld: 'item_juice', held: null, beats: ['q06_5_u1', 'q06_5_u2'], set: { porchChairEmptyGlass: 'on_chair' } },
  ] },
  q7PickGlass: { room: rooms.front, prompt: ['q07_1_u1'], edges: [
    { on: glass, next: 'q7PutGlass', held: 'item_drinking_glass', met: ['item_drinking_glass'], set: { porchChairEmptyGlass: 'held' } },
  ] },
  q7PutGlass: { room: rooms.front, prompt: ['q07_2_u1'], edges: [
    { on: prop('porch_side_table', 'porch_table_water', 'porch_table_juice'), next: 'q7Goodbye', requireHeld: 'item_drinking_glass', held: null, beats: ['q07_2_u2'], set: { porchChairEmptyGlass: 'on_table' } },
  ] },
  q7Goodbye: { room: rooms.front, turn: { kind: 'plain', after: ['q07_3_u3'] }, edges: [
    { on: abuela, phase: 'intro', beats: ['q07_3_u1'] },
    { on: finish, from: 'resolve', next: 'q7CheckVentana', set: { abuelaAt: 'inside', porchShutters: 'closed' } },
  ] },
  q7CheckVentana: { room: rooms.front, prompt: ['q07_4_u1'], help: 'q07_4_h2', wrong: [wrong(door, 'q07_4_h1')], edges: [
    { on: shutters, next: 'q7CloseWindow', check: 'item_window', beats: ['q07_4_u2'], set: { porchShutters: 'open', abuelaAt: 'at_window' } },
  ] },
  q7CloseWindow: { room: rooms.front, prompt: ['q07_5_u1'], edges: [
    { on: shutters, next: 'q7OpenWindow', met: ['verb_close'], beats: ['q07_5_u2'], set: { porchShutters: 'closed', abuelaAt: 'inside' } },
  ] },
  q7OpenWindow: { room: rooms.front, prompt: ['q07_6_u1'], edges: [
    { on: shutters, next: 'q7CloseWindowFinal', met: ['verb_open'], beats: ['q07_6_u2'], set: { porchShutters: 'open', abuelaAt: 'at_window' } },
  ] },
  q7CloseWindowFinal: { room: rooms.front, prompt: ['q07_7_u1'], edges: [
    { on: shutters, next: 'q8TapHouse', met: ['verb_close'], beats: ['q07_7_u2'], set: { porchShutters: 'closed', abuelaAt: 'inside' } },
  ] },
  q8TapHouse: { room: rooms.front, prompt: ['q08_1_u1'], edges: [
    { on: house, next: 'q8CheckPuerta', met: ['item_house'], beats: ['q08_1_u2'] },
    { on: door, next: 'q8CheckPuerta', met: ['item_house'], beats: ['q08_1_u2'] },
  ] },
  q8CheckPuerta: { room: rooms.front, prompt: ['q08_2_u1'], help: 'q08_2_h2', wrong: [wrong(shutters, 'q08_2_h1')], edges: [
    { on: door, next: 'q8GreetPapi', check: 'item_door', set: { porchShutters: 'open', papaAt: 'at_window' } },
  ] },
  q8GreetPapi: { room: rooms.front, prompt: ['q08_3_u1'], help: 'q08_3_h1', turn: { kind: 'plain', after: ['q08_3_u3'] }, edges: [
    { on: papa, phase: 'intro', need: 'talk', met: ['item_dad'] },
    { on: finish, from: 'resolve', next: 'q8OpenDoorPapi', set: { papaAt: 'inside' } },
  ] },
  q8OpenDoorPapi: { room: rooms.front, prompt: ['q08_4_u1'], help: 'q08_4_h1', wrong: [wrong(shutters, 'q08_4_h1')], edges: [
    { on: door, next: 'q8EnterLiving', met: ['verb_open'], beats: ['q08_4_u2', 'q08_4_u3', 'q08_4_u4'], set: { porchDoor: 'open' } },
  ] },
  q8EnterLiving: { room: rooms.living, doorway: 'guided', prompt: ['q08_5_u1'], edges: [
    { on: arrive, next: 'q9EnterKitchen', need: 'hungry', set: { porchDoor: 'closed', abuelaAt: 'kitchen' } },
  ] },
  q9EnterKitchen: { room: rooms.kitchen, doorway: 'guided', prompt: ['q09_1_u1'], edges: [
    { on: arrive, next: 'q9CheckAbuela', met: ['item_kitchen'] },
  ] },
  q9CheckAbuela: { room: rooms.kitchen, prompt: ['q09_2_u1'], help: 'q09_2_h1', wrong: [wrong(mama, 'q09_2_h1')], edges: [
    { on: abuela, next: 'q9HungryChoice', check: 'item_grandmother', beats: ['q09_2_u2'] },
  ] },
  q9HungryChoice: { room: rooms.kitchen, prompt: ['q09_3_u1'], startIn: 'intro', turn: { kind: 'elige' }, edges: [
    { on: choice('yes'), from: 'turn', next: 'q9TakeGuineo', beats: ['q09_3_u3'], set: { q09ChoseYes: true, guineoBunch: 3, kitchenGuineo: 'offered', abuelaHeldItemId: 'item_banana' } },
    { on: choice('no'), from: 'turn', next: 'q10PickGuineo', beats: ['q09_3_u5'], set: { q09ChoseYes: false, guineoBunch: 4, kitchenGuineo: 'on_table', abuelaHeldItemId: null } },
  ] },
  q9TakeGuineo: { room: rooms.kitchen, prompt: ['q09_4_u1'], help: 'q09_4_h1', edges: [
    { on: guineo, next: 'q9EatGuineo', held: 'item_banana', canUseHeld: true, met: ['item_banana', 'verb_drink_take'], set: { kitchenGuineo: 'held', abuelaHeldItemId: null } },
    { on: abuela, next: 'q9EatGuineo', held: 'item_banana', canUseHeld: true, met: ['item_banana', 'verb_drink_take'], set: { kitchenGuineo: 'held', abuelaHeldItemId: null } },
  ] },
  q9EatGuineo: { room: rooms.kitchen, edges: [
    { on: useHeld, next: 'q9AnotherGuineo', requireHeld: 'item_banana', held: null, beats: ['q09_5_u1', 'q09_5_u2', 'q09_5_u3'], set: { kitchenGuineo: 'offered', guineoBunch: 2, abuelaHeldItemId: 'item_banana' } },
  ] },
  q9AnotherGuineo: { room: rooms.kitchen, prompt: ['q09_6_u1'], startIn: 'intro', turn: { kind: 'choice' }, edges: [
    ...[choice('yes'), guineo, abuela].map((on): HouseEdge => ({
      on, from: 'turn', next: 'q9EatSecondGuineo', held: 'item_banana', canUseHeld: true, met: ['adv_yes'], beats: ['q09_6_u2', 'q09_6_u3'], set: { q09ChoseAnother: true, kitchenGuineo: 'held', abuelaHeldItemId: null },
    })),
    { on: choice('no'), from: 'turn', next: 'q10PickGuineo', met: ['adv_no'], beats: ['q09_6_u4', 'q09_6_u5'], set: { q09ChoseAnother: false, kitchenGuineo: 'on_table', guineoBunch: 3, abuelaHeldItemId: null } },
  ] },
  q9EatSecondGuineo: { room: rooms.kitchen, edges: [
    { on: useHeld, next: 'q10PickGuineo', requireHeld: 'item_banana', held: null, beats: ['q09_7_u1'], set: { kitchenGuineo: 'eaten' } },
  ] },
  q10PickGuineo: { room: rooms.kitchen, prompt: ['q10_1_u2'], edges: [
    { on: guineo, next: 'q10GivePapaGuineo', requireHeld: null, held: 'item_banana', met: ['item_banana'], set: { kitchenGuineo: 'held' } },
  ] },
  q10GivePapaGuineo: { room: rooms.living, doorway: 'guided', turn: { kind: 'plain', after: ['q10_2_u4'] }, edges: [
    { on: papa, phase: 'intro', requireHeld: 'item_banana', held: null, beats: ['q10_2_u1', 'q10_2_u2'], set: { kitchenGuineo: 'given' } },
    { on: finish, from: 'resolve', next: 'q10GoFrontJuice', set: { porchDoor: 'open' } },
  ] },
  q10GoFrontJuice: { room: rooms.front, doorway: 'unhelped', prompt: ['q10_3_u1'], help: 'q10_3_h2', wrong: [wrong(water, 'q10_3_h1')], edges: [
    { on: juice, next: 'q10GivePapaJuice', held: 'item_juice', check: 'item_juice' },
  ] },
  q10GivePapaJuice: { room: rooms.living, doorway: 'guided', prompt: ['q10_4_u1'], edges: [
    { on: papa, next: 'q11NeedMessy', requireHeld: 'item_juice', held: null, beats: ['q10_4_u2', 'q10_4_u3'], set: { livingEmptyGlass: 'on_sofa' } },
  ] },
  q11NeedMessy: { room: rooms.living, prompt: ['q11_1_u1'], help: 'q11_1_h1', edges: [
    { on: prop('living_empty_glass'), requireHeld: null, held: 'item_drinking_glass', met: ['item_drinking_glass'], set: { livingEmptyGlass: 'held' } },
    { on: prop('living_table'), next: 'q11SitKidChair', requireHeld: 'item_drinking_glass', held: null, need: 'messy_thing', beats: ['q11_1_u2'], set: { livingEmptyGlass: 'on_table' } },
  ] },
  q11SitKidChair: { room: rooms.living, prompt: ['q11_2_u1'], edges: [
    { on: prop('living_chair'), next: 'q11MamaChair', need: 'tired', met: ['item_chair'], beats: ['q11_2_u2'], set: { playerSeatId: 'living_chair_seat', playerSeatRoomId: rooms.living } },
  ] },
  q11MamaChair: { room: rooms.living, prompt: ['q11_3_u1'], edges: [
    { on: prop('living_chair'), next: 'q11KidSofa', met: ['verb_sit_down'], beats: ['q11_3_u2'], set: { playerSeatId: null, playerSeatRoomId: null, mamaSeatId: 'living_chair_seat', mamaSeatRoomId: rooms.living } },
  ] },
  q11KidSofa: { room: rooms.living, prompt: ['q11_4_u1'], edges: [
    { on: prop('living_sofa'), next: 'q12GoFrontWater', met: ['verb_sit_down', 'item_sofa'], beats: ['q11_4_u2'], set: { papaLivingSeatId: 'living_papa_sofa_seat' } },
  ] },
  q12GoFrontWater: { room: rooms.front, doorway: 'unhelped', prompt: ['q12_1_u1'], help: 'q12_1_h2', wrong: [wrong(juice, 'q12_1_h1')], edges: [
    { on: water, next: 'q12GoPatio', held: 'item_water', check: 'item_water' },
  ] },
  q12GoPatio: { room: rooms.patio, doorway: 'guided', prompt: ['q12_2_u1'], edges: [
    { on: arrive, next: 'q12MeetSofia', drawOnArrival: true },
  ] },
  q12MeetSofia: { room: rooms.patio, prompt: ['q12_3_u1'], turn: { kind: 'plain', after: ['q12_3_u3'] }, edges: [
    { on: sofia, phase: 'intro', met: ['item_sister'] },
    { on: finish, from: 'resolve', next: 'q12WaterFlowers' },
  ] },
  q12WaterFlowers: { room: rooms.patio, edges: [
    { on: prop('patio_flowers'), next: 'q12WantPlay', requireHeld: 'item_water', held: null, met: ['item_flower'], beats: ['q12_4_u1'], set: { patioFlowers: 'watered' } },
  ] },
  q12WantPlay: { room: rooms.patio, prompt: ['q12_5_u1'], startIn: 'intro', turn: { kind: 'elige' }, edges: [
    ...[choice('yes'), ballBig, ballSmall].map((on): HouseEdge => ({
      on, from: 'turn', next: 'q12Ball1', met: ['adv_yes'],
      beats: on.kind === 'choice' ? [] : ['q12_5_u2'], set: { q12ChosePlay: true },
    })),
    { on: choice('no'), from: 'turn', next: 'q12SofiaPlays', beats: ['q12_5_u4'], set: { q12ChosePlay: false, patioBallBig: 'bouncing' } },
  ] },
  q12Ball1: { room: rooms.patio, edges: [
    { on: ballBig, draws: ['GG', 'GP'], next: 'q12Ball2', check: 'adj_big', beats: ['q12_6_u3'] },
    { on: ballSmall, draws: ['PG', 'PP'], next: 'q12Ball2', check: 'adj_small', beats: ['q12_6_u4'] },
  ] },
  q12Ball2: { room: rooms.patio, edges: [
    { on: ballBig, draws: ['GG'], next: 'q12Ball3', beats: ['q12_7_u3'] },
    { on: ballBig, draws: ['PG'], next: 'q12Goodbye', check: 'adj_big', beats: ['q12_7_u3'] },
    { on: ballSmall, draws: ['PP'], next: 'q12Ball3', beats: ['q12_7_u4'] },
    { on: ballSmall, draws: ['GP'], next: 'q12Goodbye', check: 'adj_small', beats: ['q12_7_u4'] },
  ] },
  q12Ball3: { room: rooms.patio, edges: [
    { on: ballSmall, draws: ['GG'], next: 'q12Goodbye', beats: ['q12_8_u3'] },
    { on: ballBig, draws: ['PP'], next: 'q12Goodbye', beats: ['q12_8_u4'] },
  ] },
  q12SofiaPlays: { room: rooms.patio, startIn: 'settle', prompt: ['q12_9_u1'], edges: [
    { on: timeout, from: 'settle', next: 'q12Goodbye', set: { patioBallBig: 'idle' } },
  ] },
  q12Goodbye: { room: rooms.patio, turn: { kind: 'plain', after: ['q12_10_u3'] }, edges: [
    { on: sofia, phase: 'intro', beats: ['q12_10_u1'] },
    { on: finish, from: 'resolve', next: 'q13GoBath' },
  ] },
  q13GoBath: { room: rooms.bathroom, doorway: 'guided', prompt: ['q13_1_u1'], edges: [
    { on: arrive, next: 'q13WashHands', need: 'messy_self' },
  ] },
  q13WashHands: { room: rooms.bathroom, prompt: ['q13_2_u1'], edges: [
    { on: sink, next: 'q13NeedHungry', beats: ['q13_2_u2'], set: { bathroomSink: 'idle', kitchenGuineo: 'on_table' } },
  ] },
  q13NeedHungry: { room: rooms.kitchen, doorway: 'unhelped', help: 'q13_3_h1', edges: [
    { on: arrive, when: { kitchenGuineo: 'eaten' }, next: 'q13TakeEat', phase: 'intro', need: 'hungry', beats: ['q13_4_u1'] },
    { on: arrive, next: 'q13TakeEat', need: 'hungry', beats: ['q13_3_u1'], set: { kitchenGuineo: 'offered', abuelaHeldItemId: 'item_banana' } },
  ] },
  q13TakeEat: { room: rooms.kitchen, turn: { kind: 'plain', after: ['q13_4_u3', 'q13_4_u4'] }, edges: [
    ...[guineo, abuela].map((on): HouseEdge => ({
      on, when: { kitchenGuineo: 'offered' }, requireHeld: null, held: 'item_banana', canUseHeld: true,
      met: ['item_banana'], set: { kitchenGuineo: 'held', abuelaHeldItemId: null },
    })),
    { on: useHeld, phase: 'intro', requireHeld: 'item_banana', held: null, beats: ['q13_4_u1'], set: { kitchenGuineo: 'eaten', q13PostEatLinesPending: true } },
    { on: finish, from: 'resolve', next: 'q14GoFront', set: { abuelaKitchenSeated: true, guineoBunch: 0, q13PostEatLinesPending: false } },
  ] },
  q14GoFront: { room: rooms.front, doorway: 'guided', prompt: ['q14_1_u1'], edges: [
    { on: arrive, next: 'q14NeedTired', set: { porchDoor: 'open', porchShutters: 'closed', abuelaAt: 'inside', porchChairEmptyGlass: 'off', porchUmbrella: 'off' } },
  ] },
  q14NeedTired: { room: rooms.front, help: 'q14_2_h1', edges: [
    { on: chair, next: 'q14CheckCasa', need: 'tired', met: ['item_chair'], beats: ['q14_2_u1'] },
  ] },
  q14CheckCasa: { room: rooms.front, prompt: ['q14_3_u1'], help: 'q14_3_h1', wrong: [wrong(wrongHouseProps, 'q14_3_h1')], edges: [
    ...[house, shutters, door].map((on): HouseEdge => ({ on, next: 'q14CheckCierra', check: 'item_house', beats: ['q14_3_u2'] })),
  ] },
  q14CheckCierra: { room: rooms.front, prompt: ['q14_4_u1'], help: 'q14_4_h2', wrong: [wrong(shutters, 'q14_4_h1')], edges: [
    { on: door, next: 'q14HelloAbuela', check: 'verb_close', beats: ['q14_4_u2'], set: { porchDoor: 'closed', porchShutters: 'open', abuelaAt: 'at_window' } },
  ] },
  q14HelloAbuela: { room: rooms.front, prompt: ['q14_5_u1', 'q14_5_u2'], startIn: 'intro', turn: { kind: 'plain', after: ['q14_5_u4'] }, edges: [
    { on: finish, from: 'resolve', next: 'q14NeedThirstJuice' },
  ] },
  q14NeedThirstJuice: { room: rooms.front, prompt: ['q14_6_u1'], help: 'q14_6_h1', wrong: [wrong(water, 'q14_6_h1')], edges: [
    { on: juice, next: 'q14CheckSilla', need: 'thirst_juice', met: ['item_juice'], beats: ['q14_6_u2', 'q14_6_u3'], set: { porchTableJuice: 'hidden' } },
  ] },
  q14CheckSilla: { room: rooms.front, prompt: ['q14_7_u1'], help: 'q14_7_h1', wrong: [wrong(prop('porch_side_table'), 'q14_7_h1')], edges: [
    { on: chair, next: 'q14CheckVaso', check: 'item_chair', beats: ['q14_7_u2'], set: { porchChairEmptyGlass: 'on_chair', porchUmbrella: 'on_chair' } },
  ] },
  q14CheckVaso: { room: rooms.front, prompt: ['q14_8_u1'], help: 'q14_8_h1', wrong: [wrong(prop('porch_umbrella'), 'q14_8_h1')], edges: [
    { on: glass, phase: 'resolve', check: 'item_drinking_glass', beats: ['q14_8_u2'], set: { porchChairEmptyGlass: 'on_table', porchUmbrella: 'off', mamaSeatId: 'porch_chair_mama', mamaSeatRoomId: rooms.front } },
    { on: finish, from: 'resolve', next: 'q14CheckToma', held: 'item_water', canUseHeld: true },
  ] },
  q14CheckToma: { room: rooms.front, prompt: ['q14_9_u1'], help: 'q14_9_h2', wrong: [wrong(prop('porch_side_table'), 'q14_9_h1'), wrong(npc('mama', 'abuela'), 'q14_9_h1')], edges: [
    { on: useHeld, next: 'q14AbuelaRests', requireHeld: 'item_water', held: null, check: 'verb_drink_take', beats: ['q14_9_u2'] },
  ] },
  q14AbuelaRests: { room: rooms.front, prompt: ['q14_10_u1'], edges: [
    { on: abuela, phase: 'settle', beats: ['q14_10_u2'], set: { q14DuskPausePending: true, abuelaAt: 'inside', eveningLight: true } },
    { on: timeout, from: 'settle', next: 'q15CheckAbre', set: { q14DuskPausePending: false, porchShutters: 'open', papaAt: 'inside' } },
  ] },
  q15CheckAbre: { room: rooms.front, prompt: ['q15_1_u1'], help: 'q15_1_h1', wrong: [wrong(shutters, 'q15_1_h1')], edges: [
    { on: door, phase: 'resolve', check: 'verb_open', beats: ['q15_1_u2'], set: { porchDoor: 'open' } },
    { on: finish, from: 'resolve', next: 'q15CheckSeSienta' },
  ] },
  q15CheckSeSienta: { room: rooms.living, prompt: ['q15_2_u1'], help: 'q15_2_h1', edges: [
    { on: prop('living_chair', 'living_sofa'), next: 'q15NeedMessySelf', check: 'verb_sit_down', beats: ['q15_2_u2'] },
  ] },
  q15NeedMessySelf: { room: rooms.bathroom, doorway: 'unhelped', prompt: ['q15_3_u1'], help: 'q15_3_h1', edges: [
    { on: sink, need: 'messy_self', next: 'q15GoBedroom', beats: ['q15_3_u2'], set: { bathroomSink: 'idle' } },
  ] },
  q15GoBedroom: { room: rooms.bedroom, doorway: 'guided', prompt: ['q15_4_u1'], edges: [
    { on: arrive, next: 'q15SleepBed' },
  ] },
  q15SleepBed: { room: rooms.bedroom, prompt: ['q15_5_u1'], edges: [
    { on: prop('bedroom_bed'), phase: 'sleep', beats: ['q15_5_u2'], set: { bedroomBed: 'tucked_in' } },
    { on: { kind: 'sleep' }, from: 'sleep', next: 'q15Done', set: { bedroomBed: 'made', eveningLight: false, dimmed: false, lapRunning: false, firstHouseVisitDone: true, playerSeatId: null, playerSeatRoomId: null, mamaSeatId: null, mamaSeatRoomId: null, papaLivingSeatId: null } },
  ] },
  q15Done: { room: rooms.bedroom, edges: [] },
};
