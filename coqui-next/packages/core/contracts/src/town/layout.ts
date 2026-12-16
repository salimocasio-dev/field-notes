import {
  jsonInt,
  jsonMap,
  jsonNum,
  jsonStrings,
  mapValues,
  optionalString,
  requireRecord,
  requireString,
} from '../json';
import { dartTrim } from '../text';
import {
  enumByName,
  optionalList,
  townPointFromJson,
  townPointListFromJson,
  townPointToJson,
} from './codec';
import {
  CEFR_LEVELS,
  type CefrLevel,
  NEED_AREAS,
  type NeedArea,
  TOWN_DOORWAY_DIRECTIONS,
  TOWN_DOORWAY_TARGET_KINDS,
  type TownDoorwayDirection,
  type TownDoorwayTargetKind,
  type TownPoint,
} from './enums';

// town_layout.dart: TownNode
export interface TownNode {
  readonly id: string;
  readonly x: number;
  readonly y: number;
}

export function parseTownNode(json: unknown): TownNode {
  const record = requireRecord(json, 'TownNode');
  return {
    id: requireString(record['id'], 'TownNode.id'),
    x: jsonNum(record['x']),
    y: jsonNum(record['y']),
  };
}

export function townNodeToJson(node: TownNode): Record<string, unknown> {
  return { id: node.id, x: node.x, y: node.y };
}

// town_layout.dart: TownStreet
export interface TownStreet {
  readonly id: string;
  readonly fromNodeId: string;
  readonly toNodeId: string;
  readonly waypoints: readonly TownPoint[];
}

export function parseTownStreet(json: unknown): TownStreet {
  const record = requireRecord(json, 'TownStreet');
  return {
    id: requireString(record['id'], 'TownStreet.id'),
    fromNodeId: requireString(record['fromNodeId'], 'TownStreet.fromNodeId'),
    toNodeId: requireString(record['toNodeId'], 'TownStreet.toNodeId'),
    waypoints: townPointListFromJson(record['waypoints']),
  };
}

export function townStreetToJson(street: TownStreet): Record<string, unknown> {
  return {
    id: street.id,
    fromNodeId: street.fromNodeId,
    toNodeId: street.toNodeId,
    waypoints: street.waypoints.map(townPointToJson),
  };
}

// town_layout.dart: TownBuilding
export interface TownBuilding {
  readonly id: string;
  readonly nodeId: string;
  readonly lockedUntilLevel: CefrLevel;
  readonly unlockWords: readonly string[];
  readonly entryRoomId: string;
  readonly primaryArea: NeedArea | null;
}

export function parseTownBuilding(json: unknown): TownBuilding {
  const record = requireRecord(json, 'TownBuilding');
  const area = record['primaryArea'];
  return {
    id: requireString(record['id'], 'TownBuilding.id'),
    nodeId: requireString(record['nodeId'], 'TownBuilding.nodeId'),
    lockedUntilLevel: enumByName(CEFR_LEVELS, record['lockedUntilLevel'], 'a1'),
    unlockWords: jsonStrings(record['unlockWords']),
    entryRoomId: requireString(record['entryRoomId'], 'TownBuilding.entryRoomId'),
    primaryArea: area === null || area === undefined ? null : enumByName(NEED_AREAS, area),
  };
}

export function townBuildingToJson(building: TownBuilding): Record<string, unknown> {
  return {
    id: building.id,
    nodeId: building.nodeId,
    lockedUntilLevel: building.lockedUntilLevel,
    unlockWords: [...building.unlockWords],
    entryRoomId: building.entryRoomId,
    ...(building.primaryArea === null ? {} : { primaryArea: building.primaryArea }),
  };
}

// town_layout.dart: TownLayout
export interface TownLayout {
  readonly nodes: readonly TownNode[];
  readonly streets: readonly TownStreet[];
  readonly buildings: readonly TownBuilding[];
}

export function parseTownLayout(json: unknown): TownLayout {
  const record = requireRecord(json, 'TownLayout');
  return {
    nodes: optionalList(record['nodes'], 'TownLayout.nodes').map((node) =>
      parseTownNode(jsonMap(node)),
    ),
    streets: optionalList(record['streets'], 'TownLayout.streets').map((street) =>
      parseTownStreet(jsonMap(street)),
    ),
    buildings: optionalList(record['buildings'], 'TownLayout.buildings').map((building) =>
      parseTownBuilding(jsonMap(building)),
    ),
  };
}

export function townLayoutToJson(layout: TownLayout): Record<string, unknown> {
  return {
    nodes: layout.nodes.map(townNodeToJson),
    streets: layout.streets.map(townStreetToJson),
    buildings: layout.buildings.map(townBuildingToJson),
  };
}

// town_layout.dart: TownLayout.nodeById
export function nodeById(layout: TownLayout, id: string): TownNode | null {
  return layout.nodes.find((node) => node.id === id) ?? null;
}

// town_layout.dart: TownLayout.buildingById
export function buildingById(layout: TownLayout, id: string): TownBuilding | null {
  return layout.buildings.find((building) => building.id === id) ?? null;
}

// town_layout.dart: TownTouchArea
export interface TownTouchArea {
  readonly id: string;
  readonly itemId: string | null;
  readonly propId: string | null;
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
}

export function parseTownTouchArea(json: unknown): TownTouchArea {
  const record = requireRecord(json, 'TownTouchArea');
  return {
    id: requireString(record['id'], 'TownTouchArea.id'),
    itemId: optionalString(record['itemId'], 'TownTouchArea.itemId'),
    propId: optionalString(record['propId'], 'TownTouchArea.propId'),
    x: jsonNum(record['x']),
    y: jsonNum(record['y']),
    w: jsonNum(record['w']),
    h: jsonNum(record['h']),
  };
}

export function townTouchAreaToJson(area: TownTouchArea): Record<string, unknown> {
  return {
    id: area.id,
    ...(area.itemId === null ? {} : { itemId: area.itemId }),
    ...(area.propId === null ? {} : { propId: area.propId }),
    x: area.x,
    y: area.y,
    w: area.w,
    h: area.h,
  };
}

// town_layout.dart: TownRoomDoorway
export interface TownRoomDoorway {
  readonly id: string;
  readonly targetKind: TownDoorwayTargetKind;
  /** Required for `room`, forbidden for `townMap`. */
  readonly targetRoomId: string | null;
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
  readonly direction: TownDoorwayDirection;
  readonly labelKey: string | null;
}

export type TownRoomDoorwayInput = Omit<TownRoomDoorway, 'targetRoomId' | 'labelKey'> &
  Partial<Pick<TownRoomDoorway, 'targetRoomId' | 'labelKey'>>;

// town_layout.dart: TownRoomDoorway constructor
export function makeTownRoomDoorway(input: TownRoomDoorwayInput): TownRoomDoorway {
  const doorway: TownRoomDoorway = { targetRoomId: null, labelKey: null, ...input };
  // Dart: ArgumentError
  if (
    doorway.targetKind === 'room' &&
    (doorway.targetRoomId === null || dartTrim(doorway.targetRoomId) === '')
  ) {
    throw new TypeError('targetRoomId: A room doorway needs a non-blank targetRoomId');
  }
  if (doorway.targetKind === 'townMap' && doorway.targetRoomId !== null) {
    throw new TypeError('targetRoomId: A townMap doorway must not have a targetRoomId');
  }
  return doorway;
}

export function parseTownRoomDoorway(json: unknown): TownRoomDoorway {
  const record = requireRecord(json, 'TownRoomDoorway');
  return makeTownRoomDoorway({
    id: requireString(record['id'], 'TownRoomDoorway.id'),
    targetKind: enumByName(TOWN_DOORWAY_TARGET_KINDS, record['targetKind']),
    targetRoomId: optionalString(record['targetRoomId'], 'TownRoomDoorway.targetRoomId'),
    x: jsonNum(record['x']),
    y: jsonNum(record['y']),
    w: jsonNum(record['w']),
    h: jsonNum(record['h']),
    direction: enumByName(TOWN_DOORWAY_DIRECTIONS, record['direction']),
    labelKey: optionalString(record['labelKey'], 'TownRoomDoorway.labelKey'),
  });
}

export function townRoomDoorwayToJson(doorway: TownRoomDoorway): Record<string, unknown> {
  return {
    id: doorway.id,
    targetKind: doorway.targetKind,
    ...(doorway.targetRoomId === null ? {} : { targetRoomId: doorway.targetRoomId }),
    x: doorway.x,
    y: doorway.y,
    w: doorway.w,
    h: doorway.h,
    direction: doorway.direction,
    ...(doorway.labelKey === null ? {} : { labelKey: doorway.labelKey }),
  };
}

// town_layout.dart: TownSignAnchor
export interface TownSignAnchor {
  readonly id: string;
  readonly textKey: string;
  readonly x: number;
  readonly y: number;
  readonly w: number;
  readonly h: number;
}

export function parseTownSignAnchor(json: unknown): TownSignAnchor {
  const record = requireRecord(json, 'TownSignAnchor');
  return {
    id: requireString(record['id'], 'TownSignAnchor.id'),
    textKey: requireString(record['textKey'], 'TownSignAnchor.textKey'),
    x: jsonNum(record['x']),
    y: jsonNum(record['y']),
    w: jsonNum(record['w']),
    h: jsonNum(record['h']),
  };
}

export function townSignAnchorToJson(anchor: TownSignAnchor): Record<string, unknown> {
  return { ...anchor };
}

// town_layout.dart: TownOverlaySpec
export interface TownOverlaySpec {
  readonly id: string;
  readonly kind: string;
  readonly stateFlag: string;
  readonly x: number;
  readonly y: number;
}

export function parseTownOverlaySpec(json: unknown): TownOverlaySpec {
  const record = requireRecord(json, 'TownOverlaySpec');
  return {
    id: requireString(record['id'], 'TownOverlaySpec.id'),
    kind: requireString(record['kind'], 'TownOverlaySpec.kind'),
    stateFlag: requireString(record['stateFlag'], 'TownOverlaySpec.stateFlag'),
    x: jsonNum(record['x']),
    y: jsonNum(record['y']),
  };
}

export function townOverlaySpecToJson(overlay: TownOverlaySpec): Record<string, unknown> {
  return { ...overlay };
}

// town_layout.dart: TownRoomLayout
export interface TownRoomLayout {
  readonly id: string;
  readonly buildingId: string;
  readonly level: CefrLevel;
  readonly sizeW: number;
  readonly sizeH: number;
  readonly spots: Readonly<Record<string, TownPoint>>;
  readonly touchAreas: readonly TownTouchArea[];
  readonly signAnchors: readonly TownSignAnchor[];
  readonly walkablePolygon: readonly TownPoint[];
  readonly dynamicOverlays: readonly TownOverlaySpec[];
  readonly doorways: readonly TownRoomDoorway[];
}

export function parseTownRoomLayout(json: unknown): TownRoomLayout {
  const record = requireRecord(json, 'TownRoomLayout');
  const list = (key: string): readonly unknown[] =>
    optionalList(record[key], `TownRoomLayout.${key}`);
  return {
    id: requireString(record['id'], 'TownRoomLayout.id'),
    buildingId: requireString(record['buildingId'], 'TownRoomLayout.buildingId'),
    level: enumByName(CEFR_LEVELS, record['level']),
    sizeW: jsonInt(record['sizeW']),
    sizeH: jsonInt(record['sizeH']),
    spots: mapValues(jsonMap(record['spots']), townPointFromJson),
    touchAreas: list('touchAreas').map((area) => parseTownTouchArea(jsonMap(area))),
    signAnchors: list('signAnchors').map((anchor) => parseTownSignAnchor(jsonMap(anchor))),
    walkablePolygon: townPointListFromJson(record['walkablePolygon']),
    dynamicOverlays: list('dynamicOverlays').map((overlay) =>
      parseTownOverlaySpec(jsonMap(overlay)),
    ),
    doorways: list('doorways').map((doorway) => parseTownRoomDoorway(jsonMap(doorway))),
  };
}

export function townRoomLayoutToJson(room: TownRoomLayout): Record<string, unknown> {
  return {
    id: room.id,
    buildingId: room.buildingId,
    level: room.level,
    sizeW: room.sizeW,
    sizeH: room.sizeH,
    spots: mapValues(room.spots, townPointToJson),
    touchAreas: room.touchAreas.map(townTouchAreaToJson),
    signAnchors: room.signAnchors.map(townSignAnchorToJson),
    walkablePolygon: room.walkablePolygon.map(townPointToJson),
    dynamicOverlays: room.dynamicOverlays.map(townOverlaySpecToJson),
    ...(room.doorways.length === 0
      ? {}
      : { doorways: room.doorways.map(townRoomDoorwayToJson) }),
  };
}
