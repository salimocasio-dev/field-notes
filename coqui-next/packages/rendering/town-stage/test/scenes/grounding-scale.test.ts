import { makeTownRoomDoorway, type TownRoomLayout } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  ACTIVE_TOWN_SCENE_IDS,
  convertTownRoom,
  getTownScene,
  type ScenePropPlacement,
  TOWN_SCENES,
  type TownSceneDescriptor,
  validateTownScene,
} from '../../src/index.ts';

const FLOOR_MODELS = new Set([
  'veh_bus',
  'veh_car_sedan',
  'veh_food_cart',
  'veh_bicycle',
  'prop_bistro_chair',
  'prop_office_chair',
  'prop_clothes_rack',
  'prop_menu_board',
  'prop_suitcase',
  'prop_moving_box',
]);

const VEHICLE_AND_CHAIR_MODELS = new Set([
  'veh_bus',
  'veh_car_sedan',
  'veh_food_cart',
  'veh_bicycle',
  'prop_bistro_chair',
  'prop_office_chair',
]);

const SUPPORT_ID_NOUNS = ['counter', 'desk', 'shelf', 'table', 'vanity', 'cabinet', 'island'] as const;

function propMaxDim(p: ScenePropPlacement): number {
  return Math.max(
    p.bounds3d.maxX - p.bounds3d.minX,
    p.bounds3d.maxY - p.bounds3d.minY,
    p.bounds3d.maxZ - p.bounds3d.minZ,
  );
}

function centerXZContains(support: ScenePropPlacement, prop: ScenePropPlacement): boolean {
  const cx = (prop.bounds3d.minX + prop.bounds3d.maxX) * 0.5;
  const cz = (prop.bounds3d.minZ + prop.bounds3d.maxZ) * 0.5;
  return (
    cx >= support.bounds3d.minX - 1e-6 &&
    cx <= support.bounds3d.maxX + 1e-6 &&
    cz >= support.bounds3d.minZ - 1e-6 &&
    cz <= support.bounds3d.maxZ + 1e-6
  );
}

function findFlushSupport(
  scene: TownSceneDescriptor,
  prop: ScenePropPlacement,
): ScenePropPlacement | undefined {
  return scene.props.find(
    (cand) =>
      cand.id !== prop.id &&
      !cand.interactive &&
      cand.displayKind === 'architecture' &&
      Math.abs(cand.bounds3d.maxY - prop.bounds3d.minY) < 1e-6 &&
      centerXZContains(cand, prop),
  );
}

describe('Grounding, realistic scale, and support fixtures (#1678)', () => {
  it('grounds vehicles and chairs at y=0 with realistic scale (>0.8m) and visible supports for all elevated props in generic rooms', () => {
    const genericScenes = ACTIVE_TOWN_SCENE_IDS.map((id) => TOWN_SCENES[id]).filter(
      (s): s is TownSceneDescriptor => s !== undefined && s.sourceKind === 'generic_3d',
    );
    expect(genericScenes.length).toBeGreaterThanOrEqual(10);

    let floorPropCount = 0;
    let vehicleOrChairCount = 0;
    let elevatedSurfaceCount = 0;

    for (const scene of genericScenes) {
      expect(validateTownScene(scene).ok, `${scene.id} failed validation`).toBe(true);

      for (const prop of scene.props) {
        if (prop.modelId !== null && FLOOR_MODELS.has(prop.modelId)) {
          floorPropCount += 1;
          expect(prop.position.y, `${scene.id}:${prop.id} position.y`).toBe(0);
          expect(prop.bounds3d.minY, `${scene.id}:${prop.id} minY`).toBe(0);
          expect(prop.surfaceGroup, `${scene.id}:${prop.id} surfaceGroup`).toBeUndefined();
          expect(prop.targetMaxDim).not.toBe(0.36);

          if (VEHICLE_AND_CHAIR_MODELS.has(prop.modelId)) {
            vehicleOrChairCount += 1;
            expect(propMaxDim(prop), `${scene.id}:${prop.id} scale > 0.8m`).toBeGreaterThan(0.8);
          }

          const floorOb = scene.obstacles.find((o) => o.id === `generic_floor_${prop.id}`);
          expect(floorOb, `${scene.id}:${prop.id} missing floor obstacle`).toBeDefined();
          if (floorOb !== undefined) {
            expect(floorOb.minX).toBeCloseTo(prop.bounds3d.minX, 6);
            expect(floorOb.maxX).toBeCloseTo(prop.bounds3d.maxX, 6);
            expect(floorOb.minZ).toBeCloseTo(prop.bounds3d.minZ, 6);
            expect(floorOb.maxZ).toBeCloseTo(prop.bounds3d.maxZ, 6);
          }
        }

        if (prop.interactive && prop.bounds3d.minY > 0.05) {
          elevatedSurfaceCount += 1;
          const support = findFlushSupport(scene, prop);
          expect(support, `${scene.id}:${prop.id} missing flush non-interactive support`).toBeDefined();
          if (support !== undefined) {
            const lowerId = support.id.toLowerCase();
            expect(
              SUPPORT_ID_NOUNS.some((noun) => lowerId.includes(noun)),
              `Support "${support.id}" must include a furniture noun for sculpts.ts`,
            ).toBe(true);
            expect(prop.bounds3d.minY).toBeCloseTo(support.bounds3d.maxY, 6);
          }
        }
      }
    }

    expect(floorPropCount).toBeGreaterThanOrEqual(9);
    expect(vehicleOrChairCount).toBe(6);
    expect(elevatedSurfaceCount).toBeGreaterThan(0);
  });

  it('grounds synthetic generic room with veh_food_cart at y=0 and realistic scale (>0.8m)', () => {
    const syntheticFoodCartRoom: TownRoomLayout = {
      id: 'plaza_kiosk_market',
      buildingId: 'plaza_kiosk',
      level: 'a1',
      sizeW: 216,
      sizeH: 384,
      spots: { spawn: { x: 108, y: 334 } },
      touchAreas: [
        { id: 'ta_food_cart', itemId: 'item_food_cart', propId: 'veh_food_cart', x: 60, y: 120, w: 32, h: 32 },
        { id: 'ta_bread', itemId: 'item_bread', propId: 'prop_bread', x: 110, y: 120, w: 28, h: 28 },
        { id: 'ta_drink', itemId: 'item_soda', propId: 'prop_iced_drink', x: 150, y: 120, w: 28, h: 28 },
      ],
      signAnchors: [{ id: 'sa_kiosk', textKey: 'sign_plaza', x: 40, y: 24, w: 120, h: 22 }],
      walkablePolygon: [
        { x: 20, y: 194 },
        { x: 196, y: 194 },
        { x: 196, y: 364 },
        { x: 20, y: 364 },
      ],
      dynamicOverlays: [],
      doorways: [
        makeTownRoomDoorway({
          id: 'exit_to_town_map',
          targetKind: 'townMap',
          x: 70,
          y: 348,
          w: 76,
          h: 36,
          direction: 'exit',
        }),
      ],
    };

    const scene = convertTownRoom(syntheticFoodCartRoom);
    expect(validateTownScene(scene).ok).toBe(true);

    const cart = scene.props.find((p) => p.id === 'ta_food_cart');
    expect(cart).toBeDefined();
    if (cart === undefined) return;
    expect(cart.modelId).toBe('veh_food_cart');
    expect(cart.position.y).toBe(0);
    expect(cart.bounds3d.minY).toBe(0);
    expect(cart.surfaceGroup).toBeUndefined();
    expect(propMaxDim(cart)).toBeGreaterThan(0.8);
    expect(scene.obstacles.some((o) => o.id === 'generic_floor_ta_food_cart')).toBe(true);

    const bread = scene.props.find((p) => p.id === 'ta_bread');
    const drink = scene.props.find((p) => p.id === 'ta_drink');
    expect(bread).toBeDefined();
    expect(drink).toBeDefined();
    if (bread !== undefined) expect(findFlushSupport(scene, bread)).toBeDefined();
    if (drink !== undefined) expect(findFlushSupport(scene, drink)).toBeDefined();
  });

  it('grounds Family House kitchen counters, fruit tray cheese, and dining tableware', () => {
    const kitchen = getTownScene('family_house_kitchen');
    expect(kitchen).not.toBeNull();
    if (kitchen === null) throw new Error('Missing family_house_kitchen');
    expect(validateTownScene(kitchen).ok).toBe(true);

    const mainCounter = kitchen.props.find((p) => p.id === 'kitchen_counter_main_support');
    const leftCounter = kitchen.props.find((p) => p.id === 'kitchen_counter_left_support');
    const fruitTray = kitchen.props.find((p) => p.id === 'kitchen_fruit_tray');
    const cheese = kitchen.props.find((p) => p.id === 'kitchen_cheese');
    const counterArea = kitchen.props.find((p) => p.id === 'kitchen_counter_area');
    const table = kitchen.props.find((p) => p.id === 'kitchen_dining_table');

    expect(mainCounter).toBeDefined();
    expect(leftCounter).toBeDefined();
    expect(fruitTray).toBeDefined();
    expect(cheese).toBeDefined();
    expect(counterArea).toBeDefined();
    expect(table).toBeDefined();
    if (
      mainCounter === undefined ||
      leftCounter === undefined ||
      fruitTray === undefined ||
      cheese === undefined ||
      counterArea === undefined ||
      table === undefined
    ) {
      return;
    }

    expect(counterArea.bounds3d.minY).toBeCloseTo(mainCounter.bounds3d.maxY, 6);
    expect(centerXZContains(mainCounter, counterArea)).toBe(true);

    expect(cheese.bounds3d.minY).toBeCloseTo(fruitTray.bounds3d.maxY, 6);
    expect(centerXZContains(fruitTray, cheese)).toBe(true);

    const mainCounterItems = [
      'kitchen_banana',
      'kitchen_apple',
      'kitchen_orange',
      'kitchen_coffee',
      'kitchen_egg',
      'kitchen_fruit_tray',
      'kitchen_salt',
      'kitchen_sugar',
    ];
    for (const id of mainCounterItems) {
      const p = kitchen.props.find((prop) => prop.id === id);
      expect(p, `Missing ${id}`).toBeDefined();
      if (p === undefined) continue;
      expect(p.bounds3d.minY, `${id} minY`).toBeCloseTo(mainCounter.bounds3d.maxY, 6);
      expect(centerXZContains(mainCounter, p), `${id} outside mainCounter`).toBe(true);
    }

    const leftCounterItems = [
      'kitchen_rice',
      'kitchen_milk',
      'kitchen_beans',
      'kitchen_chicken',
      'decor_kitchen_avocado',
      'decor_kitchen_tomato',
    ];
    for (const id of leftCounterItems) {
      const p = kitchen.props.find((prop) => prop.id === id);
      expect(p, `Missing ${id}`).toBeDefined();
      if (p === undefined) continue;
      expect(p.bounds3d.minY, `${id} minY`).toBeCloseTo(leftCounter.bounds3d.maxY, 6);
      expect(centerXZContains(leftCounter, p), `${id} outside leftCounter`).toBe(true);
    }

    expect(table.bounds3d.maxY).toBeCloseTo(0.94, 6);
    const tablewareIds = [
      'kitchen_plate',
      'kitchen_spoon',
      'kitchen_fork',
      'kitchen_knife',
      'kitchen_cup',
      'kitchen_butter',
      'kitchen_bread',
      'kitchen_food',
    ];
    for (const id of tablewareIds) {
      const p = kitchen.props.find((prop) => prop.id === id);
      expect(p, `Missing ${id}`).toBeDefined();
      if (p === undefined) continue;
      expect(p.bounds3d.minY, `${id} minY`).toBeCloseTo(table.bounds3d.maxY, 6);
      const dist = Math.hypot(p.position.x - table.position.x, p.position.z - table.position.z);
      expect(dist, `${id} distance from dining table center`).toBeLessThan(0.675);
    }
  });

  it('grounds Family House living room supports, coffee table items, key hook shelf, and north-wall decor clearances', () => {
    const living = getTownScene('family_house_living');
    expect(living).not.toBeNull();
    if (living === null) throw new Error('Missing family_house_living');
    expect(validateTownScene(living).ok).toBe(true);

    const sideTable = living.props.find((p) => p.id === 'living_side_table_support');
    const consoleTable = living.props.find((p) => p.id === 'living_console_table_support');
    const keyShelf = living.props.find((p) => p.id === 'living_key_hook_shelf');
    const coffeeTable = living.props.find((p) => p.id === 'living_coffee_table_prop');
    const lamp = living.props.find((p) => p.id === 'living_lamp_prop');
    const radio = living.props.find((p) => p.id === 'decor_living_radio');
    const dinnerPlate = living.props.find((p) => p.id === 'living_dinner_plate');
    const keys = living.props.find((p) => p.id === 'decor_living_keys');
    const patioDoor = living.doorways.find((d) => d.id === 'door_to_patio');

    expect(sideTable).toBeDefined();
    expect(consoleTable).toBeDefined();
    expect(keyShelf).toBeDefined();
    expect(coffeeTable).toBeDefined();
    expect(lamp).toBeDefined();
    expect(radio).toBeDefined();
    expect(dinnerPlate).toBeDefined();
    expect(keys).toBeDefined();
    expect(patioDoor).toBeDefined();
    if (
      sideTable === undefined ||
      consoleTable === undefined ||
      keyShelf === undefined ||
      coffeeTable === undefined ||
      lamp === undefined ||
      radio === undefined ||
      dinnerPlate === undefined ||
      keys === undefined ||
      patioDoor === undefined
    ) {
      return;
    }

    expect(lamp.bounds3d.minY).toBeCloseTo(sideTable.bounds3d.maxY, 6);
    expect(centerXZContains(sideTable, lamp)).toBe(true);
    expect(radio.bounds3d.minY).toBeCloseTo(sideTable.bounds3d.maxY, 6);
    expect(centerXZContains(sideTable, radio)).toBe(true);

    expect(dinnerPlate.bounds3d.minY).toBeCloseTo(consoleTable.bounds3d.maxY, 6);
    expect(centerXZContains(consoleTable, dinnerPlate)).toBe(true);

    expect(keyShelf.bounds3d.minX).toBeCloseTo(-4.13, 6);
    expect(keys.bounds3d.minY).toBeCloseTo(keyShelf.bounds3d.maxY, 6);
    expect(keys.surfaceGroup).toBe('living_key_hook_shelf');
    expect(centerXZContains(keyShelf, keys)).toBe(true);

    expect(coffeeTable.bounds3d.maxY).toBeCloseTo(0.62, 6);
    for (const id of ['living_laptop', 'living_phone', 'living_book', 'living_paper']) {
      const p = living.props.find((prop) => prop.id === id);
      expect(p, `Missing ${id}`).toBeDefined();
      if (p === undefined) continue;
      expect(p.bounds3d.minY, `${id} minY`).toBeCloseTo(coffeeTable.bounds3d.maxY, 6);
      const dist = Math.hypot(p.position.x - coffeeTable.position.x, p.position.z - coffeeTable.position.z);
      expect(dist, `${id} inside round coffee table`).toBeLessThan(0.445);
    }

    const backWindow = living.shell.windows?.find((w) => w.id === 'back_window');
    expect(backWindow).toBeDefined();
    const backWindowShutterMaxX = backWindow !== undefined ? backWindow.position.x + backWindow.width * 0.5 + 0.37 : -1.22;

    const northDecorIds = [
      'living_portrait_brother',
      'living_portrait_sister',
      'living_portrait_baby',
      'living_portrait_family',
      'living_television',
    ];
    for (const id of northDecorIds) {
      const p = living.props.find((prop) => prop.id === id);
      expect(p, `Missing ${id}`).toBeDefined();
      if (p === undefined) continue;
      expect(p.hitBox.minX, `${id} clear of back_window shutters`).toBeGreaterThan(backWindowShutterMaxX);
      expect(p.hitBox.maxX, `${id} clear of door_to_patio`).toBeLessThan(patioDoor.hitBox.minX);
    }
  });

  it('grounds Family House bathroom vanity & wet platform and bedroom nightstand & shelf across all 23 rooms', () => {
    const bathroom = getTownScene('family_house_bathroom');
    const bedroom = getTownScene('family_house_bedroom');
    const patio = getTownScene('family_house_patio');
    expect(bathroom).not.toBeNull();
    expect(bedroom).not.toBeNull();
    expect(patio).not.toBeNull();
    if (bathroom === null || bedroom === null || patio === null) return;

    const vanity = bathroom.props.find((p) => p.id === 'bath_vanity_cabinet');
    const wetPlatform = bathroom.props.find((p) => p.id === 'bath_wet_platform_counter');
    const bucket = bathroom.props.find((p) => p.id === 'bath_bucket');
    expect(vanity).toBeDefined();
    expect(wetPlatform).toBeDefined();
    expect(bucket).toBeDefined();
    if (vanity !== undefined && wetPlatform !== undefined && bucket !== undefined) {
      for (const id of [
        'bath_mirror_prop',
        'bath_soap',
        'bath_tooth',
        'bath_comb',
        'bath_towel_tissue',
      ]) {
        const p = bathroom.props.find((prop) => prop.id === id);
        expect(p, `Missing ${id}`).toBeDefined();
        if (p === undefined) continue;
        expect(p.bounds3d.minY, `${id} minY`).toBeCloseTo(0.86, 6);
        expect(p.bounds3d.minY).toBeCloseTo(vanity.bounds3d.maxY, 6);
        expect(centerXZContains(vanity, p), `${id} outside vanity`).toBe(true);
      }

      expect(wetPlatform.id.toLowerCase()).not.toContain('shower');
      expect(bucket.bounds3d.minY).toBeCloseTo(0.15, 6);
      expect(bucket.bounds3d.minY).toBeCloseTo(wetPlatform.bounds3d.maxY, 6);
      expect(centerXZContains(wetPlatform, bucket)).toBe(true);
    }

    expect(bedroom.props[0]?.id).toBe('bedroom_room_space');
    const nightstand = bedroom.props.find((p) => p.id === 'bedroom_nightstand_table');
    const wallShelf = bedroom.props.find((p) => p.id === 'bedroom_wall_shelf_support');
    const lamp = bedroom.props.find((p) => p.id === 'bedroom_lamp');
    const clock = bedroom.props.find((p) => p.id === 'bedroom_alarm_clock');
    const bulb = bedroom.props.find((p) => p.id === 'bedroom_electricity');
    const bed = bedroom.props.find((p) => p.id === 'bedroom_bed_prop');
    const pillow = bedroom.props.find((p) => p.id === 'bedroom_pillow');

    expect(nightstand).toBeDefined();
    expect(wallShelf).toBeDefined();
    expect(lamp).toBeDefined();
    expect(clock).toBeDefined();
    expect(bulb).toBeDefined();
    expect(bed).toBeDefined();
    expect(pillow).toBeDefined();
    if (nightstand !== undefined && wallShelf !== undefined && lamp !== undefined && clock !== undefined && bulb !== undefined) {
      expect(lamp.bounds3d.minY).toBeCloseTo(nightstand.bounds3d.maxY, 6);
      expect(centerXZContains(nightstand, lamp)).toBe(true);
      expect(clock.bounds3d.minY).toBeCloseTo(nightstand.bounds3d.maxY, 6);
      expect(centerXZContains(nightstand, clock)).toBe(true);
      expect(bulb.bounds3d.minY).toBeCloseTo(wallShelf.bounds3d.maxY, 6);
      expect(centerXZContains(wallShelf, bulb)).toBe(true);
    }
    if (bed !== undefined && pillow !== undefined) {
      expect(pillow.hitBox.minY).toBe(bed.hitBox.maxY);
    }

    const friendMarker = patio.props.find((p) => p.id === 'patio_friend_marker');
    expect(friendMarker).toBeDefined();

    expect(ACTIVE_TOWN_SCENE_IDS).toHaveLength(23);
    for (const id of ACTIVE_TOWN_SCENE_IDS) {
      const scene = TOWN_SCENES[id];
      expect(scene).toBeDefined();
      if (scene === undefined) continue;
      const result = validateTownScene(scene);
      expect(result.issues, `${id} issues`).toEqual([]);
      expect(result.ok, `${id} validation failed`).toBe(true);
    }
  });

  it('includes grounded Family House architectural elements, porch deck extension, and wall-mounted patio markers (#1793)', () => {
    const requireRoom = (id: string): TownSceneDescriptor => {
      const scene = getTownScene(id);
      if (scene === null) throw new Error(`Missing ${id}`);
      return scene;
    };
    const requireProp = (scene: TownSceneDescriptor, id: string): ScenePropPlacement => {
      const prop = scene.props.find((p) => p.id === id);
      if (prop === undefined) throw new Error(`Missing prop ${id} in ${scene.id}`);
      return prop;
    };

    const front = requireRoom('family_house_front');
    const porchDeck = front.elevationZones.find((z) => z.id === 'front_porch_deck');
    expect(porchDeck).toBeDefined();
    expect(porchDeck?.minZ).toBeLessThanOrEqual(-3.1);
    const frontWindowAlcove = front.shell.windows?.find((w) => w.id === 'front_window_alcove');
    expect(frontWindowAlcove).toBeDefined();
    expect(frontWindowAlcove?.position.z).toBeLessThan(-2.5);
    expect(frontWindowAlcove?.hasShutters).toBe(false);

    for (const id of [
      'front_facade_left_pier',
      'front_facade_mid_pier',
      'front_facade_right_pier',
      'front_facade_window_apron',
      'front_balcony_rail_left',
      'front_balcony_rail_right',
      'front_entry_mat',
    ]) {
      expect(requireProp(front, id).bounds3d.minY, `${id} minY`).toBeCloseTo(0.16, 6);
    }
    const porchSteps = requireProp(front, 'front_porch_steps');
    expect(porchSteps.bounds3d.minY).toBe(0);
    expect(porchSteps.bounds3d.maxY).toBeCloseTo(0.16, 6);
    expect(requireProp(front, 'front_facade_upper_lintel').bounds3d.minY).toBeCloseTo(2.52, 6);
    expect(requireProp(front, 'front_porch_carport_roof').bounds3d.minY).toBeCloseTo(3.64, 6);
    expect(requireProp(front, 'front_porch_lantern_light').touchAreaId).toBeNull();

    const living = requireRoom('family_house_living');
    for (const id of ['living_caribbean_rug', 'living_entry_mat']) {
      expect(requireProp(living, id).bounds3d.minY, `${id} minY`).toBe(0);
    }

    const kitchen = requireRoom('family_house_kitchen');
    const mainCounter = requireProp(kitchen, 'kitchen_counter_main_support');
    const kitchenSink = requireProp(kitchen, 'kitchen_porcelain_sink');
    expect(kitchenSink.bounds3d.minY).toBeCloseTo(mainCounter.bounds3d.maxY, 6);
    expect(centerXZContains(mainCounter, kitchenSink)).toBe(true);
    expect(requireProp(kitchen, 'kitchen_upper_cabinet').surfaceGroup).toBe('kitchen_north_wall');
    expect(requireProp(kitchen, 'kitchen_entry_mat').bounds3d.minY).toBe(0);

    const bedroom = requireRoom('family_house_bedroom');
    for (const id of ['bedroom_woven_rug', 'bedroom_entry_mat']) {
      expect(requireProp(bedroom, id).bounds3d.minY, `${id} minY`).toBe(0);
    }
    const wallShelf = requireProp(bedroom, 'bedroom_wall_shelf_support');
    const shelfPlant = requireProp(bedroom, 'bedroom_shelf_plant');
    expect(shelfPlant.bounds3d.minY).toBeCloseTo(wallShelf.bounds3d.maxY, 6);
    expect(centerXZContains(wallShelf, shelfPlant)).toBe(true);

    const bathroom = requireRoom('family_house_bathroom');
    const wetPlatform = requireProp(bathroom, 'bath_wet_platform_counter');
    const vanity = requireProp(bathroom, 'bath_vanity_cabinet');
    expect(bathroom.props.some((p) => p.id === 'bath_shower_glass_side')).toBe(false);
    expect(requireProp(bathroom, 'bath_shower_glass_front').bounds3d.minY).toBeCloseTo(
      wetPlatform.bounds3d.maxY,
      6,
    );
    const vanitySink = requireProp(bathroom, 'bath_vanity_sink');
    expect(vanitySink.touchAreaId).toBe('bathroom_sink');
    expect(vanitySink.interactive).toBe(true);
    expect(vanitySink.bounds3d.minY).toBeCloseTo(vanity.bounds3d.maxY, 6);
    expect(centerXZContains(vanity, vanitySink)).toBe(true);
    for (const id of ['bath_wall_mirror', 'bath_sconce_light_l', 'bath_sconce_light_r']) {
      expect(requireProp(bathroom, id).surfaceGroup).toBe('bath_north_wall');
    }
    for (const id of ['bath_woven_mat', 'bath_entry_mat']) {
      expect(requireProp(bathroom, id).bounds3d.minY, `${id} minY`).toBe(0);
    }

    const patio = requireRoom('family_house_patio');
    expect(requireProp(patio, 'patio_friend_marker').displayKind).toBe('architecture');
    const boyMarker = requireProp(patio, 'patio_boy_marker');
    expect(boyMarker.surfaceGroup).toBe('patio_north_wall');
    expect(boyMarker.bounds3d.maxX - boyMarker.bounds3d.minX).toBeCloseTo(0.56, 6);
    const smallBall = requireProp(patio, 'patio_ball_small');
    expect(smallBall.touchAreaId).toBe('patio_ball_small');
    expect(smallBall.displayKind).toBe('custom_sculpt');
    expect(smallBall.interactive).toBe(true);
    expect(smallBall.bounds3d.minY).toBe(0);
    expect(requireProp(patio, 'patio_entry_mat').bounds3d.minY).toBe(0);
    for (const id of ['patio_festoon_light_1', 'patio_festoon_light_2', 'patio_festoon_light_3']) {
      expect(requireProp(patio, id).surfaceGroup).toBe('patio_north_wall');
    }
  });
});
