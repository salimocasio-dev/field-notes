import type { TownRoomLayout } from '@coqui/contracts';
import {
  box3FromCenter,
  canonicalFloorSpace,
  makeOverlayBinding,
  makeSignAnchor,
  makeSpotsRecord,
  vec3,
} from '../helpers.ts';
import { MOBILE_SCENE_GUARDRAILS } from '../model-catalog.ts';
import type {
  ElevationZone,
  FloorSpaceMapping,
  SceneAtmospherePreset,
  SceneDoorway,
  SceneNpcAnchor,
  SceneObstacle,
  ScenePropPlacement,
  SceneShell,
  SceneSpot,
  TownSceneDescriptor,
  Vec3,
  WalkBounds,
  WorldBox3,
} from '../types.ts';

export interface GlbPropInput {
  readonly id: string;
  readonly touchAreaId: string | null;
  readonly itemId: string | null;
  readonly modelId: string;
  readonly position: Vec3;
  readonly rotationY?: number;
  readonly targetHeight?: number;
  readonly targetMaxDim?: number;
  readonly surfaceGroup?: string;
  readonly size: readonly [number, number, number];
  readonly walkTo: Vec3 | null;
  readonly faceTarget?: Vec3;
  readonly beaconPos?: Vec3;
}

export function glbProp(input: GlbPropInput): ScenePropPlacement {
  const [w, h, d] = input.size;
  const bounds = box3FromCenter(input.position.x, input.position.y, input.position.z, w, h, d);
  return {
    id: input.id,
    touchAreaId: input.touchAreaId,
    itemId: input.itemId,
    modelId: input.modelId,
    displayKind: 'glb',
    position: input.position,
    rotationY: input.rotationY ?? 0,
    ...(input.targetHeight !== undefined ? { targetHeight: input.targetHeight } : {}),
    ...(input.targetMaxDim !== undefined ? { targetMaxDim: input.targetMaxDim } : {}),
    ...(input.surfaceGroup !== undefined ? { surfaceGroup: input.surfaceGroup } : {}),
    bounds3d: bounds,
    hitBox: bounds,
    walkTo: input.walkTo,
    faceTarget: input.faceTarget ?? vec3(input.position.x, input.position.y + h * 0.5, input.position.z),
    ...(input.beaconPos !== undefined ? { beaconPos: input.beaconPos } : {}),
    interactive: input.touchAreaId !== null,
  };
}

export interface ArchPropInput {
  readonly id: string;
  readonly touchAreaId: string | null;
  readonly itemId: string | null;
  readonly displayKind?: 'architecture' | 'easel' | 'custom_sculpt';
  readonly position: Vec3;
  readonly rotationY?: number;
  readonly surfaceGroup?: string;
  readonly hitBox: WorldBox3;
  readonly bounds3d?: WorldBox3;
  readonly walkTo: Vec3 | null;
  readonly faceTarget?: Vec3;
  readonly beaconPos?: Vec3;
}

export function archProp(input: ArchPropInput): ScenePropPlacement {
  return {
    id: input.id,
    touchAreaId: input.touchAreaId,
    itemId: input.itemId,
    modelId: null,
    displayKind: input.displayKind ?? 'architecture',
    position: input.position,
    rotationY: input.rotationY ?? 0,
    ...(input.surfaceGroup !== undefined ? { surfaceGroup: input.surfaceGroup } : {}),
    bounds3d: input.bounds3d ?? input.hitBox,
    hitBox: input.hitBox,
    walkTo: input.walkTo,
    faceTarget: input.faceTarget ?? input.position,
    ...(input.beaconPos !== undefined ? { beaconPos: input.beaconPos } : {}),
    interactive: input.touchAreaId !== null,
  };
}

export interface FamilyHouseRoomConfig {
  readonly id: string;
  readonly floorSpace: FloorSpaceMapping;
  readonly shell: SceneShell;
  readonly spawn: Vec3;
  readonly walkBounds: WalkBounds;
  readonly elevationZones?: readonly ElevationZone[];
  readonly extraSpots?: Readonly<Record<string, Vec3>>;
  readonly obstacles: readonly SceneObstacle[];
  readonly doorways: readonly SceneDoorway[];
  readonly props: readonly ScenePropPlacement[];
  readonly npcs: readonly SceneNpcAnchor[];
  readonly cameraPos: Vec3;
  readonly cameraTarget: Vec3;
  readonly estimatedArchitectureTriangles: number;
  readonly estimatedArchitectureDrawCalls: number;
}

export function interiorShell(
  width: number,
  depth: number,
  wallHeight: number,
  floorMaterial: SceneShell['floorMaterial'],
  wallMaterial: NonNullable<SceneShell['wallMaterial']>,
  atmosphere: SceneAtmospherePreset,
  windowX?: number,
): SceneShell {
  return {
    kind: 'home',
    halfW: width * 0.5,
    halfD: depth * 0.5,
    wallHeight,
    floorMaterial,
    wallMaterial,
    trimMaterial: 'mahogany',
    plinthMaterial: 'plinth_stone',
    atmosphere,
    hasWestWall: true,
    hasEastWall: true,
    hasNorthWall: true,
    ...(windowX !== undefined
      ? {
          windows: [
            {
              id: 'back_window',
              wall: 'north',
              position: vec3(windowX, 1.82, -depth * 0.5 + 0.03),
              width: 1.32,
              height: 1.38,
              hasShutters: true,
            },
          ],
        }
      : {}),
  };
}

export function familyHouseSpotsFromLayout(
  layout: TownRoomLayout | undefined,
  floorSpace: FloorSpaceMapping,
  defaults: Readonly<Record<string, Vec3>>,
): Readonly<Record<string, SceneSpot>> {
  const spots: SceneSpot[] = [];
  const seen = new Set<string>();
  for (const [id, pos] of Object.entries(defaults)) {
    seen.add(id);
    const layoutPt = layout?.spots[id];
    spots.push({
      id,
      position: pos,
      layoutPoint: layoutPt ?? {
        x:
          floorSpace.minLx +
          ((pos.x - floorSpace.minWx) / (floorSpace.maxWx - floorSpace.minWx)) *
            (floorSpace.maxLx - floorSpace.minLx),
        y:
          floorSpace.minLy +
          ((pos.z - floorSpace.minWz) / (floorSpace.maxWz - floorSpace.minWz)) *
            (floorSpace.maxLy - floorSpace.minLy),
      },
    });
  }
  if (layout !== undefined) {
    for (const [id, pt] of Object.entries(layout.spots)) {
      if (seen.has(id)) continue;
      const spanLx = Math.max(1e-6, floorSpace.maxLx - floorSpace.minLx);
      const spanLy = Math.max(1e-6, floorSpace.maxLy - floorSpace.minLy);
      const tx = Math.max(0, Math.min(1, (pt.x - floorSpace.minLx) / spanLx));
      const tz = Math.max(0, Math.min(1, (pt.y - floorSpace.minLy) / spanLy));
      spots.push({
        id,
        position: vec3(
          floorSpace.minWx + tx * (floorSpace.maxWx - floorSpace.minWx),
          0,
          floorSpace.minWz + tz * (floorSpace.maxWz - floorSpace.minWz),
        ),
        layoutPoint: pt,
      });
    }
  }
  return makeSpotsRecord(spots);
}

export function buildFamilyHouseScene(
  config: FamilyHouseRoomConfig,
  layout?: TownRoomLayout,
): TownSceneDescriptor {
  const spots = familyHouseSpotsFromLayout(layout, config.floorSpace, {
    spawn: config.spawn,
    ...(config.extraSpots ?? {}),
  });

  const signAnchors = (layout?.signAnchors ?? []).map((sa) =>
    makeSignAnchor(sa.id, sa.textKey, vec3(0, 2.75, -config.shell.halfD + 0.1), {
      x: sa.x,
      y: sa.y,
      w: sa.w,
      h: sa.h,
    }),
  );

  const dynamicOverlays = (layout?.dynamicOverlays ?? []).map((ov) =>
    makeOverlayBinding(
      ov.id,
      ov.kind,
      ov.stateFlag,
      vec3(
        ((ov.x / (layout?.sizeW ?? 216)) - 0.5) * config.shell.halfW * 2,
        1.4,
        ((ov.y / (layout?.sizeH ?? 384)) - 0.5) * config.shell.halfD * 2,
      ),
    ),
  );

  return {
    schemaVersion: 1,
    id: config.id,
    buildingId: 'family_house',
    level: layout?.level ?? 'a1',
    sourceKind: 'house_spike',
    floorSpace: config.floorSpace,
    shell: config.shell,
    spawn: config.spawn,
    walkBounds: config.walkBounds,
    elevationZones: config.elevationZones ?? [],
    spots,
    obstacles: config.obstacles,
    doorways: config.doorways,
    props: config.props,
    npcs: config.npcs,
    signAnchors,
    dynamicOverlays,
    camera: {
      position: config.cameraPos,
      target: config.cameraTarget,
      fov: 45,
      supportsCornerTurn: false,
    },
    guardrails: MOBILE_SCENE_GUARDRAILS,
    estimatedArchitectureTriangles: config.estimatedArchitectureTriangles,
    estimatedArchitectureDrawCalls: config.estimatedArchitectureDrawCalls,
  };
}

export function makeDefaultFamilyHouseFloorSpace(
  width: number,
  depth: number,
  layout?: TownRoomLayout,
): FloorSpaceMapping {
  return canonicalFloorSpace(layout?.sizeW ?? 216, layout?.sizeH ?? 384, width * 0.5, depth * 0.5);
}
