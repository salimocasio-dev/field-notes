import {
  makeTownRoomDoorway,
  parseTownLayout,
  parseTownRoomLayout,
  type TownRoomLayout,
} from '@coqui/contracts';
import { describe, expect, it } from 'vitest';
import {
  ACTIVE_TOWN_SCENE_IDS,
  buildActiveTownScenes,
  convertTownRoom,
  decodeLegacyTownSave,
  filterActiveTownLayout,
  filterActiveTownRooms,
  getTownScene,
  MODEL_CATALOG,
  resolveItemModelId,
  resolveSceneIdForSave,
  SCENE_MODEL_INVENTORY,
  TOWN_SCENES,
  validateSceneAssetBudget,
  validateSceneSpatialLayout,
} from '../src/index.ts';
import { readRepoJson } from './repo.ts';

interface ManifestJson {
  readonly rooms: readonly string[];
}

async function loadAllSpanishRooms(): Promise<readonly TownRoomLayout[]> {
  const manifest = await readRepoJson<ManifestJson>('content/town/es/manifest.json');
  const rooms: TownRoomLayout[] = [];
  for (const rel of manifest.rooms) {
    const raw = await readRepoJson<unknown>(`content/town/es/${rel}`);
    rooms.push(parseTownRoomLayout(raw));
  }
  return rooms;
}

describe('Town scenes conversion & retired fort filtering', () => {
  it('filters out retired fort building, node, and streets without mutating raw layout', async () => {
    const rawJson = await readRepoJson<unknown>('content/town/es/town_layout.json');
    const layout = parseTownLayout(rawJson);
    const originalBuildings = layout.buildings.length;
    const originalNodes = layout.nodes.length;
    const originalStreets = layout.streets.length;

    const active = filterActiveTownLayout(layout);

    expect(layout.buildings).toHaveLength(originalBuildings);
    expect(layout.nodes).toHaveLength(originalNodes);
    expect(layout.streets).toHaveLength(originalStreets);

    expect(active.buildings).toHaveLength(14);
    expect(active.nodes).toHaveLength(14);
    expect(active.streets).toHaveLength(17);
    expect(active.buildings.some((b) => b.id === 'town_fort')).toBe(false);
    expect(active.nodes.some((n) => n.id === 'node_town_fort')).toBe(false);
    expect(
      active.streets.some(
        (s) =>
          s.id === 'street_coastal_fort' ||
          s.id === 'street_fort_shop_link' ||
          s.fromNodeId === 'node_town_fort' ||
          s.toNodeId === 'node_town_fort',
      ),
    ).toBe(false);
  });

  it('converts all 23 active Spanish rooms dynamically and excludes retired fort rooms', async () => {
    const allRooms = await loadAllSpanishRooms();
    expect(allRooms).toHaveLength(25);

    const activeRooms = filterActiveTownRooms(allRooms);
    expect(activeRooms).toHaveLength(23);
    expect(activeRooms.some((r) => r.id === 'fort_approach' || r.id === 'fort_wall')).toBe(false);

    const dynamicScenes = buildActiveTownScenes(allRooms);
    expect(Object.keys(dynamicScenes)).toHaveLength(23);
    expect(ACTIVE_TOWN_SCENE_IDS).toHaveLength(23);
    expect(dynamicScenes['fort_approach']).toBeUndefined();
    expect(dynamicScenes['fort_wall']).toBeUndefined();

    for (const room of activeRooms) {
      const registered = getTownScene(room.id);
      const converted = convertTownRoom(room);
      expect(registered).not.toBeNull();
      expect(TOWN_SCENES[room.id]).toEqual(converted);
      expect(dynamicScenes[room.id]).toEqual(converted);

      const representedTouchIds = new Set<string>();
      for (const prop of converted.props) {
        if (prop.touchAreaId !== null) representedTouchIds.add(prop.touchAreaId);
      }
      for (const doorway of converted.doorways) {
        if (doorway.touchAreaId !== undefined) representedTouchIds.add(doorway.touchAreaId);
      }
      for (const ta of room.touchAreas) {
        expect(representedTouchIds.has(ta.id)).toBe(true);
      }

      const doorwayIds = new Set(converted.doorways.map((d) => d.id));
      for (const d of room.doorways) {
        expect(doorwayIds.has(d.id)).toBe(true);
      }

      for (const spotId of Object.keys(room.spots)) {
        expect(converted.spots[spotId]).toBeDefined();
      }

      const signIds = new Set(converted.signAnchors.map((s) => s.id));
      for (const sa of room.signAnchors) {
        expect(signIds.has(sa.id)).toBe(true);
      }

      const overlayIds = new Set(converted.dynamicOverlays.map((o) => o.id));
      for (const ov of room.dynamicOverlays) {
        expect(overlayIds.has(ov.id)).toBe(true);
      }
    }
  });

  it('uses shipped substitutes in every affected registered and dynamically converted placement', async () => {
    const converted = buildActiveTownScenes(await loadAllSpanishRooms());
    const replacements = [
      ['bank_lobby', 'ta_bank_form', 'prop_folders', { targetMaxDim: 0.28 }],
      ['clinic_reception', 'ta_clinic_appointment', 'prop_folders', { targetMaxDim: 0.28 }],
      ['clinic_reception', 'ta_clinic_prescription', 'prop_folders', { targetMaxDim: 0.28 }],
      ['garage_bay', 'ta_garage_driver_license', 'prop_folders', { targetMaxDim: 0.28 }],
      ['pharmacy_counter', 'ta_pharmacy_prescription', 'prop_folders', { targetMaxDim: 0.28 }],
      ['workplace_office', 'ta_office_contract', 'prop_folders', { targetMaxDim: 0.28 }],
      ['family_house_living', 'ta_fh_living_paper', 'prop_folders', { targetMaxDim: 0.26 }],
      ['family_house_bedroom', 'ta_fh_bedroom_electricity', 'prop_desk_lamp', { targetHeight: 0.24 }],
    ] as const;

    for (const scenes of [TOWN_SCENES, converted]) {
      for (const [roomId, touchAreaId, modelId, scale] of replacements) {
        const prop = scenes[roomId]?.props.find((placement) => placement.touchAreaId === touchAreaId);
        expect(prop, `${roomId}:${touchAreaId}`).toMatchObject({
          modelId,
          displayKind: 'glb',
          interactive: true,
          ...scale,
        });
      }

      for (const scene of Object.values(scenes)) {
        for (const prop of scene.props) {
          if (prop.modelId !== null) {
            expect(Object.hasOwn(MODEL_CATALOG, prop.modelId), `${scene.id}:${prop.id}`).toBe(true);
          }
        }
      }
    }
  });

  it('resolves unavailable explicit props through item aliases and keeps valid explicit IDs first', () => {
    for (const id of ['prop_clipboard', 'prop_lightbulb']) {
      expect(Object.hasOwn(MODEL_CATALOG, id)).toBe(false);
      expect(resolveItemModelId(null, id)).toBeNull();
    }

    const paperwork = [
      'item_appointment', 'item_prescription', 'item_driver_license',
      'item_form', 'item_contract', 'item_paper',
    ];
    for (const itemId of paperwork) {
      expect(resolveItemModelId(itemId, 'prop_clipboard'), itemId).toBe('prop_folders');
      expect(resolveItemModelId(itemId, 'prop_bills_mail'), itemId).toBe('prop_bills_mail');
    }
    expect(resolveItemModelId('item_electricity', 'prop_lightbulb')).toBe('prop_desk_lamp');
    expect(resolveItemModelId('item_electricity', 'prop_phone')).toBe('prop_phone');
  });

  it('preserves canonical doorways on family_house_front, family_house_living, and colmado_interior', () => {
    const front = getTownScene('family_house_front');
    expect(front).not.toBeNull();
    expect(front?.doorways.map((d) => d.id)).toEqual(['door_to_living', 'exit_to_town_map']);
    expect(front?.doorways[0]).toMatchObject({
      id: 'door_to_living',
      targetKind: 'room',
      targetRoomId: 'family_house_living',
      direction: 'north',
    });
    expect(front?.doorways[1]).toMatchObject({
      id: 'exit_to_town_map',
      targetKind: 'townMap',
      targetRoomId: null,
      direction: 'exit',
    });

    const living = getTownScene('family_house_living');
    expect(living).not.toBeNull();
    expect(living?.doorways.map((d) => d.id)).toEqual([
      'door_to_patio',
      'door_to_kitchen',
      'door_to_bedroom',
      'door_to_bathroom',
      'door_to_front',
    ]);

    const colmado = getTownScene('colmado_interior');
    expect(colmado).not.toBeNull();
    expect(colmado?.doorways.map((d) => d.id)).toContain('door_to_town_map');
    expect(Object.keys(SCENE_MODEL_INVENTORY)).toHaveLength(23);
  });

  it('decodes legacy TownSave JSON pointing to retired fort and redirects safely', () => {
    const baseSave = {
      schemaVersion: 1,
      townDay: 4,
      timeBlock: 'afternoon',
      currentBuildingId: 'town_fort',
      currentRoomId: 'fort_approach',
      money: 50,
      slumpLevel: 0,
      ownedHomeItems: [],
      activePlans: [],
      appearance: {
        sex: 'male',
        bodyId: 'body_child',
        skinToneId: 'skin_tan',
        hairId: 'hair_short_messy',
        hairColorId: 'hair_espresso',
        primaryColorId: 'shirt_teal',
        accentColorId: 'accent_khaki',
        gearIds: [],
      },
      dialogueCooldowns: {},
      worldFlags: {},
      normalDailyNeedTarget: 3,
      lastRealDayUtc: '2026-12-16',
    };

    for (const retiredRoom of ['fort_approach', 'fort_wall'] as const) {
      const save = decodeLegacyTownSave({ ...baseSave, currentRoomId: retiredRoom });
      expect(save.currentBuildingId).toBe('town_fort');
      expect(save.currentRoomId).toBe(retiredRoom);

      const resolved = resolveSceneIdForSave(save, new Set(ACTIVE_TOWN_SCENE_IDS));
      expect(resolved).toEqual({
        sceneId: 'family_house_front',
        buildingId: 'family_house',
        redirectedFromRetired: true,
      });
    }

    const activeSave = decodeLegacyTownSave({
      ...baseSave,
      currentBuildingId: 'grocery_store',
      currentRoomId: 'colmado_interior',
    });
    expect(resolveSceneIdForSave(activeSave, new Set(ACTIVE_TOWN_SCENE_IDS))).toEqual({
      sceneId: 'colmado_interior',
      buildingId: 'grocery_store',
      redirectedFromRetired: false,
    });
  });

  it('rejects direct conversion of retired fort rooms', async () => {
    const fortApproach = parseTownRoomLayout(
      await readRepoJson<unknown>('content/town/es/rooms/fort_approach.json'),
    );
    const fortWall = parseTownRoomLayout(
      await readRepoJson<unknown>('content/town/es/rooms/fort_wall.json'),
    );
    expect(() => convertTownRoom(fortApproach)).toThrow(/retired fort/i);
    expect(() => convertTownRoom(fortWall)).toThrow(/retired fort/i);
  });

  it('dynamically converts a synthetic 24th active room passing spatial and asset-budget checks', async () => {
    const allRooms = await loadAllSpanishRooms();
    const syntheticRoom: TownRoomLayout = {
      id: 'bakery_counter',
      buildingId: 'bakery',
      level: 'a1',
      sizeW: 216,
      sizeH: 384,
      spots: { spawn: { x: 108, y: 320 } },
      touchAreas: [
        { id: 'ta_bakery_bread', itemId: 'item_bread', propId: 'prop_bread', x: 50, y: 120, w: 24, h: 24 },
        { id: 'ta_bakery_cake', itemId: 'item_cake', propId: 'prop_cake_slice', x: 90, y: 120, w: 24, h: 24 },
        { id: 'ta_bakery_coffee', itemId: 'item_coffee', propId: null, x: 130, y: 120, w: 24, h: 24 },
      ],
      signAnchors: [{ id: 'sa_bakery', textKey: 'sign_bakery', x: 54, y: 24, w: 108, h: 22 }],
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
          x: 84,
          y: 346,
          w: 48,
          h: 38,
          direction: 'exit',
        }),
      ],
    };

    const scenes = buildActiveTownScenes([...allRooms, syntheticRoom]);
    expect(Object.keys(scenes)).toHaveLength(24);
    const converted = scenes['bakery_counter'];
    expect(converted).toBeDefined();
    if (converted === undefined) return;

    expect(converted.props.find((p) => p.id === 'ta_bakery_bread')?.modelId).toBe('prop_bread');
    expect(converted.props.find((p) => p.id === 'ta_bakery_cake')?.modelId).toBe('prop_cake_slice');
    expect(converted.props.find((p) => p.id === 'ta_bakery_coffee')?.modelId).toBe('prop_coffee_bag');

    const spatial = validateSceneSpatialLayout(converted);
    const budget = validateSceneAssetBudget(converted);
    expect(spatial.issues).toEqual([]);
    expect(budget.issues).toEqual([]);
    expect(spatial.ok).toBe(true);
    expect(budget.ok).toBe(true);
  });
});
