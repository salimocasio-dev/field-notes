import { strict as assert } from 'node:assert';
import { isNpcVisibleFor, roomForBlock, TOWN_TIME_BLOCKS } from '@coqui/contracts';
import type { NpcViewer, TownPoint, TownRoomLayout, TownTouchArea } from '@coqui/contracts';
import type { LoadedTownPack } from '@coqui/content';
import { isObject, trim } from '../json.ts';

const familyHouseRooms = [
  'family_house_front', 'family_house_living', 'family_house_kitchen', 'family_house_bedroom',
  'family_house_bathroom', 'family_house_patio',
];
const newA1Rooms = [
  ...familyHouseRooms, 'park_path', 'park_grounds', 'bus_stop_platform',
  'beach_shore', 'beach_shade', 'diner_interior', 'fort_approach', 'fort_wall',
];
const v1Rooms = [
  ...familyHouseRooms, 'home_living', 'home_kitchen', 'home_doorstep', 'colmado_interior', 'plaza_square',
];
const quietRooms = new Set(['family_house_bedroom', 'family_house_bathroom', 'home_living', 'home_kitchen']);
const adultRooms = [
  'bank_lobby', 'clinic_reception', 'clothing_shop_interior', 'garage_bay', 'pharmacy_counter', 'workplace_office',
];

const nightRooms = {
  mama: 'family_house_living', papa: 'family_house_living', abuela: 'family_house_kitchen',
  abuelo: 'plaza_square', hermana: 'family_house_patio', duena: 'home_doorstep', colmado_clerk: 'colmado_interior',
  fonda_cook: 'diner_interior', fonda_mesera: 'diner_interior', vecino: 'home_doorstep',
  tienda_clerk: 'clothing_shop_interior', guagua_driver: 'bus_stop_platform', mechanic: 'garage_bay',
  bank_clerk: 'bank_lobby', friend_m: 'park_grounds', friend_f: 'park_grounds', doctor: 'clinic_reception',
  pharmacist: 'pharmacy_counter', boss: 'workplace_office', coworker: 'workplace_office', police_civic: 'plaza_square',
  vendor_plaza: 'beach_shade', coqui_mascota: 'family_house_patio', vecina: null, spouse_f: null, spouse_m: null,
};
const eveningRooms = {
  tienda_clerk: 'clothing_shop_interior', mechanic: 'garage_bay', bank_clerk: 'bank_lobby',
  doctor: 'clinic_reception', boss: 'workplace_office', coworker: 'workplace_office',
  vendor_plaza: 'beach_shade', friend_f: 'park_grounds', hermana: null, duena: null, police_civic: null,
};

const hiddenFromKids = new Set([
  'spouse_f', 'spouse_m', 'duena', 'vecino', 'vecina', 'friend_m', 'friend_f',
  'tienda_clerk', 'mechanic', 'bank_clerk', 'pharmacist', 'boss', 'coworker',
]);
const populatedEvenings = [
  'clinic_reception', 'clothing_shop_interior', 'garage_bay', 'bank_lobby',
  'workplace_office', 'beach_shade', 'park_grounds',
];
const viewers: readonly NpcViewer[] = [
  { learnerLevel: 'a1', lifeStage: 'a1_kid' },
  { learnerLevel: 'a2', lifeStage: 'a2_adult' },
  { learnerLevel: 'b1', lifeStage: 'a2_adult' },
  { learnerLevel: 'b2', lifeStage: 'a2_adult' },
  ...['spouse_f', 'spouse_m'].map((chosenSpouseId): NpcViewer =>
    ({ learnerLevel: 'b2', lifeStage: 'a2_adult', worldFlags: { chosenSpouseId } })),
];

function inside(point: TownPoint, polygon: readonly TownPoint[]): boolean {
  const epsilon = 1e-9;
  const { x, y } = point;
  let enclosed = false;
  for (const [i, a] of polygon.entries()) {
    const b = polygon[(i + 1) % polygon.length];
    if (b === undefined) continue;
    const cross = (x - a.x) * (b.y - a.y) - (y - a.y) * (b.x - a.x);
    if (Math.abs(cross) <= epsilon &&
      x >= Math.min(a.x, b.x) - epsilon && x <= Math.max(a.x, b.x) + epsilon &&
      y >= Math.min(a.y, b.y) - epsilon && y <= Math.max(a.y, b.y) + epsilon) return true;
    if ((a.y > y) !== (b.y > y) && x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) enclosed = !enclosed;
  }
  return enclosed;
}

type Rectangle = Pick<TownTouchArea, 'x' | 'y' | 'w' | 'h'>;

function overlaps(a: Rectangle, b: Rectangle): boolean {
  return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

function contains(area: Rectangle, point: TownPoint): boolean {
  return point.x >= area.x && point.x <= area.x + area.w && point.y >= area.y && point.y <= area.y + area.h;
}

function roomOf(pack: LoadedTownPack, id: string): TownRoomLayout {
  const room = pack.rooms[id];
  assert(room, `missing room ${id}`);
  return room;
}

function verifyTouchAreas(pack: LoadedTownPack, spriteIds: ReadonlySet<string>): void {
  for (const roomId of [...newA1Rooms, 'colmado_interior', 'plaza_square']) {
    assert(roomOf(pack, roomId).spots['mama_spot'], `${roomId} missing mama_spot`);
  }
  for (const id of newA1Rooms) {
    for (const { textKey } of roomOf(pack, id).signAnchors) {
      if (textKey === 'sign_bus_stop' || textKey === 'sign_diner') continue;
      assert(Object.hasOwn(pack.audioManifest, textKey), `missing sign clip ${textKey} in ${id}`);
    }
  }
  for (const id of familyHouseRooms) {
    for (const area of roomOf(pack, id).touchAreas) {
      const clipId = area.itemId === null ? undefined : pack.items[area.itemId]?.forms['clipId'];
      assert(trim(clipId ?? '') !== '', `${id}.${area.id} missing non-empty forms.clipId`);
    }
  }
  for (const room of Object.values(pack.rooms)) {
    const { id, touchAreas } = room;
    const v1 = v1Rooms.includes(id);
    const adult = adultRooms.includes(id);
    if (v1) {
      assert(room.doorways.length > 0, `${id} missing doorways`);
      assert(touchAreas.some((area) => area.propId !== null), `${id} has no props`);
    }
    if (adult) assert(touchAreas.length > 0, `${id} has no touch areas`);
    for (const [i, a] of touchAreas.entries()) {
      const label = `${id}/${a.id}`;
      if (a.propId !== null) assert(spriteIds.has(a.propId), `${label} unknown prop ${a.propId}`);
      if (v1 || adult) {
        assert(a.w >= 24 && a.h >= 24 && a.x >= 0 && a.y >= 0 &&
          a.x + a.w <= room.sizeW && a.y + a.h <= room.sizeH, `${label} out of bounds or <24x24`);
      }
      if (v1) {
        assert(!([14, 62, 110, 158].includes(a.x) && a.w === 42 && a.h === 24), `${label} uses 4-column grid`);
      }
      if (adult) {
        assert(a.itemId !== null && Object.hasOwn(pack.items, a.itemId), `${label} lacks valid item`);
        for (const [key, point] of Object.entries(room.spots)) assert(!contains(a, point), `${label} overlaps spot ${key}`);
        for (const door of room.doorways) assert(!overlaps(a, door), `${label} overlaps doorway ${door.id}`);
      }
      for (const b of touchAreas.slice(i + 1)) {
        if (adult || (newA1Rooms.includes(id) && !v1)) {
          assert(!overlaps(a, b), `${label} intersects touch area ${b.id}`);
        }
        if (v1 && a.itemId !== b.itemId) {
          const dx = a.x + a.w / 2 - (b.x + b.w / 2);
          const dy = a.y + a.h / 2 - (b.y + b.h / 2);
          assert(dx * dx + dy * dy >= 64, `${label} within 8px of ${b.id}`);
        }
      }
    }
    for (const [key, point] of Object.entries(room.spots)) {
      if (key !== 'spawn' && key !== 'mama_spot' && !Object.hasOwn(pack.npcs, key)) continue;
      if (id === 'colmado_interior' && key === 'colmado_clerk') continue;
      assert(inside(point, room.walkablePolygon), `${id}/${key} is outside walkablePolygon`);
    }
  }
}

function verifyPorchSpots(pack: LoadedTownPack): void {
  const front = roomOf(pack, 'family_house_front');
  assert(!front.touchAreas.some((area) => area.id === 'ta_fh_front_grandparent' || area.itemId === 'item_grandparent'),
    'family_house_front must not contain a grandparent touch area');
  const chairs = front.touchAreas.filter(({ id }) => id === 'ta_fh_front_chair_2');
  assert(chairs.length === 1 && chairs[0]?.itemId === 'item_chair', 'family_house_front second chair touch area');
  const polygon = front.walkablePolygon;
  assert(polygon.length > 0 && polygon.every(({ x, y }) => y >= 203 && x >= 36 && x <= 180) &&
    !inside({ x: 40, y: 360 }, polygon) && !inside({ x: 176, y: 360 }, polygon) &&
    inside({ x: 108, y: 362 }, polygon), 'family_house_front walkablePolygon bounds mismatch');
  const abuela = ['abuela_window_a1', 'abuela_door_a2', 'abuela_planter_a3'];
  const mama = ['mama_steps_m0', 'mama_door_m1', 'mama_table_m2'];
  for (const [key, x, y] of [['spawn', 108, 332], ['mama_spot', 68, 326], ['balcony_chair', 54, 250]] as const) {
    assert.deepEqual(front.spots[key], { x, y }, `front spot ${key}`);
  }
  for (const key of [...abuela, ...mama, 'mama_window_mw']) {
    const point = front.spots[key];
    assert(point && inside(point, front.walkablePolygon), `front spot ${key} outside walkablePolygon`);
    assert(!front.touchAreas.some((area) => contains(area, point)), `front spot ${key} intersects touch area`);
  }
  for (const left of abuela) {
    const a = front.spots[left];
    assert(a && a.x < 88, `${left} must be left of the door`);
    for (const right of mama) {
      const b = front.spots[right];
      assert(b && b.x > 128, `${right} must be right of the door`);
      assert(Math.hypot((a.x - b.x) * 6 / 176, (a.y - b.y) * 5.2 / 176) >= 2.2, `${left} and ${right} within 2.2m`);
    }
  }
  const living = roomOf(pack, 'family_house_living');
  const papa = living.spots['papa'];
  assert(papa && papa.x === 144 && papa.y === 268 && inside(papa, living.walkablePolygon), 'living room papa spot');
  assert(!living.touchAreas.some((area) => contains(area, papa)), 'papa spot intersects touch area');
}

// Inspect the authored schedule as well as the runtime model. A missing block and
// an explicit null both look off-stage to roomForBlock.
function verifyRawSchedules(value: unknown): void {
  assert(isObject(value) && Array.isArray(value['npcs']), 'Spanish raw NPC list');
  for (const npc of value['npcs'] as unknown[]) {
    assert(isObject(npc) && typeof npc['id'] === 'string', 'invalid raw Spanish NPC');
    const id = npc['id'];
    const schedule = npc['roomSchedule'];
    assert(isObject(schedule), `${id} missing raw roomSchedule`);
    for (const block of TOWN_TIME_BLOCKS) {
      assert(Object.hasOwn(schedule, block), `${id} missing raw ${block} schedule`);
      assert(schedule[block] !== 'off_stage', `${id} uses string off_stage in ${block} schedule`);
    }
  }
}

function verifySchedules(pack: LoadedTownPack, rawNpcs: unknown): void {
  verifyRawSchedules(rawNpcs);
  const npcs = Object.values(pack.npcs);
  const mama = pack.npcs['mama'];
  assert(mama, 'missing mama NPC');
  for (const npc of npcs) {
    assert(npc.homeRoomId !== null && Object.hasOwn(pack.rooms, npc.homeRoomId), `${npc.id} missing home room`);
    assert(npc.minLifeStage !== null, `${npc.id} missing life stage`);
    assert.equal(Object.keys(npc.roomSchedule).length, TOWN_TIME_BLOCKS.length, `${npc.id} schedule blocks`);
    for (const block of TOWN_TIME_BLOCKS) {
      const roomId = npc.roomSchedule[block];
      assert(roomId === null || (roomId !== undefined && Object.hasOwn(pack.rooms, roomId)), `${npc.id} invalid ${block} schedule`);
    }
    if (npc.level !== 'a1' || npc.minLifeStage === 'a2_adult' || hiddenFromKids.has(npc.id)) {
      assert(!isNpcVisibleFor(npc, { learnerLevel: 'a1', lifeStage: 'a1_kid' }), `${npc.id} must be hidden from A1 kids`);
    }
    if (['duena', 'vecino', 'vecina'].includes(npc.id)) {
      assert([npc.homeRoomId, ...Object.values(npc.roomSchedule)].every(
        (id) => id == null || id === 'home_doorstep' || id === 'plaza_square',
      ), `${npc.id} scheduled outside home_doorstep/plaza_square`);
    }
  }
  for (const [block, expected] of [['evening', eveningRooms], ['night', nightRooms]] as const) {
    for (const [id, room] of Object.entries(expected)) {
      const npc = pack.npcs[id];
      assert(npc, `missing scheduled NPC ${id}`);
      assert.equal(roomForBlock(npc, block), room, `${id} ${block} schedule`);
    }
  }
  assert(npcs.filter((npc) => roomForBlock(npc, 'night') !== null).length >= 15, 'too few NPCs scheduled at night');
  for (const room of populatedEvenings) {
    for (const block of ['evening', 'night'] as const) {
      assert(npcs.some((npc) => roomForBlock(npc, block) === room), `${room} must stay populated in ${block}`);
    }
  }
  for (const id of ['spouse_f', 'spouse_m']) {
    const npc = pack.npcs[id];
    assert(npc && npc.level === 'b2' && npc.minLifeStage === 'a2_adult', `${id} visibility gate`);
    assert.deepEqual(npc.requiresFlag, { key: 'chosenSpouseId', equals: id });
  }
  const mascot = pack.npcs['coqui_mascota'];
  assert(mascot?.spriteId === 'ani_coqui' && mascot.tags.has('animal'), 'mascot sprite and animal tag');

  for (const block of TOWN_TIME_BLOCKS) {
    for (const id of quietRooms) {
      assert(!npcs.some((npc) => roomForBlock(npc, block) === id), `quiet room ${id} at ${block} is occupied`);
    }
    for (const viewer of viewers) {
      const mamaAwake = viewer.learnerLevel === 'a1' && isNpcVisibleFor(mama, viewer) && roomForBlock(mama, block) !== null;
      for (const room of Object.values(pack.rooms)) {
        const scheduled = npcs.filter((npc) => roomForBlock(npc, block) === room.id && isNpcVisibleFor(npc, viewer)).map(({ id }) => id);
        const active = [...scheduled];
        if (mamaAwake && room.level === 'a1' && !quietRooms.has(room.id) && active.length < 2 && !active.includes('mama')) active.push('mama');
        const label = `${room.id} at ${block} (${viewer.learnerLevel})`;
        assert(active.length <= 2 && !(active.includes('spouse_f') && active.includes('spouse_m')), `${label} cast overflow`);
        if (room.id === 'family_house_front' && block === 'morning' && viewer.learnerLevel === 'a1') {
          assert.deepEqual(scheduled, ['mama'], `${label} Day 1 scheduled cast`);
          assert.deepEqual(active, ['mama'], `${label} Day 1 cast`);
        }
        if (room.id === 'colmado_interior' && block !== 'night') {
          assert(active.includes('colmado_clerk'), `${label} missing clerk`);
          if (viewer.lifeStage === 'a2_adult') assert.deepEqual(active, ['colmado_clerk'], `${label} adult cast`);
        }
        const actors = [...(room.spots['spawn'] === undefined ? [] : ['spawn']), ...active.map((id) => id === 'mama' ? 'mama_spot' : id)];
        for (const [i, key] of actors.entries()) {
          const a = room.spots[key];
          assert(a, `${label} missing spot ${key}`);
          for (const other of actors.slice(i + 1)) {
            const b = room.spots[other];
            assert(b, `${label} missing spot ${other}`);
            const dx = Math.abs(a.x - b.x);
            const dy = Math.abs(a.y - b.y);
            assert(dx * dx + dy * dy >= 28 * 28 && (dy >= 20 || dx >= 34), `${label} spots ${key}/${other} too close`);
          }
        }
      }
    }
  }
}

export function verifySpanishGeometry(pack: LoadedTownPack, spriteIds: ReadonlySet<string>, rawNpcs: unknown): void {
  verifyTouchAreas(pack, spriteIds);
  verifyPorchSpots(pack);
  verifySchedules(pack, rawNpcs);
}
